import UIKit

/// The first run: a welcome that says what Amber is. It takes over the whole screen while iOS hasn't asked for
/// photo access yet, then fades to the library, where an overlay explains the request and iOS asks (see
/// `PhotoAccessGate`).
enum Onboarding {
    static func make(library: PhotoLibrary, onFinish: @escaping () -> Void) -> UIViewController {
        let navigation = OnboardingFlow(rootViewController: WelcomeViewController(onFinish: onFinish))
        // Over the library rather than replacing it, so the library is there to be uncovered as the welcome leaves.
        navigation.modalPresentationStyle = .overFullScreen
        navigation.transitioningDelegate = navigation.unveil
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        navigation.navigationBar.standardAppearance = appearance
        navigation.navigationBar.scrollEdgeAppearance = appearance
        navigation.navigationBar.tintColor = Palette.accentForeground
        return navigation
    }
}

/// The first-run flow's own type, so the library screen can tell it apart from the photo viewer.
final class OnboardingFlow: UINavigationController {
    /// Held here because `transitioningDelegate` is weak.
    let unveil = WelcomeUnveil()
}

/// How the welcome leaves for the library: its content fades, then its plain background clears from the top
/// down, uncovering the library's access screen, whose content rises in as the edge passes the middle. It
/// rhymes with the photos filling in top to bottom once access is granted.
///
/// Chosen from a prototype of four. Rejected: a plain cross-fade (nothing tied the two screens together); the gem
/// flying into the photo stack (the two sit close together, so the trip was too short to read); the welcome
/// lifting off like a cover (scaling up read as leaving, and felt heavier).
final class WelcomeUnveil: NSObject, UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning {
    static let contentFade: TimeInterval = 0.2
    static let wipe: TimeInterval = 0.6
    /// How soft the clearing edge is, as a share of the screen's height.
    static let softness: CGFloat = 0.3
    /// When the access screen's content starts to rise in, from Get Started: as the edge passes the middle.
    static var revealDelay: TimeInterval { UIAccessibility.isReduceMotionEnabled ? 0 : contentFade + wipe * 0.45 }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? { self }

    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval {
        UIAccessibility.isReduceMotionEnabled ? 0.3 : Self.contentFade + Self.wipe
    }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        guard let flow = context.viewController(forKey: .from) else { return context.completeTransition(true) }
        let screen = flow.view!
        let finish = { context.completeTransition(!context.transitionWasCancelled) }
        // Reduce Motion: one plain fade, no movement.
        guard !UIAccessibility.isReduceMotionEnabled, let page = (flow as? UINavigationController)?.viewControllers.first as? OnboardingPage else {
            UIView.animate(withDuration: transitionDuration(using: context), delay: 0, options: [.curveEaseOut]) {
                screen.alpha = 0
            } completion: { _ in finish() }
            return
        }
        // A mask that is opaque from its top edge down; sliding the edge down the screen clears it from the top.
        let mask = CAGradientLayer()
        mask.frame = screen.bounds
        mask.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        mask.locations = [NSNumber(value: -Self.softness), 0]
        screen.layer.mask = mask

        UIView.animate(withDuration: Self.contentFade, delay: 0, options: [.curveEaseOut]) {
            page.content.alpha = 0
            page.footer.alpha = 0
        } completion: { _ in
            let cleared = [NSNumber(value: 1), NSNumber(value: 1 + Self.softness)]
            CATransaction.begin()
            CATransaction.setCompletionBlock(finish)
            let wipe = CABasicAnimation(keyPath: "locations")
            wipe.fromValue = mask.locations
            wipe.toValue = cleared
            wipe.duration = Self.wipe
            wipe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            mask.locations = cleared
            mask.add(wipe, forKey: "wipe")
            CATransaction.commit()
        }
    }
}

