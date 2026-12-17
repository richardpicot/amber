#if DEBUG
import UIKit

/// A debug-only panel for dialling in the grid's shadows: a slider for every value in `ShadowValues`, applied
/// live to what's on screen. It opens as a half-height sheet, so the grid stays visible and scrollable above.
final class ShadowTuningViewController: UIViewController {
    private struct Control {
        let title: String
        let value: WritableKeyPath<ShadowValues, Double>
        let range: ClosedRange<Double>
        /// Decimal places shown.
        let places: Int
    }

    private static let sections: [(title: String, controls: [Control])] = [
        ("Coloured glow", [
            Control(title: "Opacity, light", value: \.glowOpacity, range: 0...1, places: 2),
            Control(title: "Opacity, dark", value: \.glowOpacityDark, range: 0...1, places: 2),
            Control(title: "Blur (pt)", value: \.glowBlur, range: 0...40, places: 1),
            Control(title: "Inset (pt)", value: \.glowInset, range: -20...40, places: 0),
            Control(title: "Drop (pt)", value: \.glowDrop, range: -20...40, places: 0),
            Control(title: "Saturation", value: \.glowSaturation, range: 0...3, places: 2),
            Control(title: "Resolution (pt per px)", value: \.glowResolution, range: 1...20, places: 1),
        ]),
        ("Soft shadow", [
            Control(title: "Opacity", value: \.softOpacity, range: 0...0.5, places: 3),
            Control(title: "Blur radius (pt)", value: \.softRadius, range: 0...40, places: 1),
            Control(title: "Offset (pt)", value: \.softOffset, range: -10...30, places: 1),
        ]),
        ("Edge shadows (light mode)", [
            Control(title: "Ring opacity", value: \.ringOpacity, range: 0...0.5, places: 3),
            Control(title: "Near opacity", value: \.nearOpacity, range: 0...0.5, places: 3),
            Control(title: "Near blur radius (pt)", value: \.nearRadius, range: 0...30, places: 1),
            Control(title: "Near offset (pt)", value: \.nearOffset, range: -10...30, places: 1),
            Control(title: "Far opacity", value: \.farOpacity, range: 0...0.5, places: 3),
            Control(title: "Far blur radius (pt)", value: \.farRadius, range: 0...40, places: 1),
            Control(title: "Far offset (pt)", value: \.farOffset, range: -10...40, places: 1),
            Control(title: "Pressed strength", value: \.pressedFactor, range: 1...3, places: 2),
        ]),
    ]

    /// Each slider and its value label, to refresh them after a reset.
    private var rows: [(control: Control, slider: UISlider, label: UILabel)] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "Shadows"
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Reset", primaryAction: UIAction { [weak self] _ in
            ShadowStyle.values = ShadowValues()
            self?.refresh()
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Copy values", primaryAction: UIAction { _ in
            UIPasteboard.general.string = Self.summary(ShadowStyle.values)
        })

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        for section in Self.sections {
            let header = label(section.title, font: Typeface.rounded(.headline, weight: .semibold), color: .label)
            stack.addArrangedSubview(header)
            stack.setCustomSpacing(8, after: header)
            for control in section.controls { stack.addArrangedSubview(row(for: control)) }
            if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(28, after: last) }
        }
        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -20),
        ])
        refresh()
    }

    private func row(for control: Control) -> UIView {
        let name = label(control.title, font: Typeface.rounded(.subheadline), color: .secondaryLabel)
        let value = label(font: UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium), color: .label)
        value.textAlignment = .right
        value.setContentHuggingPriority(.required, for: .horizontal)
        let top = UIStackView(arrangedSubviews: [name, value])
        let slider = UISlider()
        slider.minimumValue = Float(control.range.lowerBound)
        slider.maximumValue = Float(control.range.upperBound)
        slider.addAction(UIAction { [weak slider, weak value] _ in
            guard let slider else { return }
            ShadowStyle.values[keyPath: control.value] = Double(slider.value)
            value?.text = Self.format(Double(slider.value), places: control.places)
        }, for: .valueChanged)
        rows.append((control, slider, value))
        let row = UIStackView(arrangedSubviews: [top, slider])
        row.axis = .vertical
        row.spacing = 2
        return row
    }

    private func refresh() {
        for row in rows {
            let current = ShadowStyle.values[keyPath: row.control.value]
            row.slider.value = Float(current)
            row.label.text = Self.format(current, places: row.control.places)
        }
    }

    private static func format(_ value: Double, places: Int) -> String {
        // A full stop whatever the region, so copied values paste straight into Swift.
        String(format: "%.\(places)f", value)
    }

    /// The values as Swift, ready to paste over the defaults in `ShadowValues`.
    private static func summary(_ values: ShadowValues) -> String {
        sections.flatMap(\.controls).map { control in
            let name = String(describing: control.value).split(separator: ".").last.map(String.init) ?? control.title
            return "var \(name) = \(format(values[keyPath: control.value], places: control.places + 1))"
        }.joined(separator: "\n")
    }
}
#endif
