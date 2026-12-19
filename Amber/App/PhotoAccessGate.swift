import CoreImage
import UIKit

/// What the library shows while iOS is asked for photo access, straight after the welcome: faint placeholder
/// tiles laid out like the photo grid, with a stack of two photos, the reason for asking and a button in front.
/// With access, the overlay fades and the real photos fill in over the placeholders, top to bottom. If access is
/// declined, the same overlay stays, saying access is off, with a button that opens Settings.
///
/// The placeholders sit behind the grid and the overlay in front of it, so the photos can appear between them.
enum PhotoAccessGate {
    static let title = "Amber needs access to your photo library"
    static let subtitle = "so you can view your photos"
    static let declinedTitle = "Photo access is off"
    static let declinedSubtitle = "Turn it on in Settings so you can view your photos"
}

/// Faint tiles, placed by the same masonry layout as real photos so the grid that replaces them lands in a
/// familiar shape. Decorative, so VoiceOver skips it.
final class PlaceholderGridView: UIView {
    private var tiles: [UIView] = []
    /// A repeating mix of tile shapes, like a library of landscape and portrait photos.
    private static let ratios: [CGFloat] = [1.33, 0.75, 1, 1.5, 0.8, 1.2, 0.7, 1.4, 1.1, 0.9]
    /// Faint, so the photo stack and text in front stay the focus: a little under half the strength of
    /// `quaternarySystemFill`, the faintest system fill.
    private static let fill = UIColor { traits in
        UIColor(red: 0.46, green: 0.46, blue: 0.5, alpha: traits.userInterfaceStyle == .dark ? 0.085 : 0.038)
    }
    /// The same rounding and spacing as photo tiles.
    private static let radius: CGFloat = 6, spacing: CGFloat = 8

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        // In from the sides as far as the grid's photos are.
        let insets = MasonryLayout.sideInsets(of: self)
        let width = bounds.width - insets.left - insets.right
        let columns = MasonryLayout.columns(for: width)
        // Enough tiles to fill the screen, whatever its height.
        let count = max(12, Int(bounds.height / (width / CGFloat(columns))) * columns + columns * 2)
        while tiles.count < count {
            let tile = UIView()
            tile.backgroundColor = Self.fill
            tile.layer.cornerRadius = Self.radius
            tile.layer.cornerCurve = .continuous
            addSubview(tile)
            tiles.append(tile)
        }
        let ratios = (0..<tiles.count).map { Self.ratios[$0 % Self.ratios.count] }
        let frames = MasonryLayout.frames(ratios: ratios, width: width, columns: columns, spacing: Self.spacing)
        // Starts where the grid's first photos do: below the bar.
        for (tile, frame) in zip(tiles, frames) { tile.frame = frame.offsetBy(dx: insets.left, dy: safeAreaInsets.top) }
    }
}

/// The overlay in front of the placeholders, which show through it: a stack of two photos, the reason for asking, and a button that
/// shows iOS's prompt. Nothing is asked until the button is tapped.
final class PhotoAccessOverlay: UIView {
    private let photos = PhotoStackView()
    private let stack = UIStackView()
    /// Holds the stack so it can scroll when it's taller than the screen, as with the largest text sizes on a
    /// small phone. It never scrolls when everything fits.
    private let scroll = UIScrollView()
    /// Keeps the stack centred on the whole screen, not just the space between the bars, where it fits.
    private var centring: NSLayoutConstraint!
    private var button: UIButton!
    private var title: UILabel!
    private var subtitle: UILabel!
    /// Access was declined: the overlay says so, and its button opens Settings instead of asking.
    var isDeclined = false {
        didSet { if isDeclined != oldValue { updateContent(animated: window != nil) } }
    }
    /// The photos, title, subtitle and button: hidden until `reveal(after:)`, as the welcome clears.
    private var parts: [UIView] { stack.arrangedSubviews }

