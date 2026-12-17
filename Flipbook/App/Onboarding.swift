import UIKit

/// The first run: a welcome that says what Amber is, then a page that asks for photo access. It takes over
/// the whole screen while iOS hasn't asked for access yet, since there's nothing else to show until the person
/// has answered, then fades away.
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
            content.bottomAnchor.constraint(lessThanOrEqualTo: scroll.contentLayoutGuide.bottomAnchor, constant: -8),
        ]
        if centresContent {
            // Centre within the scrollable content so large text can scroll independently of the frame.
            let page = scroll.contentLayoutGuide
            let fits = page.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
            fits.priority = .defaultLow
            constraints.append(fits)
            constraints.append(content.centerYAnchor.constraint(equalTo: page.centerYAnchor))
        } else {
            constraints.append(content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8))
            constraints.append(content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -8))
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

/// The first page introduces view-only browsing before we ask for photo access.
final class WelcomeViewController: OnboardingPage {
    private let library: PhotoLibrary
    private let onFinish: () -> Void
    private let icon = AppIconView(size: 98)
    private var hasAppeared = false

    init(library: PhotoLibrary, onFinish: @escaping () -> Void) {
        self.library = library
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
        centresContent = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        // A slight tint separates the white icon from the canvas without a heavy shadow.
        view.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? .black : UIColor(red: 0.965, green: 0.976, blue: 0.973, alpha: 1)
        }
        content.spacing = 10
        content.addArrangedSubview(icon)
        content.setCustomSpacing(76, after: icon)

        let title = label("Welcome to Amber", font: Typeface.rounded(24, weight: .bold, scalingLike: .title2), color: .label)
        title.textAlignment = .center
        title.accessibilityTraits = .header
        content.addArrangedSubview(title)

        let description = label("Let little ones explore your photos without changing or sharing them.",
                                font: Typeface.rounded(.body), color: .secondaryLabel)
        description.textAlignment = .center
        content.addArrangedSubview(description)
        description.widthAnchor.constraint(lessThanOrEqualToConstant: 300).isActive = true

        let start = Self.primaryButton("Get Started") { [weak self] in
            guard let self else { return }
            self.navigationController?.pushViewController(PhotoAccessViewController(library: self.library, onFinish: self.onFinish), animated: true)
        }
        start.heightAnchor.constraint(greaterThanOrEqualToConstant: 54).isActive = true
        footer.isLayoutMarginsRelativeArrangement = true
        footer.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 24, trailing: 6)
        footer.addArrangedSubview(start)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasAppeared else { return }
        hasAppeared = true
        if !UIAccessibility.isReduceMotionEnabled { icon.glow() }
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
    private let shadows = [(0.05, 4.0, 3.0), (0.06, 12.0, 16.0)].map { opacity, radius, y in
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

    /// Briefly warm the light around the sun, leaving the artwork and its shadows still.
    func glow() {
        let light = CAGradientLayer()
        light.type = .radial
        light.bounds = CGRect(x: 0, y: 0, width: size * 0.5, height: size * 0.5)
        light.position = CGPoint(x: size * 0.612, y: size * 0.32)
        light.startPoint = CGPoint(x: 0.5, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 1)
        let sunlight = UIColor(red: 1, green: 0.98, blue: 0.8, alpha: 1)
        light.colors = [UIColor.white.cgColor, sunlight.cgColor, sunlight.withAlphaComponent(0).cgColor]
        light.locations = [0, 0.3, 1]
        light.opacity = 0
        image.layer.addSublayer(light)

        let glow = CABasicAnimation(keyPath: "opacity")
        glow.fromValue = 0
        glow.toValue = 0.55
        glow.duration = 0.85
        glow.autoreverses = true
        glow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        light.add(glow, forKey: "sunlight")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath(roundedRect: bounds, cornerRadius: size * 0.225).cgPath
        for shadow in shadows {
            shadow.frame = bounds
            shadow.shadowPath = path
        }
    }
}
