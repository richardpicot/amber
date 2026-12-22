import StoreKit
import UIKit

/// The buy button, a line of status under it, and Restore Purchase. Shared by the note under the free photos and
/// the unlock sheet, so buying behaves the same from both: one tap shows Apple's own confirmation sheet, and
/// the controls say what happened. They follow `Store`, so a purchase finishing elsewhere, such as an Ask to Buy
/// approval, shows here too.
final class UnlockControls: UIStackView {
    /// Called once Amber is unlocked from these controls, after the thank-you has shown.
    var onUnlocked: (() -> Void)?
    /// Called when a line of status appears or goes, so whatever holds the controls can make room.
    var onResize: (() -> Void)?
    private var buy: UIButton!
    private let status = label(font: Typeface.rounded(.footnote), color: .secondaryLabel)
    private var restore: UIButton!
    private var observer: NSObjectProtocol?
    /// Hold each button at its current height while it spins: a spinner and a title differ in height.
    private lazy var buyHeight = buy.heightAnchor.constraint(equalToConstant: 0)
    private lazy var restoreHeight = restore.heightAnchor.constraint(equalToConstant: 0)
    private enum Activity { case purchase, restore }
    /// What's in progress here, if anything. Its button shows a spinner in place of its title.
    private var activity: Activity? { didSet { update() } }
    /// A message from the last attempt, such as nothing being found to restore. Cleared on the next attempt.
    private var message: String? { didSet { update() } }

    init() {
        super.init(frame: .zero)
        axis = .vertical
        alignment = .fill
        spacing = 12
        buy = OnboardingPage.primaryButton(FreeTier.Copy.unlock(price: nil)) { [weak self] in self?.purchase() }
        buy.accessibilityIdentifier = "unlockFullVersion"
        buy.heightAnchor.constraint(greaterThanOrEqualToConstant: 54).isActive = true
        // At large text sizes the titles wrap; they stay centred.
        buy.configuration?.titleAlignment = .center
        let shared = buy.configuration?.titleTextAttributesTransformer
        buy.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = shared?.transform(attributes) ?? attributes
            attributes.merge(Self.centred())
            return attributes
        }
        status.textAlignment = .center
        var plain = UIButton.Configuration.plain()
        plain.title = FreeTier.Copy.restore
        // Set here rather than through the tint, which a sheet resets to its own.
        plain.baseForegroundColor = Palette.accentForeground
        plain.titleAlignment = .center
        plain.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = Typeface.rounded(.subheadline, weight: .medium)
            attributes.merge(UnlockControls.centred())
            return attributes
        }
        restore = UIButton(configuration: plain, primaryAction: UIAction { [weak self] _ in self?.restorePurchase() })
        restore.accessibilityIdentifier = "restorePurchase"
        // The text is small, but the button is still easy to tap.
        restore.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        addArrangedSubview(buy)
        addArrangedSubview(status)
        addArrangedSubview(restore)
        setCustomSpacing(4, after: status)
        observer = NotificationCenter.default.addObserver(forName: Store.didChange, object: Store.shared, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        update()
        if Store.shared.product == nil { Task { await Store.shared.loadProduct() } }
    }
    /// Centred lines, so titles that wrap at large text sizes stay centred: `titleAlignment` alone leaves the
    /// wrapped lines ragged left. The title transformers are Sendable closures and a paragraph style isn't
    /// Sendable, so each call makes its own and passes it in by its `NSAttributedString` key.
    nonisolated private static func centred() -> AttributeContainer {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        return AttributeContainer([.paragraphStyle: style])
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    private func update() {
        let store = Store.shared
        let unlocked = store.isUnlocked
        var configuration = buy.configuration
        if unlocked {
            configuration?.title = FreeTier.Copy.thanks
            configuration?.image = UIImage(systemName: "checkmark")
            configuration?.imagePadding = 8
        } else {
            configuration?.title = FreeTier.Copy.unlock(price: store.product?.displayPrice)
            configuration?.image = nil
        }
        buy.configuration = configuration
        setSpinning(activity == .purchase && !unlocked, on: buy, title: configuration?.title, height: buyHeight)
        setSpinning(activity == .restore && !unlocked, on: restore, title: FreeTier.Copy.restore, height: restoreHeight)
        // Kept enabled once unlocked, so the thank-you reads at full strength, but it does nothing then.
        buy.isEnabled = unlocked || (activity == nil && store.canMakePayments)
        buy.isUserInteractionEnabled = !unlocked
        restore.isEnabled = activity == nil && !unlocked
        restore.isHidden = unlocked
        let text = !store.canMakePayments && !unlocked ? FreeTier.Copy.paymentsOff
            : store.isPending && !unlocked ? FreeTier.Copy.pending
            : unlocked ? nil : message
        status.text = text
        if status.isHidden != (text == nil) {
            status.isHidden = text == nil
            onResize?()
        }
    }

    /// Swaps a button's title for a spinner, or back. The button keeps its height, so nothing around it moves,
    /// and VoiceOver still reads the title.
    private func setSpinning(_ spinning: Bool, on button: UIButton, title: String?, height: NSLayoutConstraint) {
        if spinning != height.isActive {
            height.constant = button.bounds.height
            height.isActive = spinning
        }
        button.configuration?.title = spinning ? nil : title
        button.configuration?.showsActivityIndicator = spinning
        button.accessibilityLabel = spinning ? title : nil
    }

    private func purchase() {
        guard let scene = window?.windowScene, activity == nil else { return }
        message = nil
        activity = .purchase
        Task {
            defer { activity = nil }
            do {
                if try await Store.shared.purchase(confirmIn: scene) == .unlocked { finish() }
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? StoreError.unavailable.errorDescription
            }
        }
    }

    private func restorePurchase() {
        guard activity == nil else { return }
        message = nil
        activity = .restore
        Task {
            defer { activity = nil }
            do {
                if try await Store.shared.restore() { finish() } else { message = FreeTier.Copy.nothingToRestore }
            } catch {
                // Cancelling the sign-in isn't a failure worth a message.
                if (error as? StoreKitError).map({ if case .userCancelled = $0 { true } else { false } }) != true {
                    message = StoreError.unavailable.errorDescription
                }
            }
        }
    }

    /// Lets the thank-you show for a moment before whatever holds the controls moves on.
    private func finish() {
        UIAccessibility.post(notification: .announcement, argument: FreeTier.Copy.thanksSpoken)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in self?.onUnlocked?() }
    }
}

