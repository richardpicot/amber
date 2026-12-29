import UIKit

/// A round Liquid Glass button with a down arrow, like the one ChatGPT shows. With oldest on top, it appears at the
/// bottom of the screen once the grid has been scrolled away from its end, and goes back there, to the latest photos.
final class ScrollToBottomButton: UIVisualEffectView {
    private let button = UIButton(type: .custom)
    private(set) var isShowing = false
    // Matched to ChatGPT's button: its size, and how it comes and goes.
    private static let size: CGFloat = 36
    /// How small the button is, and how far down, before it comes in and after it's gone.
    private static let awayScale: CGFloat = 0.6, awayDrop: CGFloat = 10
    private static let duration: TimeInterval = 0.2
    /// The smallest comfortable size for a touch. The button takes touches this far across, though it's drawn smaller.
    private static let touchSize: CGFloat = 44

    init(action: @escaping () -> Void) {
        super.init(effect: nil)
        cornerConfiguration = .capsule()
        let symbol = UIImage.SymbolConfiguration(pointSize: 16, weight: .bold)
        let arrow = UIImage(systemName: "arrow.down", withConfiguration: symbol)
        button.setImage(arrow, for: .normal)
        // Without this the arrow dims as it's pressed, and looks gone before the button has faded out.
        button.setImage(arrow, for: .highlighted)
        button.tintColor = .label
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        button.accessibilityLabel = "Scroll to latest photos"
        button.accessibilityIdentifier = "scrollToBottom"
        contentView.addSubview(button)
        button.pin(to: contentView)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.size),
            heightAnchor.constraint(equalToConstant: Self.size)
        ])
        button.alpha = 0
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden else { return nil }
        let margin = (Self.touchSize - Self.size) / 2
        return bounds.insetBy(dx: -margin, dy: -margin).contains(point) ? button : nil
    }

    /// Coming in, the button grows and rises into place as it fades in; going, it shrinks and drops back as it
    /// fades out. Under Reduce Motion it only fades.
    ///
    /// Glass is faded by setting or clearing its effect, which the system draws as the glass forming or
    /// dissolving; fading the view's own `alpha` would stop it rendering as glass. The arrow fades with it.
    func setShowing(_ showing: Bool) {
        guard showing != isShowing else { return }
        isShowing = showing
        // Not tappable while it's on its way out.
        isUserInteractionEnabled = showing
        let away = UIAccessibility.isReduceMotionEnabled ? CGAffineTransform.identity
            : CGAffineTransform(translationX: 0, y: Self.awayDrop).scaledBy(x: Self.awayScale, y: Self.awayScale)
        if showing, isHidden {
            isHidden = false
            transform = away
        }
        UIView.animate(springDuration: Self.duration, bounce: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            if showing {
                // Not interactive: that swells the glass under a finger, and it would snap back before leaving.
                self.effect = UIGlassEffect(style: .regular)
            } else {
                self.effect = nil
            }
            self.button.alpha = showing ? 1 : 0
            self.transform = showing ? .identity : away
        } completion: { _ in
            if !self.isShowing { self.isHidden = true }
        }
    }
}