    init(onContinue: @escaping () -> Void) {
        super.init(frame: .zero)
        // Capped, so at the largest text sizes the title doesn't take most of a small screen.
        title = label(PhotoAccessGate.title, font: Typeface.rounded(22, weight: .bold, scalingLike: .title2, maximum: 36), color: .label)
        title.textAlignment = .center
        title.accessibilityTraits = .header
        subtitle = label(PhotoAccessGate.subtitle, font: Typeface.rounded(.body), color: .secondaryLabel)
        subtitle.textAlignment = .center
        stack.axis = .vertical
        stack.alignment = .center
        // Apple asks that the button before a permission prompt doesn't pre-empt the answer, so it says
        // Continue rather than Allow.
        button = OnboardingPage.primaryButton("Continue") { [weak self] in
            guard let self else { return }
            if self.isDeclined {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                return
            }
            self.button.configuration?.showsActivityIndicator = true
            self.button.isEnabled = false
            onContinue()
        }
        button.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 16, leading: 32, bottom: 16, trailing: 32)
        // Space between the spinner and the title while iOS is asked.
        button.configuration?.imagePadding = 8
        button.accessibilityIdentifier = "requestPhotoAccess"
        stack.addArrangedSubview(photos)
        stack.addArrangedSubview(title)
        stack.setCustomSpacing(10, after: title)
        stack.addArrangedSubview(subtitle)
        stack.addArrangedSubview(button)
        scroll.alwaysBounceVertical = false
        // The scroll view sits between the bars already, so it needs no insets of its own.
        scroll.contentInsetAdjustmentBehavior = .never
        addSubview(scroll)
        scroll.addSubview(stack)
        for part in [scroll, stack] as [UIView] { part.translatesAutoresizingMaskIntoConstraints = false }
        let page = scroll.contentLayoutGuide, frame = scroll.frameLayoutGuide
        // The page is the scroll view's height when the stack fits, and grows to hold it when it doesn't.
        let fits = page.heightAnchor.constraint(equalTo: frame.heightAnchor)
        fits.priority = .defaultLow
        // Weaker than `fits`, so centring never makes the page taller than it needs to be.
        centring = stack.centerYAnchor.constraint(equalTo: page.centerYAnchor)
        centring.priority = .defaultLow - 1
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
            // The message is centred in the safe area, clear of a side status bar as on iPhone Duo, or the Dynamic
            // Island in landscape.
            scroll.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            page.widthAnchor.constraint(equalTo: frame.widthAnchor),
            page.heightAnchor.constraint(greaterThanOrEqualTo: frame.heightAnchor),
            fits,
            centring,
            stack.topAnchor.constraint(greaterThanOrEqualTo: page.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: page.bottomAnchor, constant: -16),
            stack.centerXAnchor.constraint(equalTo: page.centerXAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: page.leadingAnchor, constant: 40),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: page.trailingAnchor, constant: -40),
            title.widthAnchor.constraint(lessThanOrEqualToConstant: 260),
            // Narrow enough that longer subtitles break into two even lines.
            subtitle.widthAnchor.constraint(lessThanOrEqualToConstant: 270),
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
        ])
        for (part, step) in zip(parts, Self.entrance) {
            part.alpha = 0
            part.transform = CGAffineTransform(translationX: 0, y: step.rise)
        }
        updateSpacing()
        registerForTraitChanges([UITraitVerticalSizeClass.self]) { (self: Self, _) in self.updateSpacing() }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The scroll view stops at the bars, but the stack is meant to sit a little above the middle of the whole
    /// screen, as it always has. This moves it back there while it fits; past that it stays clear of the bars.
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        centring.constant = -(safeAreaInsets.top - safeAreaInsets.bottom) / 2 - 12
    }

    /// The space around the title and subtitle, closed up on a short screen, as with an iPhone in landscape, so
    /// the button stays in view without scrolling.
    private func updateSpacing() {
        let gap: CGFloat = traitCollection.verticalSizeClass == .compact ? 20 : 36
        stack.setCustomSpacing(gap, after: photos)
        stack.setCustomSpacing(gap, after: subtitle)
    }

    /// Swaps the words, the button and the photos' look between asking and access being off, cross-fading in place.
    private func updateContent(animated: Bool) {
        let change = {
            self.title.text = self.isDeclined ? PhotoAccessGate.declinedTitle : PhotoAccessGate.title
            self.subtitle.text = self.isDeclined ? PhotoAccessGate.declinedSubtitle : PhotoAccessGate.subtitle
            self.button.configuration?.title = self.isDeclined ? "Open Settings" : "Continue"
            self.button.configuration?.showsActivityIndicator = false
            self.button.isEnabled = true
            self.button.accessibilityIdentifier = self.isDeclined ? "openSettings" : "requestPhotoAccess"
            self.photos.isDeclined = self.isDeclined
        }
        guard animated else { return change() }
        UIView.transition(with: stack, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction], animations: change)
        // The new words can change the stack's height, and it's centred, so it would jump. It glides there instead,
        // in step with the cross-fade. With Reduce Motion it settles at once while the words still cross-fade.
        guard !UIAccessibility.isReduceMotionEnabled else { return layoutIfNeeded() }
        UIView.animate(springDuration: 0.3, bounce: 0, initialSpringVelocity: 0, delay: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.layoutIfNeeded()
        }
    }

    /// How each part rises in, in `parts` order (photos, title, subtitle, button): the photos lead and travel
    /// furthest, each part after them starts a little sooner after the last and moves less, and the button just fades.
    private static let entrance: [(delay: TimeInterval, rise: CGFloat, spring: TimeInterval)] = [
        (0, 14, 0.55),
        (0.06, 8, 0.5),
        (0.10, 4, 0.5),
        (0.13, 0, 0.5),
    ]

    /// The content rises in, top to bottom, then the back photo peeks out once the photos are showing.
    /// With Reduce Motion it's simply there, with the back photo already peeking.
    func reveal(after delay: TimeInterval) {
        guard !UIAccessibility.isReduceMotionEnabled else {
            for part in parts { part.alpha = 1; part.transform = .identity }
            photos.peek(after: 0)
            return
        }
        for (part, step) in zip(parts, Self.entrance) {
            let start = delay + step.delay
            if step.rise > 0 {
                UIView.animate(springDuration: step.spring, bounce: 0, initialSpringVelocity: 0, delay: start, options: [.allowUserInteraction]) {
                    part.transform = .identity
                }
            }
            UIView.animate(withDuration: 0.3, delay: start, options: [.curveEaseOut, .allowUserInteraction]) { part.alpha = 1 }
        }
        photos.peek(after: delay + 0.3)
    }
}

