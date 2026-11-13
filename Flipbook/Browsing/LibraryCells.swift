import Photos
import UIKit

/// A grid cell that shrinks slightly the moment a finger lands on it and springs back when it lifts, so
/// photos and cards feel pressable. Skipped under Reduce Motion.
class PressableCell: UICollectionViewCell {
    /// When the current press began. A quick tap lifts almost at once, so the release waits until the press
    /// has been visible for at least `minimumPress`.
    private var pressStart: CFTimeInterval = 0
    private static let minimumPress: CFTimeInterval = 0.1
    /// The views that shrink on press. The whole cell by default; a card shrinks only its photos.
    var pressedViews: [UIView] { [self] }
    /// Where the pressed views sit when not pressed, such as a card's slight tilt. Pressing shrinks from here.
    var restingTransform: CGAffineTransform = .identity {
        didSet { pressedViews.forEach { $0.transform = restingTransform } }
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue, !UIAccessibility.isReduceMotionEnabled else { return }
            if isHighlighted {
                pressStart = CACurrentMediaTime()
                animatePress(pressed: true, delay: 0)
            } else {
                let shown = CACurrentMediaTime() - pressStart
                animatePress(pressed: false, delay: max(0, Self.minimumPress - shown))
            }
        }
    }

    private func animatePress(pressed: Bool, delay: TimeInterval) {
        UIView.animate(springDuration: pressed ? 0.18 : 0.45, bounce: pressed ? 0 : 0.3, initialSpringVelocity: 0,
                       delay: delay, options: [.allowUserInteraction, .beginFromCurrentState]) {
            let transform = pressed ? self.restingTransform.scaledBy(x: Tune.pressScale.value, y: Tune.pressScale.value) : self.restingTransform
            self.pressedViews.forEach { $0.transform = transform }
        }
        isPressedDown = pressed
    }

    /// Whether the cell shows as pressed, for styles that change with it, such as darker edge shadows.
    private(set) var isPressedDown = false {
        didSet { if isPressedDown != oldValue { pressChanged() } }
    }

    /// Called when the cell starts or stops showing as pressed. Does nothing unless overridden.
    func pressChanged() {}

    override func prepareForReuse() {
        super.prepareForReuse()
        for view in pressedViews {
            view.layer.removeAllAnimations()
            view.transform = restingTransform
        }
        isPressedDown = false
    }
}

extension CALayer {
    /// The soft, wide shadow under photos and cards: low opacity with a large blur, so they lift slightly off
    /// the page. Pair with a `shadowPath` matching the shape, which saves working it out from the pixels.
    func applySoftShadow() {
        shadowColor = UIColor.black.cgColor
        shadowOpacity = Float(Tune.shadowOpacity.value)
        shadowRadius = Tune.shadowBlur.value
        shadowOffset = CGSize(width: 0, height: Tune.shadowOffset.value)
    }
}

/// The fine line just inside a photo's edge: half a point of 10% black in light mode, 10% white in dark. It
/// gives photos a consistent edge, so light ones don't bleed into a light page or dark ones into a dark page.
enum PhotoOutline {
    static let width: CGFloat = 0.5

    static func colour(for traits: UITraitCollection) -> CGColor {
        (traits.userInterfaceStyle == .dark ? UIColor.white : UIColor.black).withAlphaComponent(Tune.outlineOpacity.value).cgColor
    }
}

/// The shadows that define the edge of a photo tile or card, layered over its soft shadow: a hairline ring
/// half a point past the edge, a close shadow just beneath it and a wider, deeper one. Dark shadows barely
/// show on a dark page, so dark mode keeps only the ring, in white. Pressing darkens them by a third. Each is
/// its own layer, since a layer casts only one shadow. The layers have no content, so only their shadows draw.
final class EdgeShadow {
    private let ring = CALayer()
    private let near = CALayer()
    private let far = CALayer()
    /// Each shadow's opacity at rest in light mode, before the Edge strength is applied.
    private static let ringOpacity: Float = 0.1, nearOpacity: Float = 0.04, farOpacity: Float = 0.08
    /// How much darker the shadows get while pressed.
    private static let pressedFactor: Float = 4 / 3
    /// Whether the hairline ring is drawn. Photo tiles leave it out: their outline already marks the edge.
    private let showsRing: Bool

