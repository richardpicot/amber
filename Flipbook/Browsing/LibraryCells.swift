import UIKit

/// A grid cell that shrinks slightly the moment a finger lands on it and springs back when it lifts, so
/// photos and cards feel pressable. Skipped under Reduce Motion.
class PressableCell: UICollectionViewCell {
    /// When the current press began. A quick tap lifts almost at once, so the release waits until the press
    /// has been visible for at least `minimumPress`.
    private var pressStart: CFTimeInterval = 0
    private static let minimumPress: CFTimeInterval = 0.1
    private static let pressedScale: CGFloat = 0.97
    /// The views that shrink on press. The whole cell by default; a card shrinks only its photos.
    var pressedViews: [UIView] { [self] }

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
            let transform = pressed ? CGAffineTransform(scaleX: Self.pressedScale, y: Self.pressedScale) : .identity
            self.pressedViews.forEach { $0.transform = transform }
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        for view in pressedViews {
            view.layer.removeAllAnimations()
            view.transform = .identity
        }
    }
}

extension CALayer {
    /// The soft, wide shadow under photos and cards: low opacity with a large blur, so they lift slightly off
    /// the page. Pair with a `shadowPath` matching the shape, which saves working it out from the pixels.
    func applySoftShadow() {
        shadowColor = UIColor.black.cgColor
        shadowOpacity = 0.12
        shadowRadius = 18
        shadowOffset = CGSize(width: 0, height: 8)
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
    private static let radius: CGFloat = 6

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Softly rounded tiles for the masonry grid. The content view and photo carry the same radius as the
        // clip, so the viewer's opening animation starts from a matching shape.
        for layer in [contentView.layer, clip.layer, photoView.layer] {
            layer.cornerRadius = Self.radius
            layer.cornerCurve = .continuous
        }
        contentView.layer.applySoftShadow()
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
    /// The bento area: square for months and wide for years, with generously rounded outer corners, holding
    /// up to `BentoLayout.maxTiles` photos. It clips its photos, so the card's outer corners are round while
    /// the corners between photos, inside the shape, stay square.
    private let mosaic = UIView()
    /// Casts a soft shadow under the bento. It's a separate view because the bento clips its photos, and
    /// clipping would cut off its own shadow.
    private let shadow = UIView()
    /// Only the photos and their shadow press in; the title underneath stays put.
    override var pressedViews: [UIView] { [mosaic, shadow] }
    private var tiles: [PhotoImageView] = []
    private var template: [CGRect] = []
    /// The photos on the card, in tile order: the first is the feature photo.
    private(set) var shownPhotoIDs: [String] = []
    private let title = label(font: PeriodCell.titleFont, color: .label)
    private static let titleFont = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold), maximumPointSize: 26)
    /// Years use the same large bold title as the year breaks in Months.
    private var largeTitle = false
    private static func font(large: Bool) -> UIFont { large ? YearHeader.font : titleFont }
    private static let textGap: CGFloat = 8
    private static let gap: CGFloat = 2
    private static let outerRadius: CGFloat = 24
    /// Space around the cards: the screen margin, between columns, and between rows.
    static let margin: CGFloat = 24
    static let columnSpacing: CGFloat = 20
    static let rowSpacing: CGFloat = 32

    /// The card's height for a given width: the bento at `aspect` (height ÷ width; square for months,
    /// wider for years) plus a line for its name.
    static func height(forWidth width: CGFloat, aspect: CGFloat, largeTitle: Bool) -> CGFloat {
        (width * aspect + textGap + font(large: largeTitle).lineHeight).rounded(.up)
    }

    /// The bento's height in a card of a given height: whatever the name underneath leaves.
    static func mosaicHeight(inCardOfHeight height: CGFloat, largeTitle: Bool) -> CGFloat {
        height - textGap - font(large: largeTitle).lineHeight
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        mosaic.layer.cornerRadius = Self.outerRadius
        mosaic.layer.cornerCurve = .continuous
        mosaic.clipsToBounds = true
        shadow.layer.applySoftShadow()
        shadow.isUserInteractionEnabled = false
        contentView.addSubview(shadow)
        contentView.addSubview(mosaic)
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
        // Placed by bounds and centre rather than frame, so layout stays correct while a press has them scaled.
        mosaic.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        mosaic.center = CGPoint(x: width / 2, y: height / 2)
        shadow.bounds = mosaic.bounds
        shadow.center = mosaic.center
        // Giving the shadow its exact shape saves Core Animation working it out from the pixels every frame.
        shadow.layer.shadowPath = UIBezierPath(roundedRect: shadow.bounds, cornerRadius: Self.outerRadius).cgPath
        for (tile, frame) in zip(tiles, BentoLayout.frames(for: template, in: mosaic.bounds.size, gap: Self.gap)) {
            tile.frame = frame
        }
        title.frame = CGRect(x: 2, y: height + Self.textGap, width: width - 4, height: title.font.lineHeight)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        tiles.forEach { $0.reset() }
        shownPhotoIDs = []
    }

    /// Shows a year, or with `months`, a month, as a bento of photos from across it.
    func configure(_ group: PhotoGroup, library: PhotoLibrary, months: Bool) {
        // Set first: the title's size decides how tall the bento is, and so what size its photos are requested at.
        largeTitle = !months
        title.font = Self.font(large: largeTitle)
        let photos = group.photos
        let picks = BentoLayout.crossSection(of: photos.count, count: BentoLayout.maxTiles).map { photos[$0] }
        shownPhotoIDs = picks.map(\.id)
        template = BentoLayout.template(photoCount: picks.count, id: group.id)
        while tiles.count < picks.count {
            let tile = PhotoImageView()
            tile.isUserInteractionEnabled = false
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

        // The count isn't shown, but VoiceOver still reads it.
        let count = photos.count == 1 ? "1 photo" : "\(photos.count.formatted()) photos"
        let date = photos.first?.date
        title.text = months ? date?.formatted(.dateTime.month(.wide)) ?? group.title : group.title
        let spoken = months ? date?.formatted(.dateTime.month(.wide).year()) ?? group.title : group.title
        accessibilityLabel = "\(spoken), \(count)"
        accessibilityHint = months ? "Show photos from this month" : "Explore this year"
    }
}

/// In Months, a large year title that breaks the grid where one year ends and the next begins.
final class YearHeader: UICollectionReusableView {
    let title = label(font: YearHeader.font, color: .label)
    static let font = UIFontMetrics(forTextStyle: .title1).scaledFont(for: .systemFont(ofSize: 30, weight: .bold), maximumPointSize: 44)

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.numberOfLines = 1
        title.accessibilityTraits = .header
        addSubview(title)
        title.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            // Lines up with the card titles below.
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: PeriodCell.margin + 2),
            title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -PeriodCell.margin),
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
