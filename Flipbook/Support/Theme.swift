import UIKit

/// Shared timing, so moving into and out of things feels the same everywhere: opening a photo and zooming
/// into a year or month use one spring, and closing a photo and zooming back out use a slightly quicker one.
enum Motion {
    /// Going in: a photo growing out of its tile, or a card opening into the next level. No overshoot.
    static let open: TimeInterval = 0.3
    /// Coming back out: a photo shrinking into its tile, or a level folding back into its card.
    static let close: TimeInterval = 0.25
    /// Plain fades used in place of movement, such as under Reduce Motion.
    static let fade: TimeInterval = 0.25
}

enum Palette {
    static let paper = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.10, green: 0.11, blue: 0.10, alpha: 1) : UIColor(red: 0.975, green: 0.965, blue: 0.94, alpha: 1) }
    static let ink = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.94, alpha: 1) : UIColor(red: 0.15, green: 0.22, blue: 0.19, alpha: 1) }
    static let secondary = UIColor.secondaryLabel
    /// Behind a photo still loading: a faint fill, so a tile arriving late fades in rather than flashing grey.
    static let placeholder = UIColor.tertiarySystemFill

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