    init(showsRing: Bool = true) {
        self.showsRing = showsRing
        ring.shadowRadius = 0
        ring.shadowOffset = .zero
        near.shadowRadius = 5
        near.shadowOffset = CGSize(width: 0, height: 5)
        far.shadowRadius = 12.5
        far.shadowOffset = CGSize(width: 0, height: 15)
        for layer in [ring, near, far] { layer.shadowColor = UIColor.black.cgColor }
    }

    /// Adds the layers to the back of `host`, so they sit under its other content.
    func install(in host: CALayer) {
        for layer in [ring, near, far] where layer !== ring || showsRing { host.insertSublayer(layer, at: 0) }
    }

    /// Shapes the shadows to a rounded rectangle filling `bounds` of the host.
    func layout(in bounds: CGRect, cornerRadius: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [ring, near, far] { layer.frame = bounds }
        let shape = CGRect(origin: .zero, size: bounds.size)
        // The ring has no blur and spreads half a point past the edge, so it reads as a hairline.
        ring.shadowPath = UIBezierPath(roundedRect: shape.insetBy(dx: -0.5, dy: -0.5), cornerRadius: cornerRadius + 0.5).cgPath
        let path = UIBezierPath(roundedRect: shape, cornerRadius: cornerRadius).cgPath
        near.shadowPath = path
        far.shadowPath = path
        CATransaction.commit()
    }

    func style(dark: Bool, pressed: Bool) {
        let strength = Float(Tune.edgeShadow.value) * (pressed ? Self.pressedFactor : 1)
        ring.shadowColor = (dark ? UIColor.white : UIColor.black).cgColor
        ring.shadowOpacity = strength * Self.ringOpacity
        near.shadowOpacity = dark ? 0 : strength * Self.nearOpacity
        far.shadowOpacity = dark ? 0 : strength * Self.farOpacity
    }
}

final class PhotoCell: PressableCell {
    let photoView = PhotoImageView()
    /// Plays a video or Live Photo over the thumbnail, from motion previews or a press and hold.
    let motion = MotionPreviewView()
    /// A small play or Live Photo symbol in the top-right corner, marking tiles that have motion.
    private let badge = UIImageView()
    /// A soft shade centred on the top-right corner, so the symbol stays visible on light photos
    /// without darkening the rest of the thumbnail.
    private let shade = CAGradientLayer()
    private static let shadeSize: CGFloat = 80
    /// Rounds and clips the photo, video and badge. The content view around it stays unclipped so it can
    /// cast the tile's shadow, and hiding the content view (as the viewer does while a photo flies out of
    /// its tile) hides the shadow with it.
    private let clip = UIView()
    private static var radius: CGFloat { Tune.tileCorner.value }
    /// No ring on photo tiles: the outline inside their edge already defines it.
    private let edge = EdgeShadow(showsRing: false)

