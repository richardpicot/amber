import UIKit

/// Pinned, translucent photo chrome. The grid continues behind the material.
final class PhotoLibraryChrome: UIView {
    let month = label(font: .preferredFont(forTextStyle: .largeTitle), color: .white)
    let detail = label(font: .preferredFont(forTextStyle: .subheadline), color: .white)
    let menuButton = UIButton(type: .system)
    private let material = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let fade = CAGradientLayer()
    var topInset: CGFloat = 0 { didSet { setNeedsLayout() } }
    var chromeHeight: CGFloat { topInset + month.font.lineHeight + detail.font.lineHeight + 38 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        overrideUserInterfaceStyle = .dark
        material.isUserInteractionEnabled = false
        addSubview(material)
        fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        material.layer.mask = fade
        month.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 34, weight: .bold), maximumPointSize: 48)
        month.numberOfLines = 1
        month.adjustsFontSizeToFitWidth = true
        month.minimumScaleFactor = 0.7
        month.accessibilityTraits = .header
        month.accessibilityIdentifier = "visibleMonth"
        detail.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15, weight: .semibold), maximumPointSize: 21)
        detail.numberOfLines = 1
        detail.adjustsFontSizeToFitWidth = true
        detail.accessibilityIdentifier = "libraryDateContext"
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) { configuration = .glass() }
        else { configuration = .gray(); configuration.background.backgroundColor = UIColor.white.withAlphaComponent(0.18) }
        configuration.image = UIImage(systemName: "line.3.horizontal.decrease")
        configuration.baseForegroundColor = .white
        configuration.cornerStyle = .capsule
        menuButton.configuration = configuration
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.accessibilityLabel = "View options"
        menuButton.accessibilityIdentifier = "viewOptions"
        [month, detail, menuButton].forEach { addSubview($0) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        material.frame = bounds
        fade.frame = material.bounds
        fade.locations = [0, NSNumber(value: max(0, 1 - 24 / bounds.height)), 1]
        let titleWidth = max(0, bounds.width - 100)
        month.frame = CGRect(x: 16, y: topInset + 4, width: titleWidth, height: month.font.lineHeight + 4)
        detail.frame = CGRect(x: 17, y: month.frame.maxY, width: bounds.width - 34, height: detail.font.lineHeight + 2)
        menuButton.frame = CGRect(x: bounds.width - 68, y: topInset + 4, width: 52, height: 52)
    }
}

final class PhotoCell: UICollectionViewCell {
    let photoView = PhotoImageView()
    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.addSubview(photoView)
        photoView.pin(to: contentView)
        photoView.isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func prepareForReuse() { super.prepareForReuse(); photoView.reset() }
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
