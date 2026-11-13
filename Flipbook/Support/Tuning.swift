import UIKit

/// Design values that can be fine-tuned live on device. Release builds always use the defaults; debug builds
/// can change them from the tuning panel (shake the phone to show or hide it). Changes last until the app quits.
enum Tune: String, CaseIterable {
    // Card: the year and month cards.
    case cardCorner, monthBorder, yearBorder, bentoGap, yearGap, textNudge, tilt, margin, columnSpacing, monthRowSpacing, yearRowSpacing, tileCorner
    // Colour cards only: shown in the Card tab when the Colour style is on.
    case photoInset, photoArea, textInset, photoShadowOpacity, photoShadowBlur, photoShadowOffset
    // Shadow: under the cards and the photo tiles, plus the fine lines that define their edges.
    case shadowOpacity, shadowBlur, shadowOffset, edgeShadow, outlineOpacity
    // Motion: opening and closing photos and levels, and pressing.
    case openDuration, closeDuration, pressScale

    enum Group: String, CaseIterable { case card = "Card", shadow = "Shadow", motion = "Motion" }

    var group: Group {
        switch self {
        case .cardCorner, .monthBorder, .yearBorder, .bentoGap, .yearGap, .textNudge, .tilt, .margin, .columnSpacing, .monthRowSpacing, .yearRowSpacing, .tileCorner,
             .photoInset, .photoArea, .textInset, .photoShadowOpacity, .photoShadowBlur, .photoShadowOffset: .card
        case .shadowOpacity, .shadowBlur, .shadowOffset, .edgeShadow, .outlineOpacity: .shadow
        case .openDuration, .closeDuration, .pressScale: .motion
        }
    }

    /// Values that only affect the experimental colour cards.
    var colourOnly: Bool {
        switch self {
        case .photoInset, .photoArea, .textInset, .photoShadowOpacity, .photoShadowBlur, .photoShadowOffset: true
        default: false
        }
    }

    var title: String {
        switch self {
        case .cardCorner: "Corner"
        case .monthBorder: "Month border"
        case .yearBorder: "Year border"
        case .bentoGap: "Month gap"
        case .yearGap: "Year gap"
        case .textNudge: "Text nudge"
        case .tilt: "Tilt"
        case .margin: "Margin"
        case .columnSpacing: "Column gap"
        case .monthRowSpacing: "Month rows"
        case .yearRowSpacing: "Year rows"
        case .tileCorner: "Grid corner"
        case .photoInset: "Colour rim"
        case .photoArea: "Photo height"
        case .textInset: "Text inset"
        case .photoShadowOpacity: "Inner shadow"
        case .photoShadowBlur: "Inner blur"
        case .photoShadowOffset: "Inner offset"
        case .shadowOpacity: "Opacity"
        case .shadowBlur: "Blur"
        case .shadowOffset: "Offset"
        case .edgeShadow: "Edge"
        case .outlineOpacity: "Outline"
        case .openDuration: "Open"
        case .closeDuration: "Close"
        case .pressScale: "Press"
        }
    }

    /// The shipping value.
    var defaultValue: CGFloat {
        switch self {
        case .cardCorner: 28
        case .monthBorder: 6
        case .yearBorder: 8
        case .bentoGap: 2
        case .yearGap: 3
        case .textNudge: 2
        case .tilt: 0
        case .margin: 20
        case .columnSpacing: 16
        case .monthRowSpacing: 20
        case .yearRowSpacing: 32
        case .tileCorner: 6
        case .photoInset: 2
        case .photoArea: 0.6
        case .textInset: 14
        case .photoShadowOpacity: 0.22
        case .photoShadowBlur: 6
        case .photoShadowOffset: 2
        case .shadowOpacity: 0.12
        case .shadowBlur: 18
        case .shadowOffset: 8
        case .edgeShadow: 1
        case .outlineOpacity: 0.1
        case .openDuration: 0.3
        case .closeDuration: 0.25
        case .pressScale: 0.97
        }
    }

    var range: ClosedRange<CGFloat> {
        switch self {
        case .cardCorner: 0...48
        case .monthBorder: 0...20
        case .yearBorder: 0...20
        case .bentoGap: 0...10
        case .yearGap: 0...10
        case .textNudge: 0...8
        case .tilt: 0...6
        case .margin: 8...48
        case .columnSpacing: 0...48
        case .monthRowSpacing: 8...64
        case .yearRowSpacing: 8...64
        case .tileCorner: 0...24
        case .photoInset: 0...20
        case .photoArea: 0.35...0.85
        case .textInset: 4...28
        case .photoShadowOpacity: 0...0.6
        case .photoShadowBlur: 0...24
        case .photoShadowOffset: 0...12
        case .shadowOpacity: 0...0.5
        case .shadowBlur: 0...48
        case .shadowOffset: 0...32
        case .edgeShadow: 0...2
        case .outlineOpacity: 0...0.3
        case .openDuration: 0.1...1
        case .closeDuration: 0.1...1
        case .pressScale: 0.85...1
        }
    }

    /// The current value: the default, unless changed in the tuning panel during this run.
    var value: CGFloat { Tuning.values[self] ?? defaultValue }
}

enum Tuning {
    /// Posted on the main queue whenever a value changes, so screens can restyle themselves.
    static let didChange = Notification.Name("FlipbookTuningChanged")
    fileprivate static var values: [Tune: CGFloat] = [:]
    /// An experimental card style for years and months: the photos sit on a surface in a key colour taken from
    /// them, with the name inside the card. Off by default; switched in the tuning panel's Card tab.
    private(set) static var colourCards = false

