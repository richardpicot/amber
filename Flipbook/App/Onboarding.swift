import UIKit

/// The first run: a welcome that says what Amber is, then a page that asks for photo access. It takes over
/// the whole screen while iOS hasn't asked for access yet, since there's nothing else to show until the person
/// has answered, then fades away. Modelled on Bottle Cap's welcome.
enum Onboarding {
    static func make(library: PhotoLibrary, onFinish: @escaping () -> Void) -> UIViewController {
        let navigation = OnboardingFlow(rootViewController: WelcomeViewController(library: library, onFinish: onFinish))
        // No visible bar, but the access page still gets a Back button.
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        navigation.navigationBar.standardAppearance = appearance
        navigation.navigationBar.scrollEdgeAppearance = appearance
        navigation.navigationBar.tintColor = Palette.accentForeground
        navigation.modalPresentationStyle = .fullScreen
        // Fades out once access is answered, revealing the library or the no-access screen underneath.
        navigation.modalTransitionStyle = .crossDissolve
        return navigation
    }
}

/// The first-run flow's own type, so the library screen can tell it apart from the photo viewer.
final class OnboardingFlow: UINavigationController {}

/// The layout shared by the first-run pages and the no-access screen: content that scrolls if it has to, and a
/// footer pinned to the bottom with a note and the main button.
class OnboardingPage: UIViewController {
    let content = UIStackView()
    let footer = UIStackView()
    /// Centres the content in the space above the footer, for short pages. Otherwise it starts at the top.
    var centresContent = false
    private let scroll = UIScrollView()
    private static let margin: CGFloat = 24

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        content.axis = .vertical
        content.alignment = .center
        content.spacing = 16
        footer.axis = .vertical
        footer.alignment = .fill
        footer.spacing = 20
        scroll.alwaysBounceVertical = false
        view.addSubview(scroll)
        view.addSubview(footer)
        scroll.addSubview(content)
        for part in [scroll, footer, content] as [UIView] { part.translatesAutoresizingMaskIntoConstraints = false }
        let margin = Self.margin
        var constraints = [
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -16),
            footer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            footer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            footer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: margin),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -margin),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * margin),
            content.topAnchor.constraint(greaterThanOrEqualTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -8),
        ]
        if centresContent {
            // Centred when it fits; when text is very large, it scrolls from the top instead.
            let centring = content.centerYAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerYAnchor)
            centring.priority = .defaultHigh
            constraints.append(centring)
        } else {
            constraints.append(content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8))
        }
        NSLayoutConstraint.activate(constraints)
    }

    /// A full-width glass button shared by the welcome and photo access screens.
    static func primaryButton(_ title: String, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.prominentGlass()
        configuration.title = title
        configuration.buttonSize = .large
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = Typeface.rounded(.headline, weight: .semibold)
            // Set here: the glass style picks its own title colour and ignores `baseForegroundColor`.
            attributes.foregroundColor = Palette.onAccent
            return attributes
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.tintColor = Palette.accent
        return button
    }

    /// The small print above the button.
    static func note(_ text: String) -> UILabel {
        let note = label(text, font: Typeface.rounded(.footnote), color: .secondaryLabel)
        note.textAlignment = .center
        return note
    }

    /// A large, bold, centred page title.
    static func title(_ text: String) -> UILabel {
        let title = label(text, font: Typeface.rounded(34, weight: .bold, scalingLike: .largeTitle, maximum: 48), color: .label)
        title.textAlignment = .center
        title.accessibilityTraits = .header
        return title
    }

    /// Centred body text under a title.
    static func body(_ text: String) -> UILabel {
        let body = label(text, font: Typeface.rounded(.title3), color: .secondaryLabel)
        body.textAlignment = .center
        return body
    }

    /// The reassurance shown wherever Amber asks for photos.
    static let viewOnlyNote = "Amber can only look. It can’t delete, edit, favourite or share anything."
}

/// What Amber is, in three points, under the app icon.
final class WelcomeViewController: OnboardingPage {
    private let library: PhotoLibrary
    private let onFinish: () -> Void

