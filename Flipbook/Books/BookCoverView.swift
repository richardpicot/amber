import UIKit

final class BookCoverView: UIView {
    let photo = PhotoImageView()
    private let edition = label("THE DAYS WE KEEP", font: .systemFont(ofSize: 8, weight: .medium), color: UIColor.white.withAlphaComponent(0.78))
    private let year = label(font: Palette.serif(38), color: .white)
    private let bottom = label("A PHOTO BOOK", font: .systemFont(ofSize: 7, weight: .medium), color: UIColor.white.withAlphaComponent(0.7))
    private let spine = CAGradientLayer()
    private let seam = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 3
        clipsToBounds = true
        [photo, edition, year, bottom].forEach { addSubview($0) }
        [edition, year, bottom].forEach { $0.textAlignment = .center; $0.adjustsFontSizeToFitWidth = true; $0.numberOfLines = 1 }
        photo.isUserInteractionEnabled = false
        photo.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        photo.layer.borderWidth = 1
        spine.colors = [UIColor.black.withAlphaComponent(0.28).cgColor, UIColor.white.withAlphaComponent(0.08).cgColor, UIColor.black.withAlphaComponent(0.10).cgColor, UIColor.clear.cgColor]
        spine.locations = [0, 0.35, 0.55, 1]
        spine.startPoint = CGPoint(x: 0, y: 0.5)
        spine.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(spine)
        seam.backgroundColor = UIColor.white.withAlphaComponent(0.10).cgColor
        layer.addSublayer(seam)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ group: PhotoGroup, colorIndex: Int, library: PhotoLibrary) {
        backgroundColor = Palette.bookColors[colorIndex % Palette.bookColors.count]
        year.text = group.title
        if let image = group.photos.first { photo.show(image, library: library, size: CGSize(width: 900, height: 900)) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        edition.font = .systemFont(ofSize: max(7, w * 0.045), weight: .medium)
        edition.frame = CGRect(x: 18, y: h * 0.08, width: w - 30, height: h * 0.055)
        year.font = Palette.serif(w * 0.24)
        year.frame = CGRect(x: 16, y: h * 0.14, width: w - 28, height: h * 0.21)
        photo.frame = CGRect(x: w * 0.18, y: h * 0.39, width: w * 0.68, height: h * 0.43)
        bottom.font = .systemFont(ofSize: max(6, w * 0.037), weight: .medium)
        bottom.frame = CGRect(x: 18, y: h * 0.89, width: w - 30, height: h * 0.04)
        spine.frame = CGRect(x: 0, y: 0, width: w * 0.095, height: h)
        seam.frame = CGRect(x: w * 0.072, y: 0, width: 0.5, height: h)
    }
}

final class BookCell: UICollectionViewCell {
    let cover = BookCoverView()
    private let title = label(font: .preferredFont(forTextStyle: .subheadline))
    private let subtitle = label(font: .preferredFont(forTextStyle: .caption1), color: Palette.secondary)
    private let pages = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        pages.backgroundColor = UIColor(white: 0.89, alpha: 1)
        pages.layer.cornerRadius = 3
        contentView.addSubview(pages)
        contentView.addSubview(cover)
        contentView.addSubview(title)
        contentView.addSubview(subtitle)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 9
        layer.shadowOffset = CGSize(width: 2, height: 6)
        title.textAlignment = .center
        subtitle.textAlignment = .center
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "Open photo book"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func prepareForReuse() { super.prepareForReuse(); cover.photo.reset() }
    override func layoutSubviews() {
        super.layoutSubviews()
        let bookHeight = bounds.height - 56
        cover.frame = CGRect(x: 0, y: 0, width: bounds.width - 4, height: bookHeight)
        pages.frame = cover.frame.offsetBy(dx: 3, dy: 2)
        title.frame = CGRect(x: 0, y: bookHeight + 14, width: bounds.width, height: 21)
        subtitle.frame = CGRect(x: 0, y: bookHeight + 37, width: bounds.width, height: 18)
        layer.shadowPath = UIBezierPath(roundedRect: cover.frame, cornerRadius: 3).cgPath
    }
    func configure(_ group: PhotoGroup, index: Int, library: PhotoLibrary) {
        cover.configure(group, colorIndex: index, library: library)
        title.text = group.title
        subtitle.text = "\(group.photos.count.formatted()) photos"
        accessibilityLabel = "\(group.title), photo book, \(group.photos.count) photos"
    }
}