    static func setColourCards(_ on: Bool) {
        colourCards = on
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func set(_ tune: Tune, _ value: CGFloat) {
        values[tune] = value
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func reset(_ group: Tune.Group) {
        Tune.allCases.filter { $0.group == group }.forEach { values[$0] = nil }
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// The current values as text, ready to paste into a message or the code.
    static var summary: String {
        "Card style: \(colourCards ? "Colour" : "Bento")\n" + Tune.Group.allCases.map { group in
            "\(group.rawValue): " + Tune.allCases.filter { $0.group == group }
                .map { "\($0.title) \(format($0.value, for: $0))" }.joined(separator: ", ")
        }.joined(separator: "\n")
    }

    static func format(_ value: CGFloat, for tune: Tune) -> String {
        Double(value).formatted(.number.precision(.fractionLength(tune.range.upperBound <= 1 ? 2 : 1)))
    }
}

#if DEBUG
/// The tuning panel: a sheet of sliders for the values in `Tune`, grouped as Card, Shadow and Motion, with Reset
/// for the shown group and Copy for every value. The grid stays visible and usable above it.
final class TuningPanelController: UIViewController {
    private let groups = UISegmentedControl(items: Tune.Group.allCases.map(\.rawValue))
    private let rows = UIStackView()
    private var group = Tune.Group.card

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        groups.selectedSegmentIndex = 0
        groups.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.group = Tune.Group.allCases[self.groups.selectedSegmentIndex]
            self.buildRows()
        }, for: .valueChanged)
        let reset = UIButton(configuration: .gray(), primaryAction: UIAction(title: "Reset") { [weak self] _ in
            guard let self else { return }
            Tuning.reset(self.group)
            self.buildRows()
        })
        let copy = UIButton(configuration: .gray(), primaryAction: UIAction(title: "Copy") { _ in
            UIPasteboard.general.string = Tuning.summary
        })
        copy.accessibilityHint = "Copies every value as text"
        let top = UIStackView(arrangedSubviews: [groups, reset, copy])
        top.spacing = 8
        rows.axis = .vertical
        rows.spacing = 14
        let stack = UIStackView(arrangedSubviews: [top, rows])
        stack.axis = .vertical
        stack.spacing = 20
        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -20)
        ])
        buildRows()
    }

    private func buildRows() {
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if group == .card {
            let name = UILabel()
            name.text = "STYLE"
            name.font = .preferredFont(forTextStyle: .caption1)
            name.textColor = .secondaryLabel
            name.widthAnchor.constraint(equalToConstant: 92).isActive = true
            let style = UISegmentedControl(items: ["Bento", "Colour"])
            style.selectedSegmentIndex = Tuning.colourCards ? 1 : 0
            style.addAction(UIAction { [weak self] _ in
                Tuning.setColourCards(style.selectedSegmentIndex == 1)
                // Shows or hides the colour card values below.
                self?.buildRows()
            }, for: .valueChanged)
            let row = UIStackView(arrangedSubviews: [name, style])
            row.spacing = 12
            row.alignment = .center
            rows.addArrangedSubview(row)
        }
        for tune in Tune.allCases where tune.group == group && (!tune.colourOnly || Tuning.colourCards) {
            let name = UILabel()
            name.text = tune.title.uppercased()
            name.font = .preferredFont(forTextStyle: .caption1)
            name.textColor = .secondaryLabel
            name.widthAnchor.constraint(equalToConstant: 92).isActive = true
            let value = UILabel()
            value.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
            value.textAlignment = .right
            value.text = Tuning.format(tune.value, for: tune)
            value.widthAnchor.constraint(equalToConstant: 52).isActive = true
            let slider = UISlider()
            slider.minimumValue = Float(tune.range.lowerBound)
            slider.maximumValue = Float(tune.range.upperBound)
            slider.value = Float(tune.value)
            slider.accessibilityLabel = tune.title
            slider.addAction(UIAction { _ in
                Tuning.set(tune, CGFloat(slider.value))
                value.text = Tuning.format(tune.value, for: tune)
            }, for: .valueChanged)
            let row = UIStackView(arrangedSubviews: [name, slider, value])
            row.spacing = 12
            row.alignment = .center
            rows.addArrangedSubview(row)
        }
    }

    /// Shows the panel over whatever is on screen, or hides it if it's already showing.
    static func toggle(in window: UIWindow?) {
        guard var top = window?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        if top is TuningPanelController { top.dismiss(animated: true); return }
        let panel = TuningPanelController()
        if let sheet = panel.sheetPresentationController {
            let compact = UISheetPresentationController.Detent.custom(identifier: .init("compact")) { _ in 300 }
            sheet.detents = [compact, .medium()]
            sheet.prefersGrabberVisible = true
            // Keeps the screen behind bright and usable, so changes can be seen and tried as they're made.
            sheet.largestUndimmedDetentIdentifier = .medium
        }
        top.present(panel, animated: true)
    }
}

/// The app's window. In debug builds, shaking the phone shows or hides the tuning panel.
final class FlipbookWindow: UIWindow {
    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { TuningPanelController.toggle(in: self) }
        super.motionEnded(motion, with: event)
    }
}
#else
typealias FlipbookWindow = UIWindow
#endif