    override init(frame: CGRect) {
        super.init(frame: frame)
        edge.install(in: contentView.layer)
        // The outline is the clip's border, which draws over the photo, video and badge inside it.
        clip.layer.borderWidth = PhotoOutline.width
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: PhotoCell, _: UITraitCollection) in cell.styleEdges() }
        // Softly rounded tiles for the masonry grid. The content view and photo carry the same radius as the
        // clip, so the viewer's opening animation starts from a matching shape.
        applyTuning()
        clip.clipsToBounds = true
        clip.isUserInteractionEnabled = false
        contentView.addSubview(clip)
        clip.pin(to: contentView)
        clip.addSubview(photoView)
        photoView.pin(to: clip)
        photoView.isUserInteractionEnabled = false
        clip.addSubview(motion)
        motion.pin(to: clip)
        shade.type = .radial
        // A radial gradient from the top-right corner, fading out over the whole shade square.
        shade.startPoint = CGPoint(x: 1, y: 0)
        shade.endPoint = CGPoint(x: 0, y: 1)
        shade.colors = [UIColor.black.withAlphaComponent(0.45), UIColor.black.withAlphaComponent(0.15), UIColor.black.withAlphaComponent(0)].map(\.cgColor)
        shade.locations = [0, 0.5, 1]
        clip.layer.addSublayer(shade)
        badge.tintColor = .white
        badge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 14)
        clip.addSubview(badge)
        badge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            badge.topAnchor.constraint(equalTo: clip.topAnchor, constant: 8),
            badge.trailingAnchor.constraint(equalTo: clip.trailingAnchor, constant: -8)
        ])
        showBadge(for: nil)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Resize the shade with the cell without an implicit animation.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let size = Self.shadeSize
        shade.frame = CGRect(x: contentView.bounds.maxX - size, y: 0, width: size, height: size)
        contentView.layer.shadowPath = UIBezierPath(roundedRect: contentView.bounds, cornerRadius: Self.radius).cgPath
        CATransaction.commit()
        edge.layout(in: contentView.bounds, cornerRadius: Self.radius)
    }

    override func pressChanged() { styleEdges() }

    /// The outline and edge shadows, which follow light and dark mode and the press.
    private func styleEdges() {
        clip.layer.borderColor = PhotoOutline.colour(for: traitCollection)
        edge.style(dark: traitCollection.userInterfaceStyle == .dark, pressed: isPressedDown)
    }

    /// Restyles the tile from the current `Tune` values: corners and shadow.
    func applyTuning() {
        for layer in [contentView.layer, clip.layer, photoView.layer] {
            layer.cornerRadius = Self.radius
            layer.cornerCurve = .continuous
        }
        contentView.layer.applySoftShadow()
        styleEdges()
        setNeedsLayout()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        photoView.reset()
        motion.stop()
        showBadge(for: nil)
    }

    /// Marks a video with a play symbol and a Live Photo with the Live Photo symbol. Still photos
    /// have no badge or shade. The cell's accessibility label carries the same information.
    func showBadge(for photo: Photo?) {
        let symbol = photo.flatMap { $0.isVideo ? "play.fill" : $0.isLive ? "livephoto" : nil }
        badge.image = symbol.flatMap { UIImage(systemName: $0) }
        badge.isHidden = symbol == nil
        shade.isHidden = symbol == nil
    }
}

