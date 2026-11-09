import UIKit

enum Palette {
    static let paper = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.10, green: 0.11, blue: 0.10, alpha: 1) : UIColor(red: 0.975, green: 0.965, blue: 0.94, alpha: 1) }
    static let ink = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.94, alpha: 1) : UIColor(red: 0.15, green: 0.22, blue: 0.19, alpha: 1) }
    static let secondary = UIColor.secondaryLabel
    static let placeholder = UIColor.secondarySystemFill
    static let bookColors: [UIColor] = [
        UIColor(red: 0.23, green: 0.36, blue: 0.30, alpha: 1),
        UIColor(red: 0.57, green: 0.30, blue: 0.22, alpha: 1),
        UIColor(red: 0.27, green: 0.37, blue: 0.47, alpha: 1),
        UIColor(red: 0.48, green: 0.37, blue: 0.24, alpha: 1)
    ]

    /// The weight for symbols on buttons and controls across the app, a step heavier than the system default.
    static let symbol = UIImage.SymbolConfiguration(weight: .semibold)

    static func serif(_ size: CGFloat) -> UIFont {
        let descriptor = UIFont.systemFont(ofSize: size, weight: .regular).fontDescriptor.withDesign(.serif)!
        return UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: UIFont(descriptor: descriptor, size: size), maximumPointSize: size * 1.45)
    }
}

extension UIView {
    func pin(to other: UIView, inset: CGFloat = 0) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: inset),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -inset),
            topAnchor.constraint(equalTo: other.topAnchor, constant: inset),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -inset)
        ])
    }
}

func label(_ text: String = "", font: UIFont, color: UIColor = Palette.ink) -> UILabel {
    let result = UILabel()
    result.text = text
    result.font = font
    result.textColor = color
    result.adjustsFontForContentSizeCategory = true
    result.numberOfLines = 0
    return result
}

func circleButton(symbol: String, title: String, action: @escaping () -> Void) -> UIButton {
    var configuration = UIButton.Configuration.gray()
    configuration.image = UIImage(systemName: symbol)
    configuration.preferredSymbolConfigurationForImage = Palette.symbol
    configuration.baseForegroundColor = Palette.ink
    configuration.background.backgroundColor = Palette.paper
    configuration.cornerStyle = .capsule
    let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
    button.accessibilityLabel = title
    button.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 48), button.heightAnchor.constraint(equalToConstant: 48)])
    return button
}
