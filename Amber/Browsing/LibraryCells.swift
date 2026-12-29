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
    /// How far a press shrinks the cell.
    private static let pressScale: CGFloat = 0.97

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
            let transform = pressed ? CGAffineTransform(scaleX: Self.pressScale, y: Self.pressScale) : .identity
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
            view.transform = .identity
        }
        isPressedDown = false
    }
}

extension CALayer {
    /// The soft, wide shadow under photos and cards: low opacity with a large blur, so they lift slightly off
    /// the page. Light, since `AmbientGlow` adds the photo's own colour to it. Pair with a `shadowPath`
    /// matching the shape, which saves working it out from the pixels.
    @MainActor func applySoftShadow() {
        let values = ShadowStyle.values
        shadowColor = UIColor.black.cgColor
        shadowOpacity = Float(values.softOpacity)
        shadowRadius = values.softRadius
        shadowOffset = CGSize(width: 0, height: values.softOffset)
    }
}

/// The fine line just inside a photo's edge: half a point of 10% black in light mode, 10% white in dark. It
/// gives photos a consistent edge, so light ones don't bleed into a light page or dark ones into a dark page.
enum PhotoOutline {
    static let width: CGFloat = 0.5
    private static let opacity: CGFloat = 0.1

    static func colour(for traits: UITraitCollection) -> CGColor {
        (traits.userInterfaceStyle == .dark ? UIColor.white : UIColor.black).withAlphaComponent(opacity).cgColor
    }
}

/// The shadows that define the edge of a photo tile or card, layered over its soft shadow: a hairline ring
/// half a point past the edge, a close shadow just beneath it and a wider, deeper one. Dark shadows barely
/// show on a dark page, so dark mode keeps only the ring, in the tertiary background colour. In light mode, pressing
/// darkens them by a third. Each is its own layer, since a layer casts only one shadow. The layers have no
/// content, so only their shadows draw.
@MainActor final class EdgeShadow {
    private let ring = CALayer()
    private let near = CALayer()
    private let far = CALayer()
    /// The ring's colour in dark mode: the tertiary system background, a step lighter than the card's own grey,
    /// so the edge shows against both the card and the black page.
    private static let darkRing = UIColor.tertiarySystemBackground.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
    /// Whether the hairline ring is drawn. Photo tiles leave it out: their outline already marks the edge.
    private let showsRing: Bool

    init(showsRing: Bool = true) {
        self.showsRing = showsRing
        ring.shadowRadius = 0
        ring.shadowOffset = .zero
        for layer in [ring, near, far] { layer.shadowColor = UIColor.black.cgColor }
        applyValues()
    }

