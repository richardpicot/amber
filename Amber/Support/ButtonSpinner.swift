import UIKit

extension UIButton {
    /// Swaps the button's title for a spinner while something it started is in progress, or back. The button keeps
    /// its size while it spins, so nothing around it moves, and VoiceOver still reads the title. Safe to call again
    /// with the same state, as when the screen refreshes mid-wait.
    func setSpinning(_ spinning: Bool, title: String?) {
        let held = constraints.filter { $0.identifier == Self.spinnerHold }
        if spinning, held.isEmpty {
            // Just under required: a stack that stretches the button across its width still wins, as when the
            // screen turns mid-wait, while a button sized to its title keeps that width.
            let size = bounds.size
            let hold = [widthAnchor.constraint(equalToConstant: size.width), heightAnchor.constraint(equalToConstant: size.height)]
            for constraint in hold {
                constraint.identifier = Self.spinnerHold
                constraint.priority = .required - 1
            }
            NSLayoutConstraint.activate(hold)
        } else if !spinning {
            NSLayoutConstraint.deactivate(held)
        }
        configuration?.title = spinning ? nil : title
        configuration?.showsActivityIndicator = spinning
        accessibilityLabel = spinning ? title : nil
    }

    private static let spinnerHold = "spinnerHold"
}