/// Two printed photos, one behind the other: a sunny day behind, an amber sunset in front. The back one starts
/// hidden behind the front and tips out to peek over its corner. Decorative, so VoiceOver skips it.
private final class PhotoStackView: UIView {
    private static let size: CGFloat = 84
    /// Where the back photo comes to rest: up and to the left, tipped anticlockwise.
    private static let peeked = CGAffineTransform(translationX: -15, y: -20).rotated(by: -12 * .pi / 180)
    private let back = PrintView(scene: PhotoStackView.day())
    private let front = PrintView(scene: PhotoStackView.sunset())
    /// Over the front photo when access is off: the photos are locked away.
    private let cross = UIImageView(image: UIImage(systemName: "lock.fill",
                                                  withConfiguration: UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold)))

    /// Access is off: the pictures turn grey and pale, with a lock over the front one.
    var isDeclined = false {
        didSet {
            back.isDeclined = isDeclined
            front.isDeclined = isDeclined
            cross.isHidden = !isDeclined
        }
    }

    init() {
        super.init(frame: .zero)
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        back.layer.shadowOpacity = 0.08
        for print in [back, front] {
            addSubview(print)
            print.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                print.widthAnchor.constraint(equalToConstant: Self.size),
                print.heightAnchor.constraint(equalToConstant: Self.size),
                print.centerXAnchor.constraint(equalTo: centerXAnchor, constant: 8),
                print.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 10),
            ])
        }
        // A fixed grey, as the prints stay white in dark mode too.
        cross.tintColor = UIColor(white: 0.68, alpha: 1)
        cross.isHidden = true
        front.addSubview(cross)
        cross.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            cross.centerXAnchor.constraint(equalTo: front.centerXAnchor),
            cross.centerYAnchor.constraint(equalTo: front.centerYAnchor),
        ])
        // Room for the back photo once it has peeked out, so the stack stays centred as a pair.
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.size + 16),
            heightAnchor.constraint(equalToConstant: Self.size + 20),
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func peek(after delay: TimeInterval) {
        guard delay > 0 else { back.transform = Self.peeked; return }
        // A small thing popping out from behind another: a little bounce reads as playful.
        UIView.animate(springDuration: 0.6, bounce: 0.3, initialSpringVelocity: 0, delay: delay, options: [.allowUserInteraction]) {
            self.back.transform = Self.peeked
        }
    }

    // MARK: Scenes

    private static let canvas = CGSize(width: 70, height: 70)

    /// An amber sunset over rolling hills, in the gem's own colours (the app icon): a sky from deep orange down to
    /// gold, a cream sun, and honey-yellow hills, lighter than the sky as the gem's are.
    private static func sunset() -> UIImage {
        UIGraphicsImageRenderer(size: canvas).image { context in
            let cg = context.cgContext
            let sky = CGGradient(colorsSpace: nil, colors: [UIColor(red: 0.96, green: 0.55, blue: 0.08, alpha: 1).cgColor,
                                                           UIColor(red: 1, green: 0.74, blue: 0.2, alpha: 1).cgColor] as CFArray,
                                 locations: [0, 1])!
            cg.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: canvas.height), options: [])
            // A soft halo around the sun, then the sun itself.
            let sun = CGPoint(x: 49, y: 23)
            let halo = CGGradient(colorsSpace: nil, colors: [UIColor(red: 1, green: 0.92, blue: 0.65, alpha: 0.7).cgColor,
                                                            UIColor(red: 1, green: 0.92, blue: 0.65, alpha: 0).cgColor] as CFArray,
                                  locations: [0, 1])!
            cg.drawRadialGradient(halo, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 20, options: [])
            UIColor(red: 1, green: 0.95, blue: 0.75, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: sun.x - 8, y: sun.y - 8, width: 16, height: 16)).fill()
            UIColor(red: 1, green: 0.8, blue: 0.17, alpha: 1).setFill()
            hill(from: 44, peak: CGPoint(x: 22, y: 38), to: 52).fill()
            UIColor(red: 1, green: 0.86, blue: 0.3, alpha: 1).setFill()
            hill(from: 62, peak: CGPoint(x: 54, y: 48), to: 52).fill()
        }
    }

    /// A clear blue morning over mountains: a slate-blue ridge whose highest peak sits in the corner that peeks out
    /// from behind the front photo, and a soft sage hill rising on the left, where it shows. The blues sit opposite
    /// the front photo's amber on the colour wheel, so the two set each other off; the green is just a hint.
    private static func day() -> UIImage {
        UIGraphicsImageRenderer(size: canvas).image { context in
            let cg = context.cgContext
            let sky = CGGradient(colorsSpace: nil, colors: [UIColor(red: 0.4, green: 0.65, blue: 0.95, alpha: 1).cgColor,
                                                           UIColor(red: 0.78, green: 0.89, blue: 1, alpha: 1).cgColor] as CFArray,
                                 locations: [0, 1])!
            cg.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: canvas.height), options: [])
            // The far ridge: a tall peak on the left, a lower one to the right.
            let ridge = UIBezierPath()
            ridge.move(to: CGPoint(x: 0, y: 26))
            ridge.addQuadCurve(to: CGPoint(x: 11, y: 11), controlPoint: CGPoint(x: 6, y: 15))
            ridge.addQuadCurve(to: CGPoint(x: 28, y: 28), controlPoint: CGPoint(x: 17, y: 16))
            ridge.addQuadCurve(to: CGPoint(x: 46, y: 22), controlPoint: CGPoint(x: 38, y: 22))
            ridge.addQuadCurve(to: CGPoint(x: canvas.width, y: 36), controlPoint: CGPoint(x: 58, y: 24))
            ridge.addLine(to: CGPoint(x: canvas.width, y: canvas.height))
            ridge.addLine(to: CGPoint(x: 0, y: canvas.height))
            ridge.close()
            UIColor(red: 0.37, green: 0.5, blue: 0.76, alpha: 1).setFill()
            ridge.fill()
            UIColor(red: 0.5, green: 0.72, blue: 0.62, alpha: 1).setFill()
            hill(from: 40, peak: CGPoint(x: 12, y: 38), to: 60).fill()
        }
    }

    /// A rounded hill across the whole canvas: from a height at the left edge, over a peak, to a height at the right.
    private static func hill(from left: CGFloat, peak: CGPoint, to right: CGFloat) -> UIBezierPath {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: left))
        path.addQuadCurve(to: peak, controlPoint: CGPoint(x: peak.x * 0.5, y: peak.y))
        path.addQuadCurve(to: CGPoint(x: canvas.width, y: right), controlPoint: CGPoint(x: peak.x + (canvas.width - peak.x) * 0.5, y: peak.y))
        path.addLine(to: CGPoint(x: canvas.width, y: canvas.height))
        path.addLine(to: CGPoint(x: 0, y: canvas.height))
        path.close()
        return path
    }
}