    /// Sets the blur and offset of each shadow from `ShadowStyle`. Opacities are set by `style`.
    func applyValues() {
        let values = ShadowStyle.values
        near.shadowRadius = values.nearRadius
        near.shadowOffset = CGSize(width: 0, height: values.nearOffset)
        far.shadowRadius = values.farRadius
        far.shadowOffset = CGSize(width: 0, height: values.farOffset)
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

    /// With `flat`, the wider shadow is left out, so a locked card sits flatter on the page with just its ring
    /// and close shadow.
    func style(dark: Bool, pressed: Bool, flat: Bool = false) {
        let values = ShadowStyle.values
        let strength = Float(pressed ? values.pressedFactor : 1)
        if dark {
            // A shadow's strength is set by its opacity, so the colour's own transparency goes there.
            var alpha: CGFloat = 0
            Self.darkRing.getRed(nil, green: nil, blue: nil, alpha: &alpha)
            ring.shadowColor = Self.darkRing.withAlphaComponent(1).cgColor
            ring.shadowOpacity = Float(alpha)
        } else {
            ring.shadowColor = UIColor.black.cgColor
            ring.shadowOpacity = strength * Float(values.ringOpacity)
        }
        near.shadowOpacity = dark ? 0 : strength * Float(values.nearOpacity)
        far.shadowOpacity = dark || flat ? 0 : strength * Float(values.farOpacity)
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
    /// Rounds and clips the photo, video and badge. The viewer hides it while the photo is open.
    let clip = UIView()
    /// The tile's shadows, behind the photo: the soft shadow, the edge shadows and the coloured glow. Kept apart
    /// from the photo so the viewer can fade them back in under a photo as it lands in its tile.
    let shadow = UIView()
    private static let radius: CGFloat = 6
    /// No ring on photo tiles: the outline inside their edge already defines it.
    private let edge = EdgeShadow(showsRing: false)
    /// The photo's colours, blurred, peeking out below it like a coloured shadow.
    private let glow = UIImageView()
    /// The photo the glow is made from, and the tile size it was made for. A photo can arrive before a reused
    /// cell has taken its new size, so the glow is made again once the tile's real size is known.
    private var glowSource: UIImage?
    private var glowSize: CGSize = .zero
    /// Whether the tile ends its column in the grid. Further up, the tile below covers most of a tile's glow;
    /// at the end of a column the whole glow shows on the empty page, so it's softer there to look the same.
    var endsColumn = false { didSet { if endsColumn != oldValue { styleEdges() } } }
    private static let endOfColumnGlow: CGFloat = 0.5

    override init(frame: CGRect) {
        super.init(frame: frame)
        shadow.isUserInteractionEnabled = false
        contentView.addSubview(shadow)
        shadow.pin(to: contentView)
        edge.install(in: shadow.layer)
        glow.isUserInteractionEnabled = false
        shadow.addSubview(glow)
        photoView.onImage = { [weak self] image in self?.updateGlow(with: image) }
        // The outline is the clip's border, which draws over the photo, video and badge inside it.
        clip.layer.borderWidth = PhotoOutline.width
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: PhotoCell, _: UITraitCollection) in
            cell.styleEdges()
            // Back in light mode, where the glow shows: make the one that dark mode had no use for.
            if let source = cell.glowSource, cell.glow.image == nil { cell.updateGlow(with: source) }
        }
        // Softly rounded tiles for the masonry grid. The content view and photo carry the same radius as the
        // clip, so the viewer's opening animation starts from a matching shape.
        for layer in [contentView.layer, shadow.layer, clip.layer, photoView.layer] {
            layer.cornerRadius = Self.radius
            layer.cornerCurve = .continuous
        }
        shadow.layer.applySoftShadow()
        styleEdges()
        clip.clipsToBounds = true
        clip.isUserInteractionEnabled = false
        // With a trackpad or mouse on iPad, the tile lights up under the pointer, as buttons do.
        hoverStyle = UIHoverStyle(effect: .highlight, shape: .rect(cornerRadius: Self.radius))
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
        // The shadow view fills the content view, so its bounds match the content view's.
        shadow.layer.shadowPath = UIBezierPath(roundedRect: contentView.bounds, cornerRadius: Self.radius).cgPath
        glow.frame = AmbientGlow.frame(around: contentView.bounds)
        CATransaction.commit()
        edge.layout(in: contentView.bounds, cornerRadius: Self.radius)
        if let glowSource, contentView.bounds.size != glowSize { updateGlow(with: glowSource) }
    }

    private func updateGlow(with image: UIImage) {
        glowSource = image
        guard let id = photoView.representedID else { return }
        // Dark mode shows no glow, so none is made.
        guard AmbientGlow.opacity(for: traitCollection) > 0 else { glowSize = .zero; return }
        let size = contentView.bounds.size
        // Not laid out at its new size yet: layoutSubviews makes the glow once it is.
        guard size.width > 0, size.height > 0, size == bounds.size else { glowSize = .zero; setNeedsLayout(); return }
        glowSize = size
        var cached = true
        AmbientGlow.make(key: AmbientGlow.key(for: id), size: size, cornerRadius: Self.radius, pieces: [.init(image: image, frame: CGRect(origin: .zero, size: size))]) { [weak self] glow in
            // Dropped if the cell has since moved to another photo or size.
            guard let self, self.photoView.representedID == id, self.glowSize == size else { return }
            AmbientGlow.show(glow, in: self.glow, fading: !cached)
        }
        cached = false
    }

    override func pressChanged() { styleEdges() }