/// The layout shared by the welcome and the no-access screen: content that scrolls if it has to, and a
/// footer pinned to the bottom with a note and the main button.
class OnboardingPage: UIViewController {
    let content = UIStackView()
    let footer = UIStackView()
    /// Centres the content in the space above the footer, for short pages. Otherwise it starts at the top.
    var centresContent = false
    private let scroll = UIScrollView()
    private static let margin: CGFloat = 24
    /// The widest the words and the button get, so lines stay easy to read on wide screens such as iPhone Duo's
    /// inner screen and iPad. Every iPhone screen is narrower than this once its margins are taken off.
    private static let maximumWidth: CGFloat = 440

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
        // One column for the words and the button, centred in the safe area, which leaves out a side status bar as
        // on iPhone Duo. It fills the width less the margins, up to `maximumWidth`.
        let column = UILayoutGuide()
        view.addLayoutGuide(column)
        let safe = view.safeAreaLayoutGuide
        let fill = column.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -2 * margin)
        fill.priority = .defaultHigh
        var constraints = [
            column.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            column.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -2 * margin),
            column.widthAnchor.constraint(lessThanOrEqualToConstant: Self.maximumWidth),
            fill,
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -16),
            footer.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -16),
            // Scrolls up and down only.
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            content.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: column.trailingAnchor),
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

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // At the largest text sizes the content runs under the footer; the scroll bar shows briefly so it's clear
        // there's more to read.
        if scroll.contentSize.height > scroll.bounds.height { scroll.flashScrollIndicators() }
    }

    /// A full-width glass button shared by the welcome and no-access screens.
    static func primaryButton(_ title: String, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.prominentGlass()
        configuration.title = title
        configuration.buttonSize = .large
        configuration.titleAlignment = .center
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = Typeface.rounded(.headline, weight: .semibold)
            // Set here: the glass style picks its own title colour and ignores `baseForegroundColor`.
            attributes.foregroundColor = Palette.onAccent
            // Centred lines, so a title that wraps at large text sizes stays centred: `titleAlignment` alone
            // leaves wrapped lines ragged left. Made here, as a paragraph style isn't Sendable.
            let centred = NSMutableParagraphStyle()
            centred.alignment = .center
            attributes.paragraphStyle = centred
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

/// Introduces view-only browsing before photo access is asked for.
final class WelcomeViewController: OnboardingPage {
    private let onFinish: () -> Void
    private let icon = GemView(width: 96)
    private var hasAppeared = false
    /// The entrance, in order: each part's start, spring, fade and how far it rises, plus a starting scale.
    /// Unhurried, as it's seen once: after a short beat the gem grows into place without bouncing, and as it settles
    /// the title, description and button drift up after it. The gaps between them shrink (0.45s, 0.15s, 0.12s) so
    /// they read as one slow wave rather than a queue, and every part is tappable as soon as it shows.
    private var entrance: [(view: UIView, delay: TimeInterval, duration: TimeInterval, bounce: CGFloat, fade: TimeInterval, rise: CGFloat, scale: CGFloat)] = []
    /// When the gem has settled, and the sun's glow can play.
    private static let gemLands: TimeInterval = 0.75

    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
        centresContent = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        // A slight tint, so the page reads as a soft surface rather than plain white.
        view.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? .black : UIColor(red: 0.965, green: 0.976, blue: 0.973, alpha: 1)
        }
        content.spacing = 10
        content.addArrangedSubview(icon)
        content.setCustomSpacing(60, after: icon)

        // The gem is centred; the words are aligned to the leading edge, lined up with the button's edge (the footer
        // insets it by 6 points), as in the welcome screens of Apple's own apps such as Health.
        let title = label("Welcome to Amber", font: Typeface.rounded(24, weight: .bold, scalingLike: .title2), color: .label)
        title.textAlignment = .natural
        title.accessibilityTraits = .header
        content.addArrangedSubview(title)

        let description = label("A simple, view-only photo library for little ones to explore freely, with no option to delete, edit, or share.",
                                font: Typeface.rounded(.body), color: .secondaryLabel)
        description.textAlignment = .natural
        content.addArrangedSubview(description)
        for text in [title, description] {
            text.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -12).isActive = true
        }

        // Apple asks that the button before a permission prompt doesn't pre-empt the answer, so it doesn't say
        // Allow. The library behind explains the request before iOS shows it.
        let start = Self.primaryButton("Get Started") { [weak self] in self?.onFinish() }
        start.accessibilityIdentifier = "getStarted"
        start.heightAnchor.constraint(greaterThanOrEqualToConstant: 54).isActive = true
        footer.isLayoutMarginsRelativeArrangement = true
        footer.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 24, trailing: 6)
        footer.addArrangedSubview(start)

        entrance = [
            (icon, 0.15, 0.9, 0, 0.5, 6, 0.85),
            (title, 0.6, 0.85, 0, 0.6, 16, 1),
            (description, 0.75, 0.85, 0, 0.6, 12, 1),
            (start, 0.87, 0.85, 0, 0.6, 8, 1),
        ]
        // Hidden until the entrance plays, so nothing shows in its final place first.
        for part in entrance { part.view.alpha = 0 }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasAppeared else { return }
        hasAppeared = true
        playEntrance()
    }

    private func playEntrance() {
        // Reduce Motion: no delays and no movement; everything fades in together.
        guard !UIAccessibility.isReduceMotionEnabled else {
            UIView.animate(withDuration: 0.5, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                for part in self.entrance { part.view.alpha = 1 }
            }
            return
        }
        for part in entrance {
            part.view.transform = CGAffineTransform(translationX: 0, y: part.rise).scaledBy(x: part.scale, y: part.scale)
            // Movement rides the spring; the fade is a quicker ease-out, so nothing lingers half-transparent while it
            // settles. Each part can be tapped the moment it shows.
            UIView.animate(springDuration: part.duration, bounce: part.bounce, initialSpringVelocity: 0, delay: part.delay,
                           options: [.allowUserInteraction]) {
                part.view.transform = .identity
            }
            UIView.animate(withDuration: part.fade, delay: part.delay, options: [.curveEaseOut, .allowUserInteraction]) {
                part.view.alpha = 1
            }
        }
        // The sun warms as the gem settles, rather than while it's still moving.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.gemLands) { [weak self] in self?.icon.glow() }
    }
}

