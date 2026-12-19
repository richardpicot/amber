import UIKit

/// Full Library: what it opens, its price, and Restore Purchase. Shown when an album is chosen or a Years or
/// Months card is tapped without it, and from Unlock your library in the menu. A sheet sized to its content on iPhone, and a
/// centred form sheet on iPad.
final class UnlockSheetController: UIViewController {
    private let scroll = UIScrollView()
    private let content = UIStackView()
    private let controls: UnlockControls
    /// Called once Amber is unlocked here, as the sheet closes.
    private let onUnlocked: (() -> Void)?

    init(controls: UnlockControls = UnlockControls(), onUnlocked: (() -> Void)? = nil) {
        self.controls = controls
        self.onUnlocked = onUnlocked
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .formSheet
        if let sheet = sheetPresentationController {
            // One height, just tall enough for the content, so the sheet doesn't drag up any taller. With large text
            // it stops at full height and the content scrolls.
            sheet.detents = [.custom(identifier: .init("fits")) { [weak self] context in
                min(self?.fittingHeight() ?? context.maximumDetentValue, context.maximumDetentValue)
            }]
            sheet.prefersGrabberVisible = false
            sheet.preferredCornerRadius = nil
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Partial-height sheets are Liquid Glass, and inside one the system background colours turn see-through, so
        // the photos behind would show under the text. Fixed colours keep it solid: white, or in dark mode the grey
        // of a raised surface (the elevated system background).
        view.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(red: 0.11, green: 0.11, blue: 0.118, alpha: 1) : .white
        }
        view.accessibilityIdentifier = "unlockSheet"
        // The soft scroll edge under the Close button fades the words into the scroll view's own background.
        scroll.backgroundColor = view.backgroundColor
        scroll.topEdgeEffect.style = .soft
        content.axis = .vertical
        content.alignment = .center
        content.spacing = 10

        let gem = GemView(width: 72)
        content.addArrangedSubview(gem)
        content.setCustomSpacing(24, after: gem)
        let title = label(FreeTier.Copy.name, font: Typeface.rounded(26, weight: .bold, scalingLike: .title1), color: .label)
        title.textAlignment = .center
        title.accessibilityTraits = .header
        content.addArrangedSubview(title)
        let body = label(FreeTier.Copy.sheetBody, font: Typeface.rounded(.body), color: .secondaryLabel)
        body.textAlignment = .center
        content.addArrangedSubview(body)
        content.setCustomSpacing(24, after: body)

        let benefits = UIStackView(arrangedSubviews: FreeTier.Copy.benefits.map(Self.benefit))
        benefits.axis = .vertical
        benefits.alignment = .leading
        benefits.spacing = 14
        content.addArrangedSubview(benefits)
        content.setCustomSpacing(32, after: benefits)
        // Takes any spare height, so the buttons and the line under them always sit at the bottom of the sheet.
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow - 1, for: .vertical)
        content.addArrangedSubview(spacer)
        content.setCustomSpacing(0, after: spacer)

        content.addArrangedSubview(controls)
        content.setCustomSpacing(8, after: controls)
        let terms = OnboardingPage.note(FreeTier.Copy.terms)
        content.addArrangedSubview(terms)
        controls.onUnlocked = { [weak self] in
            self?.dismiss(animated: true) { self?.onUnlocked?() }
        }
        controls.onResize = { [weak self] in self?.sheetPresentationController?.invalidateDetents() }