/// A year or month in the grid: a small bento of photos from across the period, with its name and count
/// underneath. Tapping or pinching zooms into the period.
final class PeriodCell: PressableCell {
    /// The card: square for months and wide for years, like a printed photo with a border around it.
    private let card = UIView()
    /// The inner surface, inside the border. Clear for bento cards; filled with a key colour from the photos
    /// for colour cards, with the name written on it.
    private let surface = UIView()
    /// The bento of photos: the whole surface for bento cards, the top of it for colour cards. It clips its
    /// photos, so its corners are round while the corners between photos, inside the shape, stay square.
    private let mosaic = UIView()
    /// Casts a soft shadow under the card. It's a separate view because the card clips its photos, and
    /// clipping would cut off its own shadow.
    private let shadow = UIView()
    /// The tight edge shadows, on the shadow view so they press and tilt with the card.
    private let edge = EdgeShadow()
    /// A fine line around each photo on the card, drawn as one shape over them all. One shape, rather than a
    /// border on each photo, so where photo edges meet the card's rounded corner the line follows the curve
    /// instead of being cut off by it, and lines that overlap don't darken.
    private let outline = CAShapeLayer()
    /// On a colour card, a small shadow under the inset photos, lifting them slightly off the colour.
    private let photoShadow = UIView()
    /// On a colour card, how far the photos sit in from the surface's edges, so the colour wraps around them.
    private static var photoInset: CGFloat { Tune.photoInset.value }
    /// The photos' corners on a colour card, concentric with the surface's.
    private var photoRadius: CGFloat { max(0, innerRadius - Self.photoInset) }
    /// Only the card and its shadow press in and tilt; the title underneath stays put and level.
    override var pressedViews: [UIView] { [card, shadow] }
    private var tiles: [PhotoImageView] = []
    private var template: [CGRect] = []
    /// The photos on the card, in tile order: the first is the feature photo.
    private(set) var shownPhotoIDs: [String] = []
    /// The name under a bento card.
    private let title = label(font: PeriodCell.titleFont, color: .label)
    /// The name and detail inside a colour card.
    private let surfaceTitle = label(font: PeriodCell.titleFont, color: .white)
    private let surfaceDetail = label(font: PeriodCell.detailFont, color: UIColor.white.withAlphaComponent(0.6))
    private static let titleFont = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold), maximumPointSize: 26)
    private static let detailFont = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 13), maximumPointSize: 19)
    private static func surfaceTitleFont(large: Bool) -> UIFont {
        UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: large ? 30 : 20, weight: .medium), maximumPointSize: large ? 44 : 30)
    }
    /// Years use the same large bold title as the year breaks in Months.
    private var largeTitle = false
    private static func font(large: Bool) -> UIFont { large ? YearHeader.font : titleFont }
    private static let textGap: CGFloat = 8
    /// The gap between photos: a touch wider on the larger year cards, so the photos read as separate.
    private var gap: CGFloat { largeTitle ? Tune.yearGap.value : Tune.bentoGap.value }
    /// The white border around the photos: a touch thicker on the larger year cards, so it stays in proportion.
    static func border(years: Bool) -> CGFloat { years ? Tune.yearBorder.value : Tune.monthBorder.value }
    private var border: CGFloat { Self.border(years: largeTitle) }
    /// Where titles start: the photos' edge inside the border, plus a small optical nudge. A letter's side
    /// bearing and the photos' rounded corners make text set exactly on the edge look a touch too far left.
    static func textInset(years: Bool) -> CGFloat { border(years: years) + Tune.textNudge.value }
    private var textInset: CGFloat { Self.textInset(years: largeTitle) }
    /// Concentric corners: the inner radius is the card's minus the border, so the two curves run parallel.
    private static var outerRadius: CGFloat { Tune.cardCorner.value }
    private var innerRadius: CGFloat { max(0, Self.outerRadius - border) }
    /// Small tilts so the grid looks like prints laid on a table, as fractions of the largest (`Tune.tilt`,
    /// in degrees). Picked per card from its id, so a card keeps its tilt.
    private static let tilts: [CGFloat] = [-1, -0.625, -0.3125, 0.3125, 0.625, 1]
    private var tiltFraction: CGFloat = 0
    /// Space around the cards: the screen margin, between columns, and between rows. Year cards are larger,
    /// so their rows sit further apart than months'.
    static var margin: CGFloat { Tune.margin.value }
    static var columnSpacing: CGFloat { Tune.columnSpacing.value }
    static func rowSpacing(years: Bool) -> CGFloat { years ? Tune.yearRowSpacing.value : Tune.monthRowSpacing.value }

    // Colour cards.
    private var isColourCard = false
    /// Photos to consider for a colour card: spread across the period, so its most colourful moments can lead.
    private static let colourCandidates = 10
    private static let colourTiles = 3
    private static let neutralSurface = KeyColour.surface(from: nil)
    /// The chosen photos and key colour for each colour card, by period, so a card looks the same each time.
    private static var colourChoices: [String: (ids: [String], colour: UIColor)] = [:]
    private var colourRequests: [PHImageRequestID] = []
    private var colourToken = UUID()
    private weak var library: PhotoLibrary?

    /// The card's height for a given width: the card at `aspect` (height ÷ width; square for months, wider for
    /// years), plus a line for its name under bento cards. Colour cards carry their name inside.
    static func height(forWidth width: CGFloat, aspect: CGFloat, largeTitle: Bool) -> CGFloat {
        let label = Tuning.colourCards ? 0 : textGap + font(large: largeTitle).lineHeight
        return (width * aspect + label).rounded(.up)
    }

    /// The card's height in a cell of a given height: whatever the name underneath leaves.
    static func mosaicHeight(inCardOfHeight height: CGFloat, largeTitle: Bool) -> CGFloat {
        Tuning.colourCards ? height : height - textGap - font(large: largeTitle).lineHeight
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        // A border in the grouped-content colour: white in light mode, dark grey in dark mode.
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerCurve = .continuous
        card.isUserInteractionEnabled = false
        surface.layer.cornerCurve = .continuous
        surface.clipsToBounds = true
        mosaic.layer.cornerCurve = .continuous
        mosaic.clipsToBounds = true
        card.addSubview(surface)
        photoShadow.isUserInteractionEnabled = false
        photoShadow.layer.shadowColor = UIColor.black.cgColor
        surface.addSubview(photoShadow)
        surface.addSubview(mosaic)
        for text in [surfaceTitle, surfaceDetail] {
            text.numberOfLines = 1
            text.lineBreakMode = .byTruncatingTail
            surface.addSubview(text)
        }
        shadow.isUserInteractionEnabled = false
        edge.install(in: shadow.layer)
        outline.fillColor = nil
        outline.lineWidth = PhotoOutline.width
        // Above the photos, which are added later as subviews.
        outline.zPosition = 1
        mosaic.layer.addSublayer(outline)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: PeriodCell, _: UITraitCollection) in cell.styleEdges() }
        applyTuning()
        contentView.addSubview(shadow)
        contentView.addSubview(card)
        title.numberOfLines = 1
        title.lineBreakMode = .byTruncatingTail
        contentView.addSubview(title)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width
        let height = Self.mosaicHeight(inCardOfHeight: contentView.bounds.height, largeTitle: largeTitle).rounded()
        // Placed by bounds and centre rather than frame, so layout stays correct while they're tilted or pressed.
        card.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        card.center = CGPoint(x: width / 2, y: height / 2)
        surface.frame = card.bounds.insetBy(dx: border, dy: border)
        if isColourCard {
            // Photos across the top, inset so the colour wraps around them, then the name and detail on the
            // colour below, as on an editorial card.
            let inset = Tune.textInset.value
            let photoInset = Self.photoInset
            let photoHeight = (surface.bounds.height * Tune.photoArea.value).rounded()
            mosaic.frame = CGRect(x: photoInset, y: photoInset, width: surface.bounds.width - photoInset * 2,
                                  height: photoHeight - photoInset)
            photoShadow.frame = mosaic.frame
            photoShadow.layer.shadowPath = UIBezierPath(roundedRect: photoShadow.bounds, cornerRadius: photoRadius).cgPath
            let detailHeight = surfaceDetail.font.lineHeight
            surfaceDetail.frame = CGRect(x: inset, y: surface.bounds.height - inset - detailHeight,
                                         width: surface.bounds.width - inset * 2, height: detailHeight)
            let titleHeight = surfaceTitle.font.lineHeight
            surfaceTitle.frame = CGRect(x: inset, y: surfaceDetail.frame.minY - 2 - titleHeight,
                                        width: surface.bounds.width - inset * 2, height: titleHeight)
        } else {
            mosaic.frame = surface.bounds
        }
        shadow.bounds = card.bounds
        shadow.center = card.center
        // Giving the shadow its exact shape saves Core Animation working it out from the pixels every frame.
        shadow.layer.shadowPath = UIBezierPath(roundedRect: shadow.bounds, cornerRadius: Self.outerRadius).cgPath
        for (tile, frame) in zip(tiles, BentoLayout.frames(for: template, in: mosaic.bounds.size, gap: gap)) {
            tile.frame = frame
        }
        edge.layout(in: shadow.bounds, cornerRadius: Self.outerRadius)
        layoutOutline()
        // Lined up with the photos' edge inside the border, not the card's outer edge.
        title.frame = CGRect(x: textInset, y: height + Self.textGap, width: width - textInset - border, height: title.font.lineHeight)
    }

    /// Traces the photo area's rounded edge and each photo, inset by half the line's width so the line sits
    /// just inside the edge rather than straddling it.
    private func layoutOutline() {
        // The photos are rounded by whatever clips them: the surface on a bento card, the mosaic on a colour card.
        let radius = isColourCard ? photoRadius : innerRadius
        let inset = PhotoOutline.width / 2
        let path = UIBezierPath(roundedRect: mosaic.bounds.insetBy(dx: inset, dy: inset), cornerRadius: max(0, radius - inset))
        for tile in tiles where !tile.isHidden {
            path.append(UIBezierPath(rect: tile.frame.insetBy(dx: inset, dy: inset)))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outline.frame = mosaic.bounds
        outline.path = path.cgPath
        CATransaction.commit()
    }

    override func pressChanged() { styleEdges() }

    /// The outline and edge shadows, which follow light and dark mode and the press.
    private func styleEdges() {
        outline.strokeColor = PhotoOutline.colour(for: traitCollection)
        edge.style(dark: traitCollection.userInterfaceStyle == .dark, pressed: isPressedDown)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        tiles.forEach { $0.reset() }
        shownPhotoIDs = []
        cancelColourRequests()
    }

    /// Restyles the card from the current `Tune` values: corners, border, shadow and tilt.
    func applyTuning() {
        card.layer.cornerRadius = Self.outerRadius
        surface.layer.cornerRadius = innerRadius
        // On a colour card the photos are inset with their own concentric corners; on a bento card they fill
        // the surface, which rounds them.
        mosaic.layer.cornerRadius = isColourCard ? photoRadius : 0
        photoShadow.isHidden = !isColourCard
        photoShadow.layer.shadowOpacity = Float(Tune.photoShadowOpacity.value)
        photoShadow.layer.shadowRadius = Tune.photoShadowBlur.value
        photoShadow.layer.shadowOffset = CGSize(width: 0, height: Tune.photoShadowOffset.value)
        shadow.layer.applySoftShadow()
        styleEdges()
        applyTilt()
        setNeedsLayout()
    }

    private func applyTilt() {
        // Reduce Motion keeps cards level, for a calmer grid.
        let degrees = UIAccessibility.isReduceMotionEnabled ? 0 : tiltFraction * Tune.tilt.value
        restingTransform = CGAffineTransform(rotationAngle: degrees * .pi / 180)
        smoothEdges()
    }

    /// Core Animation doesn't smooth the straight edges of a rotated layer, so a tilted card's sides and the
    /// gaps between its photos look stepped. This asks for smoothed edges on every layer with a visible edge,
    /// but only while the card is tilted: a level card's edges sit on whole pixels and don't need it.
    private func smoothEdges() {
        let tilted = restingTransform != .identity
        for layer in [card.layer, surface.layer, mosaic.layer] + tiles.flatMap({ [$0.layer, $0.imageView.layer] }) {
            layer.allowsEdgeAntialiasing = tilted
        }
    }

    /// Shows a year, or with `months`, a month, as a card of photos from across it.
    func configure(_ group: PhotoGroup, library: PhotoLibrary, months: Bool) {
        self.library = library
        // Set first: the title's size and the card style decide how tall the photos are, and so what size
        // they're requested at.
        largeTitle = !months
        isColourCard = Tuning.colourCards
        title.font = Self.font(large: largeTitle)
        title.isHidden = isColourCard
        surfaceTitle.font = Self.surfaceTitleFont(large: largeTitle)
        surfaceTitle.isHidden = !isColourCard
        surfaceDetail.isHidden = !isColourCard
        applyTuning()
        tiltFraction = Self.tilts[Int(StableHash.of("tilt-" + group.id) % UInt64(Self.tilts.count))]
        applyTilt()

        let photos = group.photos
        if isColourCard {
            if let choice = Self.colourChoices[group.id] {
                let byID = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                show(choice.ids.compactMap { byID[$0] }, groupID: group.id)
                surface.backgroundColor = choice.colour
            } else {
                show(BentoLayout.crossSection(of: photos.count, count: Self.colourTiles).map { photos[$0] }, groupID: group.id)
                surface.backgroundColor = Self.neutralSurface
                chooseColourfulPhotos(from: photos, groupID: group.id)
            }
        } else {
            surface.backgroundColor = .clear
            show(BentoLayout.crossSection(of: photos.count, count: BentoLayout.maxTiles).map { photos[$0] }, groupID: group.id)
        }

        // The count isn't shown on bento cards, but VoiceOver still reads it.
        let count = photos.count == 1 ? "1 photo" : "\(photos.count.formatted()) photos"
        let date = photos.first?.date
        let name = months ? date?.formatted(.dateTime.month(.wide)) ?? group.title : group.title
        title.text = name
        surfaceTitle.text = name
        surfaceDetail.text = months ? date?.formatted(.dateTime.year()) ?? count : count
        let spoken = months ? date?.formatted(.dateTime.month(.wide).year()) ?? group.title : group.title
        accessibilityLabel = "\(spoken), \(count)"
        accessibilityHint = months ? "Show photos from this month" : "Explore this year"
    }

    /// Lays out and loads `picks` in the card's bento, the first as the feature photo.
    private func show(_ picks: [Photo], groupID: String) {
        guard let library else { return }
        shownPhotoIDs = picks.map(\.id)
        template = BentoLayout.template(photoCount: picks.count, id: groupID)
        while tiles.count < picks.count {
            let tile = PhotoImageView()
            tile.isUserInteractionEnabled = false
            mosaic.addSubview(tile)
            tiles.append(tile)
        }
        for (index, tile) in tiles.enumerated() { tile.isHidden = index >= picks.count }
        // New tiles need smoothed edges too if the card is tilted.
        smoothEdges()
        setNeedsLayout()
        layoutIfNeeded()
        let scale = window?.screen.scale ?? traitCollection.displayScale
        for (tile, photo) in zip(tiles, picks) {
            let size = tile.bounds.size == .zero ? CGSize(width: 300, height: 300) : tile.bounds.size
            tile.show(photo, library: library, size: CGSize(width: size.width * scale, height: size.height * scale))
        }
    }

    /// For a colour card, looks at small copies of photos from across the period, leads with the most
    /// colourful ones, and fills the card with the feature photo's key colour. Remembered per period.
    private func chooseColourfulPhotos(from photos: [Photo], groupID: String) {
        guard let library else { return }
        cancelColourRequests()
        let token = UUID()
        colourToken = token
        let candidates = BentoLayout.crossSection(of: photos.count, count: Self.colourCandidates).map { photos[$0] }
        var results: [Int: KeyColour.Analysis] = [:]
        var remaining = candidates.count
        for (index, photo) in candidates.enumerated() {
            var answered = false
            let request = library.image(for: photo, size: CGSize(width: 48, height: 48)) { [weak self] image, _, failed in
                // The first copy is enough to judge colour; later, sharper copies of the same photo are ignored.
                guard !answered, image != nil || failed else { return }
                answered = true
                if let image { results[index] = KeyColour.analyse(image) }
                remaining -= 1
                guard remaining == 0 else { return }
                let ranked = results.sorted { $0.value.colourfulness > $1.value.colourfulness }
                let chosen = ranked.prefix(Self.colourTiles).map { candidates[$0.key] }
                let picks = chosen.isEmpty ? Array(candidates.prefix(Self.colourTiles)) : chosen
                let colour = KeyColour.surface(from: ranked.first?.value.colour)
                Self.colourChoices[groupID] = (picks.map(\.id), colour)
                guard let self, self.colourToken == token else { return }
                if picks.map(\.id) != self.shownPhotoIDs {
                    UIView.transition(with: self.mosaic, duration: Motion.fade, options: .transitionCrossDissolve) {
                        self.show(picks, groupID: groupID)
                    }
                }
                UIView.animate(withDuration: Motion.fade) { self.surface.backgroundColor = colour }
            }
            colourRequests.append(request)
        }
    }

    private func cancelColourRequests() {
        colourToken = UUID()
        colourRequests.forEach { library?.cancel($0) }
        colourRequests = []
    }
}

