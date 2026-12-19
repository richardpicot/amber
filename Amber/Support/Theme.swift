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
    /// How long a new size must hold before images are asked for at it. Dragging an iPad window's edge passes
    /// through a new size on every frame; only the one it settles on needs images.
    static let resizeSettle: TimeInterval = 0.2
}

enum Palette {
    static let ink = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.94, alpha: 1) : UIColor(red: 0.15, green: 0.22, blue: 0.19, alpha: 1) }
    static let secondary = UIColor.secondaryLabel
    /// Behind a photo still loading: a faint fill, so a tile arriving late fades in rather than flashing grey.
    static let placeholder = UIColor.tertiarySystemFill
    /// A deep amber for when the reader has turned on Increase Contrast: dark enough for white text on it to pass
    /// WCAG AA (about 5.3:1), and for it to stand out against white.
    private static let deepAmber = UIColor(red: 0.71, green: 0.29, blue: 0, alpha: 1)
    /// The fill of the main buttons. With Increase Contrast on, it deepens to `deepAmber` in light and dark mode
    /// alike; `systemOrange` alone would get lighter in dark mode, and harder to read white text on.
    static let accent = UIColor { traits in
        traits.accessibilityContrast == .high ? deepAmber : UIColor.systemOrange.resolvedColor(with: traits)
    }
    /// Text and symbols on `accent`.
    static let onAccent = UIColor.white
    /// A deeper orange keeps the welcome title and symbols legible on white.
    static let accentForeground = UIColor { traits in
        if traits.userInterfaceStyle == .dark { return UIColor.systemOrange.resolvedColor(with: traits) }
        return traits.accessibilityContrast == .high ? deepAmber : UIColor(red: 0.89, green: 0.41, blue: 0, alpha: 1)
    }
}

/// The app's typeface: SF Rounded, the rounded design of the system font. Every font comes from here.
enum Typeface {
    /// SF Rounded at a fixed size, for places that don't follow Dynamic Type, such as the navigation bar title,
    /// which the system already keeps a fixed size.
    static func rounded(_ size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let system = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = system.fontDescriptor.withDesign(.rounded) else { return system }
        // A size of 0 keeps the size already in the descriptor.
        return UIFont(descriptor: descriptor, size: 0)
    }

    /// SF Rounded that grows and shrinks with the reader's text size. `size` is the size at the default text
    /// size; `style` sets how it scales, and `maximum` caps it so large titles don't swamp the layout.
    static func rounded(_ size: CGFloat, weight: UIFont.Weight, scalingLike style: UIFont.TextStyle, maximum: CGFloat? = nil) -> UIFont {
        let metrics = UIFontMetrics(forTextStyle: style)
        let font = rounded(size, weight: weight)
        if let maximum { return metrics.scaledFont(for: font, maximumPointSize: maximum) }
        return metrics.scaledFont(for: font)
    }

    /// SF Rounded at a text style's default size and weight, scaling as that style does.
    static func rounded(_ style: UIFont.TextStyle, weight: UIFont.Weight = .regular) -> UIFont {
        let size = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style,
                                                            compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)).pointSize
        return rounded(size, weight: weight, scalingLike: style)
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