        let close = UIButton(configuration: .glass(), primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        close.configuration?.image = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        close.tintColor = .label
        close.accessibilityLabel = "Close"
        close.accessibilityIdentifier = "closeUnlockSheet"
        // When large text makes the sheet scroll, the words pass under the button. A strip across the top holds it,
        // and the system's soft scroll edge goes behind the strip, as under a navigation bar, so the words fade out
        // rather than run into the button.
        let topBar = PassThroughView()
        let edge = UIScrollEdgeElementContainerInteraction()
        edge.scrollView = scroll
        edge.edge = .top
        topBar.addInteraction(edge)
        topBar.addSubview(close)

        bottom = content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -bottomMargin)
        minimumHeight = content.heightAnchor.constraint(greaterThanOrEqualTo: scroll.safeAreaLayoutGuide.heightAnchor,
                                                        constant: -Self.topMargin - bottomMargin)
        view.addSubview(scroll)
        scroll.addSubview(content)
        view.addSubview(topBar)
        for part in [scroll, content, topBar, close] as [UIView] { part.translatesAutoresizingMaskIntoConstraints = false }
        let margin: CGFloat = 28
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Self.topMargin),
            bottom,
            content.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            content.widthAnchor.constraint(lessThanOrEqualToConstant: 380),
            content.widthAnchor.constraint(lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * margin),
            {
                let fill = content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * margin)
                fill.priority = .defaultHigh
                return fill
            }(),
            // At least as tall as the sheet, less its margins, so the spacer can push the buttons down.
            minimumHeight,
            controls.widthAnchor.constraint(equalTo: content.widthAnchor),
            body.widthAnchor.constraint(lessThanOrEqualToConstant: 300),
            topBar.topAnchor.constraint(equalTo: view.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            close.topAnchor.constraint(equalTo: topBar.topAnchor, constant: 16),
            close.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -8),
            close.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -16),
            close.widthAnchor.constraint(equalToConstant: 44),
            close.heightAnchor.constraint(equalToConstant: 44),
        ])
        // iPad's form sheet takes its size from here.
        preferredContentSize = CGSize(width: 480, height: fittingHeight() + 20)
    }

    /// Space above the gem.
    private static let topMargin: CGFloat = 40
    private var bottom: NSLayoutConstraint!
    private var minimumHeight: NSLayoutConstraint!

    /// Space below the line under the buttons. On phones with a home indicator the system adds its area below
    /// the content, so a little is enough. Phones with a Home button have none, so the line needs more room
    /// from the bottom edge. Read from the window, as the detent asks before the sheet is on screen.
    private var bottomMargin: CGFloat {
        let window = view.window ?? presentingViewController?.view.window
        return (window?.safeAreaInsets.bottom ?? 0) > 0 ? 8 : 24
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        bottom.constant = -bottomMargin
        minimumHeight.constant = -Self.topMargin - bottomMargin
    }

    /// The sheet's height to fit its content.
    private func fittingHeight() -> CGFloat {
        let width = view.bounds.width > 0 ? view.bounds.width : 390
        let height = content.systemLayoutSizeFitting(CGSize(width: min(380, width - 56), height: 0),
                                                     withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        // A custom detent's height leaves out the home indicator's area below it, which the system adds.
        return height + Self.topMargin + bottomMargin
    }

    /// One line of what the full version opens: an amber symbol and a few words.
    private static func benefit(_ item: (symbol: String, text: String)) -> UIView {
        let symbol = UIImageView(image: UIImage(systemName: item.symbol))
        symbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: Typeface.rounded(.body, weight: .semibold))
        symbol.tintColor = Palette.accentForeground
        symbol.contentMode = .center
        // Grows with the text, so large symbols keep clear of their words.
        symbol.widthAnchor.constraint(equalToConstant: UIFontMetrics(forTextStyle: .body).scaledValue(for: 30)).isActive = true
        let text = label(item.text, font: Typeface.rounded(.body, weight: .medium))
        let row = UIStackView(arrangedSubviews: [symbol, text])
        row.spacing = 12
        row.alignment = .center
        row.isAccessibilityElement = true
        row.accessibilityLabel = item.text
        return row
    }
}

/// A view that only takes touches on its subviews, so the strip behind the Close button doesn't stop the sheet
/// from scrolling when a drag starts beside the button.
private final class PassThroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