/// In Months, a large year title that breaks the grid where one year ends and the next begins.
final class YearHeader: UICollectionReusableView {
    let title = label(font: YearHeader.font, color: .label)
    private lazy var leading = title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: PeriodCell.margin + PeriodCell.textInset(years: false))

    /// Keeps the title lined up with the photos' edge inside the month cards (it only appears in Months) when
    /// the margin or border is tuned.
    func applyTuning() { leading.constant = PeriodCell.margin + PeriodCell.textInset(years: false) }
    static let font = UIFontMetrics(forTextStyle: .title1).scaledFont(for: .systemFont(ofSize: 30, weight: .bold), maximumPointSize: 44)

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.numberOfLines = 1
        title.accessibilityTraits = .header
        addSubview(title)
        title.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            // Lines up with the photos inside the cards below, not the cards' outer edge.
            leading,
            title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),
            title.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

final class LibraryHeader: UICollectionReusableView {
    let heading = label(font: Palette.serif(36))
    let subtitle = label(font: .preferredFont(forTextStyle: .subheadline), color: Palette.secondary)
    let section = label(font: .preferredFont(forTextStyle: .headline))
    private let stack = UIStackView()
    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .vertical
        stack.spacing = 7
        [heading, subtitle, section].forEach { stack.addArrangedSubview($0) }
        stack.setCustomSpacing(27, after: subtitle)
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14)
        ])
        heading.accessibilityTraits = .header
        section.accessibilityTraits = .header
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
