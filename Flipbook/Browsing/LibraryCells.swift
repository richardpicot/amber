import UIKit

/// The photo grid's header, laid out to match iOS Photos: a large title centred on a Liquid Glass button row,
/// with a subtitle beneath. The system draws the soft scroll edge behind it through
/// `UIScrollEdgeElementContainerInteraction`. A navigation bar isn't used here because its large title
/// collapses as content scrolls, while Photos keeps its title large at every scroll position.
final class PhotoLibraryHeader: UIView {
    let title = label(font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 34, weight: .bold), maximumPointSize: 44), color: .white)
    let subtitle = label(font: UIFontMetrics(forTextStyle: .callout).scaledFont(for: .systemFont(ofSize: 16, weight: .semibold), maximumPointSize: 21), color: .white)
    let menuButton = UIButton(configuration: .glass())

    init(scrollView: UIScrollView) {
        super.init(frame: .zero)
        let edge = UIScrollEdgeElementContainerInteraction()
        edge.scrollView = scrollView
        edge.edge = .top
        addInteraction(edge)

        title.numberOfLines = 1
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.7
        title.accessibilityTraits = .header
        title.accessibilityIdentifier = "visibleMonth"
        subtitle.numberOfLines = 1
        subtitle.adjustsFontSizeToFitWidth = true
        subtitle.accessibilityIdentifier = "libraryDateContext"

        menuButton.configuration?.image = UIImage(systemName: "line.3.horizontal.decrease")
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.accessibilityLabel = "View options"
        menuButton.accessibilityIdentifier = "viewOptions"

        [title, subtitle, menuButton].forEach { addSubview($0); $0.translatesAutoresizingMaskIntoConstraints = false }
        let margins = safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            // The same 44-point row, 16-point margins and baseline spacing as the Photos header.
            menuButton.topAnchor.constraint(equalTo: margins.topAnchor),
            menuButton.trailingAnchor.constraint(equalTo: margins.trailingAnchor, constant: -16),
            menuButton.widthAnchor.constraint(equalToConstant: 44),
            menuButton.heightAnchor.constraint(equalToConstant: 44),
            title.leadingAnchor.constraint(equalTo: margins.leadingAnchor, constant: 16),
            title.trailingAnchor.constraint(lessThanOrEqualTo: menuButton.leadingAnchor, constant: -12),
            title.centerYAnchor.constraint(equalTo: menuButton.centerYAnchor),
            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.trailingAnchor.constraint(lessThanOrEqualTo: margins.trailingAnchor, constant: -16),
            subtitle.firstBaselineAnchor.constraint(equalTo: title.lastBaselineAnchor, constant: 23),
            bottomAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Only the menu button takes touches. Drags and pinches that start on the title or blurred area
    /// reach the grid underneath, so the whole screen scrolls and pinches.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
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