    init(library: PhotoLibrary, onFinish: @escaping () -> Void) {
        self.library = library
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let icon = AppIconView(size: 104)
        content.addArrangedSubview(icon)
        let title = label(font: Typeface.rounded(40, weight: .bold, scalingLike: .largeTitle, maximum: 56), color: .label)
        title.textAlignment = .center
        title.accessibilityTraits = .header
        let text = NSMutableAttributedString(string: "Welcome to\n")
        text.append(NSAttributedString(string: "Amber", attributes: [.foregroundColor: Palette.accentForeground]))
        title.attributedText = text
        content.addArrangedSubview(title)
        content.setCustomSpacing(32, after: title)

        let features = UIStackView(arrangedSubviews: [
            Self.feature(symbol: "square.grid.2x2.fill", title: "Years, months and moments",
                         detail: "Pinch or tap to zoom from years to months to every photo."),
            Self.feature(symbol: "hand.raised.fill", title: "Made for little hands",
                         detail: "There’s no delete, edit or share, so nothing can be changed by accident."),
            Self.feature(symbol: "lock.fill", title: "Private by design",
                         detail: "Amber only shows your photos. It uploads nothing and has no tracking."),
        ])
        features.axis = .vertical
        features.spacing = 20
        content.addArrangedSubview(features)
        features.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true

        footer.addArrangedSubview(Self.primaryButton("Continue") { [weak self] in
            guard let self else { return }
            self.navigationController?.pushViewController(PhotoAccessViewController(library: self.library, onFinish: self.onFinish), animated: true)
        })
    }

    /// A symbol beside a bold line and a sentence. VoiceOver reads the row as one item.
    private static func feature(symbol: String, title: String, detail: String) -> UIView {
        let image = UIImageView(image: UIImage(systemName: symbol))
        image.preferredSymbolConfiguration = .init(font: Typeface.rounded(.title2), scale: .large)
        image.tintColor = Palette.accentForeground
        image.contentMode = .center
        image.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([image.widthAnchor.constraint(equalToConstant: 40), image.heightAnchor.constraint(equalToConstant: 40)])
        let heading = label(title, font: Typeface.rounded(.body, weight: .semibold), color: .label)
        let body = label(detail, font: Typeface.rounded(.body), color: .secondaryLabel)
        let text = UIStackView(arrangedSubviews: [heading, body])
        text.axis = .vertical
        text.spacing = 2
        let row = UIStackView(arrangedSubviews: [image, text])
        row.alignment = .top
        row.spacing = 16
        row.isAccessibilityElement = true
        row.accessibilityLabel = "\(title). \(detail)"
        return row
    }
}

/// Explains what iOS is about to ask, then asks. Whatever the answer, the flow fades away: with access, the
/// photos load underneath; without it, the screen underneath explains how to turn it on.
final class PhotoAccessViewController: OnboardingPage {
    private let library: PhotoLibrary
    private let onFinish: () -> Void
    private var button: UIButton!

    init(library: PhotoLibrary, onFinish: @escaping () -> Void) {
        self.library = library
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        content.addArrangedSubview(Self.title("Choose your photos"))
        let body = Self.body("Next, iOS asks which photos Amber can show. Choose your whole library, or just the ones for little hands.")
        content.addArrangedSubview(body)
        content.setCustomSpacing(40, after: body)
        let fan = PhotoFanView()
        content.addArrangedSubview(fan)
        fan.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true

        footer.addArrangedSubview(Self.note(Self.viewOnlyNote))
        // Apple asks that the button before a permission prompt doesn't pre-empt the answer, so it says
        // Continue rather than Allow.
        button = Self.primaryButton("Continue") { [weak self] in self?.ask() }
        button.accessibilityIdentifier = "requestPhotoAccess"
        footer.addArrangedSubview(button)
    }

    private func ask() {
        button.configuration?.showsActivityIndicator = true
        button.isEnabled = false
        navigationItem.hidesBackButton = true
        library.requestAccess { [weak self] in self?.onFinish() }
    }
}

/// The app icon, with soft stacked shadows so it sits above the page as on the Home Screen.
private final class AppIconView: UIView {
    private let shadows = [(0.1, 4.0, 4.0), (0.1, 7.0, 14.0), (0.05, 9.5, 32.0)].map { opacity, radius, y in
        let layer = CALayer()
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = Float(opacity)
        layer.shadowRadius = radius
        layer.shadowOffset = CGSize(width: 0, height: y)
        return layer
    }
    private let image = UIImageView(image: UIImage(named: "AppIconArtwork"))
    private let size: CGFloat

    init(size: CGFloat) {
        self.size = size
        super.init(frame: .zero)
        for shadow in shadows { layer.addSublayer(shadow) }
        // About the share of the width that iOS rounds icon corners by.
        image.layer.cornerRadius = size * 0.225
        image.layer.cornerCurve = .continuous
        image.clipsToBounds = true
        addSubview(image)
        image.pin(to: self)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: size), heightAnchor.constraint(equalToConstant: size)])
        isAccessibilityElement = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath(roundedRect: bounds, cornerRadius: size * 0.225).cgPath
        for shadow in shadows {
            shadow.frame = bounds
            shadow.shadowPath = path
        }
    }
}