/// A photo print: a picture inside a white border, with a soft shadow.
private final class PrintView: UIView {
    /// The picture's corners round like a month card's photos, scaled to its size (22pt on about 161pt there,
    /// 9.5pt on 70pt here). The outer radius is the inner plus the border, so the two curves run parallel, as on
    /// the cards; with this thicker border that makes the outside a little rounder than a month card's.
    private static let border: CGFloat = 7, radius: CGFloat = 16.5
    private let picture: UIImageView
    private let scene: UIImage
    /// The same picture without colour, for when access is off.
    private lazy var grey: UIImage = Self.greyscale(scene) ?? scene

    /// Access is off: the picture shows in grey, faded towards the white of the print.
    var isDeclined = false {
        didSet {
            picture.image = isDeclined ? grey : scene
            picture.alpha = isDeclined ? 0.35 : 1
        }
    }

    init(scene: UIImage) {
        self.scene = scene
        picture = UIImageView(image: scene)
        super.init(frame: .zero)
        backgroundColor = .white
        layer.cornerRadius = Self.radius
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 6)
        picture.contentMode = .scaleAspectFill
        picture.layer.cornerRadius = Self.radius - Self.border
        picture.layer.cornerCurve = .continuous
        picture.clipsToBounds = true
        addSubview(picture)
        picture.pin(to: self, inset: Self.border)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
    }

    private static func greyscale(_ image: UIImage) -> UIImage? {
        guard let input = CIImage(image: image) else { return nil }
        let output = input.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        guard let cgImage = CIContext().createCGImage(output, from: input.extent) else { return nil }
        return UIImage(cgImage: cgImage, scale: image.scale, orientation: .up)
    }
}
