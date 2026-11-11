import UIKit

final class PhotoCell: UICollectionViewCell {
    let photoView = PhotoImageView()
    /// Plays a video or Live Photo over the thumbnail, from motion previews or a press and hold.
    let motion = MotionPreviewView()
    /// A small play or Live Photo symbol in the top-right corner, marking tiles that have motion.
    private let badge = UIImageView()
    /// A soft shade centred on the top-right corner, so the symbol stays visible on light photos
    /// without darkening the rest of the thumbnail.
    private let shade = CAGradientLayer()
    private static let shadeSize: CGFloat = 80

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Softly rounded tiles for the masonry grid. The cell clips the video shade; the photo carries
        // the same radius so the viewer's opening animation starts from a matching shape.
        for layer in [contentView.layer, photoView.layer] {
            layer.cornerRadius = 6
            layer.cornerCurve = .continuous
        }
        contentView.clipsToBounds = true
        contentView.addSubview(photoView)
        photoView.pin(to: contentView)
        photoView.isUserInteractionEnabled = false
        contentView.addSubview(motion)
        motion.pin(to: contentView)
        shade.type = .radial
        // A radial gradient from the top-right corner, fading out over the whole shade square.
        shade.startPoint = CGPoint(x: 1, y: 0)
        shade.endPoint = CGPoint(x: 0, y: 1)
        shade.colors = [UIColor.black.withAlphaComponent(0.45), UIColor.black.withAlphaComponent(0.15), UIColor.black.withAlphaComponent(0)].map(\.cgColor)
        shade.locations = [0, 0.5, 1]
        contentView.layer.addSublayer(shade)
        badge.tintColor = .white
        // Bold, a step above the controls: small symbols over busy photos need the extra weight.
        badge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
        contentView.addSubview(badge)
        badge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            badge.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            badge.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8)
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

final class PeriodCell: UICollectionViewCell {
    let photoView = PhotoImageView()
    private let gradient = CAGradientLayer()
    private let title = label(font: Palette.serif(28), color: .white)
    private let count = label(font: .preferredFont(forTextStyle: .caption1), color: .white)

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 12
        contentView.clipsToBounds = true
        contentView.addSubview(photoView)
        photoView.pin(to: contentView)
        photoView.isUserInteractionEnabled = false
        gradient.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.65).cgColor]
        gradient.locations = [0.35, 1]
        photoView.layer.addSublayer(gradient)
        let stack = UIStackView(arrangedSubviews: [title, count])
        stack.axis = .vertical
        stack.spacing = 4
        contentView.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16)
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() { super.layoutSubviews(); gradient.frame = bounds }
    override func prepareForReuse() { super.prepareForReuse(); photoView.reset() }
    func configure(_ group: PhotoGroup, library: PhotoLibrary, months: Bool) {
        title.text = months ? group.photos.first?.date?.formatted(.dateTime.month(.wide)) ?? group.title : group.title
        count.text = "\(group.photos.count.formatted()) photos"
        accessibilityLabel = "\(group.title), \(count.text!)"
        accessibilityHint = months ? "Show photos from this month" : "Explore this year"
        guard let photo = group.photos.first else { return }
        photoView.show(photo, library: library, size: CGSize(width: 700, height: 800))
    }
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