    /// The outline and edge shadows, which follow light and dark mode and the press.
    private func styleEdges() {
        clip.layer.borderColor = PhotoOutline.colour(for: traitCollection)
        edge.style(dark: traitCollection.userInterfaceStyle == .dark, pressed: isPressedDown)
        glow.alpha = AmbientGlow.opacity(for: traitCollection) * (endsColumn ? Self.endOfColumnGlow : 1)
        glow.isHidden = glow.alpha == 0
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        glow.image = nil
        glowSource = nil
        glowSize = .zero
        endsColumn = false
        styleEdges()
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

/// A year or month in the grid: a small bento of photos from across the period, with its name underneath.
/// Tapping or pinching zooms into the period.
final class PeriodCell: PressableCell {
    /// The card: square for months and wide for years, like a printed photo with a border around it.
    private let card = UIView()
    /// The bento of photos, inside the border. It clips its photos, so its corners are round while the corners
    /// between photos, inside the shape, stay square.
    private let mosaic = UIView()
    /// Casts a soft shadow under the card. It's a separate view because the card clips its photos, and
    /// clipping would cut off its own shadow.
    private let shadow = UIView()
    /// The tight edge shadows, on the shadow view so they press with the card.
    private let edge = EdgeShadow()
    /// A fine line around each photo on the card, drawn as one shape over them all. One shape, rather than a
    /// border on each photo, so where photo edges meet the card's rounded corner the line follows the curve
    /// instead of being cut off by it, and lines that overlap don't darken.
    private let outline = CAShapeLayer()
    /// In dark mode, a half-point line just inside the card's edge, lighter along the top than the bottom, as if
    /// lit from above. It's a gradient seen through a mask shaped like the line.
    private let sheen = CAGradientLayer()
    private let sheenLine = CAShapeLayer()
    /// The sheen's white at the top and bottom of the card.
    private static let sheenTop: CGFloat = 0.18, sheenBottom: CGFloat = 0.06
    /// The card's photos, blurred, peeking out below it like a coloured shadow.
    private let glow = UIImageView()
    private var glowKey: String?
    private var glowPending = false
    /// The card size the glow was made for. A glow is made to one size, so when the card changes size, as
    /// when an iPad window is resized or rotated or an iPhone Duo opens, it's made again rather than stretched,
    /// which would push its colour out past the card's sides and corners.
    private var glowSize: CGSize = .zero
    /// On a locked card, a wash of the border's colour over the photos, so they look faded while the card itself
    /// stays solid on the page.
    private let veil = UIView()
    /// A small white padlock in the photos' top-right corner of a locked card, as the photo tiles mark videos.
    /// A soft shade in the corner, like the one behind a video tile's symbol, keeps it visible on pale photos.
    private let padlock = UIImageView(image: UIImage(systemName: "lock.fill"))
    private let padlockShade = CAGradientLayer()
    private static let padlockShadeSize: CGFloat = 64
    /// Only the card and its shadows press in; the title underneath stays put.
    override var pressedViews: [UIView] { [card, shadow, glow] }
    private var tiles: [PhotoImageView] = []
    private var template: [CGRect] = []
    /// The name under the card.
    private let title = label(font: PeriodCell.titleFont, color: .label)
    private static let titleFont = Typeface.rounded(17, weight: .semibold, scalingLike: .headline, maximum: 26)
    /// Years use the same large bold title as the year breaks in Months.
    private var largeTitle = false
    private static func font(large: Bool) -> UIFont { large ? YearHeader.font : titleFont }
    private static let textGap: CGFloat = 8
    /// The gap between photos: a touch wider on the larger year cards, so the photos read as separate.
    private var gap: CGFloat { largeTitle ? 3 : 2 }
    /// The white border around the photos: a touch thicker on the larger year cards, so it stays in proportion.
    static func border(years: Bool) -> CGFloat { years ? 8 : 6 }
    private var border: CGFloat { Self.border(years: largeTitle) }
    /// Where titles start: the photos' edge inside the border, plus a small optical nudge. A letter's side
    /// bearing and the photos' rounded corners make text set exactly on the edge look a touch too far left.
    static func textInset(years: Bool) -> CGFloat { border(years: years) + 2 }
    private var textInset: CGFloat { Self.textInset(years: largeTitle) }
    /// Concentric corners: the inner radius is the card's minus the border, so the two curves run parallel.
    private static let outerRadius: CGFloat = 28
    private var innerRadius: CGFloat { max(0, Self.outerRadius - border) }
    /// Space around the cards: the screen margin, between columns, and between rows. Year cards are larger,
    /// so their rows sit further apart than months'.
    static let margin: CGFloat = 20
    static let columnSpacing: CGFloat = 16
    static func rowSpacing(years: Bool) -> CGFloat { years ? 32 : 20 }
    private weak var library: PhotoLibrary?

    /// The card's height for a given width: the card at `aspect` (height ÷ width; square for months, wider for
    /// years), plus a line for its name underneath.
    static func height(forWidth width: CGFloat, aspect: CGFloat, largeTitle: Bool) -> CGFloat {
        (width * aspect + textGap + font(large: largeTitle).lineHeight).rounded(.up)
    }

    /// The card's height in a cell of a given height: whatever the name underneath leaves.
    static func mosaicHeight(inCardOfHeight height: CGFloat, largeTitle: Bool) -> CGFloat {
        height - textGap - font(large: largeTitle).lineHeight
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        // A border in the grouped-content colour: white in light mode, dark grey in dark mode.
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = Self.outerRadius
        card.layer.cornerCurve = .continuous
        card.isUserInteractionEnabled = false
        mosaic.layer.cornerCurve = .continuous
        mosaic.clipsToBounds = true
        card.addSubview(mosaic)
        shadow.isUserInteractionEnabled = false
        shadow.layer.applySoftShadow()
        edge.install(in: shadow.layer)
        outline.fillColor = nil
        outline.lineWidth = PhotoOutline.width
        // Above the photos, which are added later as subviews.
        outline.zPosition = 1
        mosaic.layer.addSublayer(outline)
        // Over the photos, under their outline.
        veil.backgroundColor = card.backgroundColor?.withAlphaComponent(Self.veilOpacity)
        veil.layer.zPosition = 0.5
        veil.isUserInteractionEnabled = false
        veil.isHidden = true
        mosaic.addSubview(veil)
        padlock.tintColor = .white
        padlock.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        padlock.layer.shadowColor = UIColor.black.cgColor
        padlock.layer.shadowOpacity = 0.3
        padlock.layer.shadowRadius = 3
        padlock.layer.shadowOffset = CGSize(width: 0, height: 1)
        // Above the veil, so it stays crisp white rather than washed out with the photos.
        padlock.layer.zPosition = 0.6
        padlock.isHidden = true
        padlockShade.type = .radial
        padlockShade.startPoint = CGPoint(x: 1, y: 0)
        padlockShade.endPoint = CGPoint(x: 0, y: 1)
        padlockShade.colors = [UIColor.black.withAlphaComponent(0.35), UIColor.black.withAlphaComponent(0.1), UIColor.black.withAlphaComponent(0)].map(\.cgColor)
        padlockShade.locations = [0, 0.5, 1]
        padlockShade.zPosition = 0.55
        padlockShade.isHidden = true
        // Moves and shows with the card at once, without Core Animation's implicit fades.
        padlockShade.actions = ["bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
        mosaic.layer.addSublayer(padlockShade)
        // The card's hint already says it's locked.
        padlock.isAccessibilityElement = false
        mosaic.addSubview(padlock)
        sheen.colors = [UIColor.white.withAlphaComponent(Self.sheenTop).cgColor, UIColor.white.withAlphaComponent(Self.sheenBottom).cgColor]
        sheenLine.fillColor = nil
        sheenLine.strokeColor = UIColor.black.cgColor
        sheenLine.lineWidth = PhotoOutline.width
        sheen.mask = sheenLine
        card.layer.addSublayer(sheen)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: PeriodCell, _: UITraitCollection) in
            cell.styleEdges()
            // Back in light mode, where the glow shows: make the one that dark mode had no use for.
            if cell.glow.image == nil { cell.updateGlow() }
        }
        styleEdges()
        glow.isUserInteractionEnabled = false
        contentView.addSubview(glow)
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
        // Placed by bounds and centre rather than frame, so layout stays correct while they're pressed.
        card.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        card.center = CGPoint(x: width / 2, y: height / 2)
        // With a trackpad or mouse on iPad, the card lights up under the pointer; its title below doesn't.
        hoverStyle = UIHoverStyle(effect: .highlight, shape: .fixedRect(CGRect(x: 0, y: 0, width: width, height: height),
                                                                        cornerRadius: Self.outerRadius))
        mosaic.frame = card.bounds.insetBy(dx: border, dy: border)
        mosaic.layer.cornerRadius = innerRadius
        veil.frame = mosaic.bounds
        let shade = Self.padlockShadeSize
        padlockShade.frame = CGRect(x: mosaic.bounds.maxX - shade, y: 0, width: shade, height: shade)
        padlock.sizeToFit()
        padlock.center = CGPoint(x: mosaic.bounds.maxX - 8 - padlock.bounds.width / 2, y: 8 + padlock.bounds.height / 2)
        shadow.bounds = card.bounds
        shadow.center = card.center
        let glowFrame = AmbientGlow.frame(around: card.bounds)
        glow.bounds = CGRect(origin: .zero, size: glowFrame.size)
        glow.center = CGPoint(x: card.center.x + glowFrame.midX - card.bounds.midX, y: card.center.y + glowFrame.midY - card.bounds.midY)
        // Giving the shadow its exact shape saves Core Animation working it out from the pixels every frame.
        shadow.layer.shadowPath = UIBezierPath(roundedRect: shadow.bounds, cornerRadius: Self.outerRadius).cgPath
        for (tile, frame) in zip(tiles, BentoLayout.frames(for: template, in: mosaic.bounds.size, gap: gap)) {
            tile.frame = frame
        }
        edge.layout(in: shadow.bounds, cornerRadius: Self.outerRadius)
        layoutOutline()
        layoutSheen()
        // Lined up with the photos' edge inside the border, not the card's outer edge.
        title.frame = CGRect(x: textInset, y: height + Self.textGap, width: width - textInset - border, height: title.font.lineHeight)
        if glowKey != nil, glowSize != .zero, card.bounds.size != glowSize { scheduleGlow() }
    }

    /// Traces the photo area's rounded edge and each photo, inset by half the line's width so the line sits
    /// just inside the edge rather than straddling it.
    private func layoutOutline() {
        let inset = PhotoOutline.width / 2
        let path = UIBezierPath(roundedRect: mosaic.bounds.insetBy(dx: inset, dy: inset), cornerRadius: max(0, innerRadius - inset))
        for tile in tiles where !tile.isHidden {
            path.append(UIBezierPath(rect: tile.frame.insetBy(dx: inset, dy: inset)))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outline.frame = mosaic.bounds
        outline.path = path.cgPath
        CATransaction.commit()
    }

    /// Traces the card's edge, inset by half the line's width so the line sits just inside it.
    private func layoutSheen() {
        let inset = PhotoOutline.width / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheen.frame = card.bounds
        sheenLine.frame = card.bounds
        sheenLine.path = UIBezierPath(roundedRect: card.bounds.insetBy(dx: inset, dy: inset), cornerRadius: Self.outerRadius - inset).cgPath
        CATransaction.commit()
    }

    override func pressChanged() { styleEdges() }

    /// The outline, sheen and edge shadows, which follow light and dark mode and the press.
    private func styleEdges() {
        outline.strokeColor = PhotoOutline.colour(for: traitCollection)
        glow.alpha = AmbientGlow.opacity(for: traitCollection)
        glow.isHidden = glow.alpha == 0
        sheen.isHidden = traitCollection.userInterfaceStyle != .dark
        // A locked card keeps its ring and close shadow but loses the wider, soft and coloured ones, so it sits
        // flatter.
        glow.isHidden = glow.isHidden || locked
        shadow.layer.shadowOpacity = locked ? 0 : Float(ShadowStyle.values.softOpacity)
        edge.style(dark: traitCollection.userInterfaceStyle == .dark, pressed: isPressedDown, flat: locked)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        tiles.forEach { $0.reset() }
        glow.image = nil
        glowKey = nil
        glowSize = .zero
        styleEdges()
    }

    /// Shows a year, or with `months`, a month, as a card of photos from across it.
    /// Without the full version, a card with none of the free photos has faded photos, a fainter name and none of
    /// its larger shadows, and tapping it offers the
    /// full version.
    var locked = false {
        didSet {
            veil.isHidden = !locked
            padlock.isHidden = !locked
            padlockShade.isHidden = !locked
            title.textColor = locked ? .tertiaryLabel : .label
            styleEdges()
            accessibilityHint = locked ? lockedHint : openHint
        }
    }
    private static let veilOpacity: CGFloat = 0.6
    private var openHint: String?
    private var lockedHint: String?

    func configure(_ group: PhotoGroup, library: PhotoLibrary, months: Bool) {
        self.library = library
        // Set first: the title's size decides how tall the photos are, and so what size they're requested at.
        largeTitle = !months
        title.font = Self.font(large: largeTitle)
        setNeedsLayout()

        let photos = group.photos
        show(BentoLayout.crossSection(of: photos.count, count: BentoLayout.maxTiles).map { photos[$0] }, groupID: group.id)

        // The count isn't shown on the card, but VoiceOver still reads it.
        let count = photos.count == 1 ? "1 photo" : "\(photos.count.formatted()) photos"
        let date = photos.first?.date
        title.text = months ? date?.formatted(.dateTime.month(.wide)) ?? group.title : group.title
        let spoken = months ? date?.formatted(.dateTime.month(.wide).year()) ?? group.title : group.title
        accessibilityLabel = "\(spoken), \(count)"
        openHint = months ? "Show photos from this month" : "Explore this year"
        lockedHint = months ? "Shows how to unlock this month" : "Shows how to unlock this year"
        accessibilityHint = locked ? lockedHint : openHint
    }

    /// Lays out and loads `picks` in the card's bento, the first as the feature photo.
    private func show(_ picks: [Photo], groupID: String) {
        guard let library else { return }
        template = BentoLayout.template(photoCount: picks.count, id: groupID)
        glowKey = groupID
        while tiles.count < picks.count {
            let tile = PhotoImageView()
            tile.isUserInteractionEnabled = false
            tile.onImage = { [weak self] _ in self?.scheduleGlow() }
            mosaic.addSubview(tile)
            tiles.append(tile)
        }
        for (index, tile) in tiles.enumerated() { tile.isHidden = index >= picks.count }
        setNeedsLayout()
        layoutIfNeeded()
        let scale = window?.screen.scale ?? traitCollection.displayScale
        for (tile, photo) in zip(tiles, picks) {
            let size = tile.bounds.size == .zero ? CGSize(width: 300, height: 300) : tile.bounds.size
            tile.show(photo, library: library, size: CGSize(width: size.width * scale, height: size.height * scale))
        }
    }

    /// Rebuilds the glow once this pass's photos have arrived, so several arriving together make one glow.
    private func scheduleGlow() {
        guard !glowPending else { return }
        glowPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.glowPending = false
            self.updateGlow()
        }
    }

    /// The glow is the card's photos as they sit in the bento, stretched to the card's edge, so their colour
    /// reaches past the white border. It's remade as more of them load; the key names the photos in it, so a
    /// glow made before they all arrived, or for other photos, isn't reused.
    private func updateGlow() {
        guard let groupID = glowKey, mosaic.bounds.width > 0, mosaic.bounds.height > 0 else { return }
        // Dark mode shows no glow, so none is made.
        guard AmbientGlow.opacity(for: traitCollection) > 0 else { return }
        let shown = tiles.filter { !$0.isHidden }
        let stretch = CGAffineTransform(scaleX: card.bounds.width / mosaic.bounds.width, y: card.bounds.height / mosaic.bounds.height)
        let loaded = shown.filter { $0.imageView.image != nil }
        let pieces = loaded.compactMap { tile in
            tile.imageView.image.map { AmbientGlow.Piece(image: $0, frame: tile.frame.applying(stretch)) }
        }
        guard !pieces.isEmpty else { return }
        // Names the photos themselves, in the order they sit on the card. The same month can show different
        // photos, or the same ones in different places, in another album or sort order, or once more arrive.
        let photos = loaded.compactMap { $0.representedID.map(AmbientGlow.key(for:)) }.joined(separator: ",")
        let key = "\(groupID)#\(photos)/\(shown.count)"
        let size = card.bounds.size
        glowSize = size
        var cached = true
        AmbientGlow.make(key: key, size: size, cornerRadius: Self.outerRadius, pieces: pieces) { [weak self] glow in
            // A glow for an earlier size can finish after the card has changed size again.
            guard let self, self.glowKey == groupID, self.glowSize == size else { return }
            AmbientGlow.show(glow, in: self.glow, fading: !cached)
        }
        cached = false
    }
}

/// In Months, a large year title that breaks the grid where one year ends and the next begins.
final class YearHeader: UICollectionReusableView {
    let title = label(font: YearHeader.font, color: .label)
    static let font = Typeface.rounded(30, weight: .bold, scalingLike: .title1, maximum: 44)

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.numberOfLines = 1
        title.accessibilityTraits = .header
        addSubview(title)
        title.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            // Lines up with the photos inside the month cards below, not the cards' outer edge.
            title.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: PeriodCell.margin + PeriodCell.textInset(years: false)),
            title.trailingAnchor.constraint(lessThanOrEqualTo: safeAreaLayoutGuide.trailingAnchor, constant: -16),
            title.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
