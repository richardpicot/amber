import UIKit

/// Past the last free photo, a quiet line offers more: pulling on past the end of the grid fades in "Upgrade for
/// older photos", and once it's in full view an emoji pops in beside it, as Slack does at the end of a chat. It sits
/// in the overscroll, just past the photos, and at rest it's clear. Oldest on top, the free photos end at the top
/// of the grid, so it sits above them.
final class MorePhotosHint: UIView {
    private let label = UILabel()
    private let emoji = UILabel()
    private let stack = UIStackView()
    private var popped = false

    /// How far past the end the text starts to show, and is fully in view.
    private static let textFrom: CGFloat = 8, textBy: CGFloat = 40
    /// How far past the end the emoji pops in, and how far back the grid must go before it can pop again: where
    /// the line has faded out.
    private static let popAt: CGFloat = 48, resetBelow: CGFloat = textFrom

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        label.text = FreeTier.Copy.morePhotos
        label.font = Typeface.rounded(.subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.numberOfLines = 0
        emoji.text = FreeTier.Copy.morePhotosEmoji
        emoji.font = .systemFont(ofSize: 20)
        emoji.setContentHuggingPriority(.required, for: .horizontal)
        emoji.setContentCompressionResistancePriority(.required, for: .horizontal)
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 6
        stack.addArrangedSubview(label)
        stack.addArrangedSubview(emoji)
        addSubview(stack)
        // VoiceOver can't pull past the end; Unlock your library in the menu offers the same.
        accessibilityElementsHidden = true
        registerForTraitChanges([UITraitAccessibilityContrast.self]) { (hint: MorePhotosHint, _) in hint.style() }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self]) { (hint: MorePhotosHint, _) in
            hint.fitted = nil
        }
        style()
        reset()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The hint's size at `width`, which it may wrap to at large text sizes.
    /// Asked for on every scroll, so the answer is kept until the width or the text size changes.
    func fittingSize(width: CGFloat) -> CGSize {
        if let fitted, fitted.width == width { return fitted.size }
        let size = stack.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                 withHorizontalFittingPriority: .fittingSizeLevel, verticalFittingPriority: .fittingSizeLevel)
        fitted = (width, size)
        return size
    }
    private var fitted: (width: CGFloat, size: CGSize)?

    override func layoutSubviews() {
        super.layoutSubviews()
        stack.frame = bounds
    }

    /// Follows the grid being pulled `distance` past its end: the text fades in as it comes into view, and the emoji
    /// pops once it's all there. Going back, they fade out together. Once out of sight it resets, so the next pull
    /// pops it again.
    func update(overscroll distance: CGFloat) {
        // The fade is the whole line's, so the emoji fades out with the text; its own alpha is only for the pop.
        stack.alpha = min(1, max(0, (distance - Self.textFrom) / (Self.textBy - Self.textFrom)))
        if distance >= Self.popAt, !popped { pop() }
        else if distance < Self.resetBelow, popped { reset() }
    }

    private func pop() {
        popped = true
        emoji.layer.removeAllAnimations()
        if UIAccessibility.isReduceMotionEnabled {
            emoji.transform = .identity
            UIView.animate(withDuration: Motion.fade) { self.emoji.alpha = 1 }
            return
        }
        // Small and slightly turned, then a springy bounce up to size, as if dropped in.
        emoji.transform = CGAffineTransform(scaleX: 0.3, y: 0.3).rotated(by: -0.35)
        UIView.animate(withDuration: 0.12) { self.emoji.alpha = 1 }
        UIView.animate(withDuration: 0.55, delay: 0, usingSpringWithDamping: 0.45, initialSpringVelocity: 0.8,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.emoji.transform = .identity
        }
    }

    private func reset() {
        popped = false
        emoji.layer.removeAllAnimations()
        emoji.alpha = 0
        emoji.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
    }

    private func style() {
        label.textColor = traitCollection.accessibilityContrast == .high ? .label : .secondaryLabel
    }
}