/// The amber gem from the app icon, on its own without the icon's tile. Cut from the rendered icon (light and
/// dark versions), with a soft warm shadow, as if light passes through it onto the page.
final class GemView: UIView {
    private let image = UIImageView(image: UIImage(named: "AmberGem"))
    /// Where the sun sits in the artwork, as a share of its width and height.
    private static let sun = CGPoint(x: 0.655, y: 0.26)
    private let pressFeedback = UIImpactFeedbackGenerator(style: .soft)

    init(width: CGFloat) {
        super.init(frame: .zero)
        image.contentMode = .scaleAspectFit
        addSubview(image)
        image.pin(to: self)
        // A warm shadow traced from the gem's own outline.
        layer.shadowColor = UIColor(red: 1, green: 0.55, blue: 0, alpha: 1).cgColor
        // Kept tight: a wide, faint orange shadow shows banding on the light page, as a ring.
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 8)
        let size = image.image?.size ?? CGSize(width: 1, height: 1)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: width),
            heightAnchor.constraint(equalTo: widthAnchor, multiplier: size.height / size.width),
        ])
        isAccessibilityElement = false
        // Pressing the gem does nothing but feel nice: it squashes under the finger and bounces back when let go.
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        press.minimumPressDuration = 0
        press.cancelsTouchesInView = false
        addGestureRecognizer(press)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The picture inside scales, not the view itself, so a press never fights the entrance, which moves the view.
    /// Its shadow is traced from the picture, so it squashes and bounces along with it.
    @objc private func pressed(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            pressFeedback.impactOccurred(intensity: 0.6)
            UIView.animate(springDuration: 0.25, bounce: 0, initialSpringVelocity: 0, delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.image.transform = CGAffineTransform(scaleX: 0.86, y: 0.86)
            }
        case .ended, .cancelled, .failed:
            // Released with a push, so it springs past its size and wobbles back. Reduce Motion settles without it.
            let calm = UIAccessibility.isReduceMotionEnabled
            UIView.animate(springDuration: 0.65, bounce: calm ? 0 : 0.5, initialSpringVelocity: calm ? 0 : 6, delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.image.transform = .identity
            }
        default:
            break
        }
    }

    /// Briefly warm the light around the sun.
    func glow() {
        let diameter = bounds.width * 0.5
        let light = CAGradientLayer()
        light.type = .radial
        light.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        light.position = CGPoint(x: bounds.width * Self.sun.x, y: bounds.height * Self.sun.y)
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
        glow.duration = 1.1
        glow.autoreverses = true
        glow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        light.add(glow, forKey: "sunlight")
    }
}
