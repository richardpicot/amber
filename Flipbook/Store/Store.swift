import StoreKit
import UIKit

/// Amber Full Version: the one in-app purchase. A non-consumable, bought once and kept for good, on every device
/// signed in to the buyer's Apple Account and, through Family Sharing, by their family.
///
/// The App Store is the source of truth. `Transaction.currentEntitlements` lists what's owned, and works offline
/// from the device's own copy. The answer is also kept in `UserDefaults`, only so the app opens in the right state
/// straight away while the entitlements are read.
@MainActor final class Store {
    static let shared = Store()
    static let fullVersionID = "amber.fullversion"
    static let didChange = Notification.Name("AmberStoreDidChange")

    /// Whether Amber Full Version is owned: bought, restored, or shared by the family.
    private(set) var isUnlocked: Bool {
        didSet {
            guard isUnlocked != oldValue else { return }
            defaults.set(isUnlocked, forKey: Self.cacheKey)
            notify()
        }
    }
    /// The product, for its localised price. `nil` until it has loaded, or if the App Store can't be reached.
    private(set) var product: Product?
    /// A purchase is waiting for someone else to approve it, as with Ask to Buy. The answer comes later through
    /// `Transaction.updates`.
    private(set) var isPending = false {
        didSet { if isPending != oldValue { notify() } }
    }
    /// False when purchases are turned off on this device, for example in Screen Time.
    var canMakePayments: Bool { AppStore.canMakePayments }

    enum PurchaseOutcome { case unlocked, pending, cancelled }

    /// Asks the App Store for the account's purchases. Tests swap it out: the local StoreKit test session can't
    /// stand in for it, and the real one would ask to sign in.
    var syncWithAppStore: () async throws -> Void = { try await AppStore.sync() }

    private static let cacheKey = "fullVersionUnlocked"
    private let defaults: UserDefaults
    private var updates: Task<Void, Never>?
    /// Set in debug builds only, from the `-AmberUnlocked YES` or `NO` launch argument, so tests and screenshots
    /// can choose a state without going through the App Store. Release builds have no way round the purchase.
    private let forced: Bool?

    /// - Parameter defaults: where the last known state is kept; tests pass their own.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if DEBUG
        // A launch argument arrives as text, which `bool(forKey:)` reads as YES or NO.
        forced = defaults.object(forKey: "AmberUnlocked") == nil ? nil : defaults.bool(forKey: "AmberUnlocked")
        #else
        forced = nil
        #endif
        isUnlocked = forced ?? defaults.bool(forKey: Self.cacheKey)
        // Listens for the whole life of the app: Ask to Buy approvals, purchases made on other devices, refunds,
        // and changes to Family Sharing all arrive here. The task runs on the main actor, but waiting for the next
        // transaction suspends it rather than blocking anything.
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
        Task { await refresh() }
    }

    deinit { updates?.cancel() }

    /// Reads what's owned from the App Store, and loads the product if it hasn't loaded yet.
    func refresh() async {
        var owned = false
        for await result in Transaction.currentEntitlements(for: Self.fullVersionID) {
            // Only a transaction signed by the App Store counts. Refunded purchases are left out of the list, but a
            // revocation date is checked too, in case one arrives before the list catches up.
            if case .verified(let transaction) = result, transaction.revocationDate == nil { owned = true }
        }
        if forced == nil { isUnlocked = owned }
        if owned { isPending = false }
        if product == nil { await loadProduct() }
    }

    /// Loads the product. Safe to call again after a failure, such as being offline.
    func loadProduct() async {
        product = try? await Product.products(for: [Self.fullVersionID]).first
        notify()
    }

    /// Buys Amber Full Version. Apple's confirmation sheet shows in `scene`, the window the person is using.
    func purchase(confirmIn scene: UIScene) async throws -> PurchaseOutcome {
        if product == nil { await loadProduct() }
        guard let product else { throw StoreError.unavailable }
        switch try await product.purchase(confirmIn: scene) {
        case .success(let result):
            await handle(result)
            return isUnlocked ? .unlocked : .cancelled
        case .pending:
            isPending = true
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    /// Restore Purchase. Asks the App Store for this Apple Account's purchases, which may ask the person to sign in,
    /// so it only runs when they tap Restore. Returns whether Amber is now unlocked.
    func restore() async throws -> Bool {
        try await syncWithAppStore()
        await refresh()
        return isUnlocked
    }

    private func handle(_ result: VerificationResult<Transaction>) async {
        // Never unlock for a transaction the App Store didn't sign.
        guard case .verified(let transaction) = result else { return }
        await refresh()
        // Finished once the unlock is delivered, or StoreKit keeps handing it back.
        await transaction.finish()
    }

    private func notify() { NotificationCenter.default.post(name: Self.didChange, object: self) }
}

enum StoreError: LocalizedError {
    case unavailable
    var errorDescription: String? { "The App Store can’t be reached right now. Try again in a moment." }
}
