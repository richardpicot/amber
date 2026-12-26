import StoreKit
import UIKit
import os

private let storeLog = Logger(subsystem: "co.richardp.amber", category: "StoreKit")

private func logFailure(_ operation: String, _ error: Error) {
    let failure = error as NSError
    storeLog.error("\(operation, privacy: .public) failed: \(failure.domain, privacy: .public) code \(failure.code)")
}

/// Full Library: the one in-app purchase. A non-consumable, bought once and kept for good, on every device
/// signed in to the buyer's Apple Account and, through Family Sharing, by their family.
///
/// The App Store is the source of truth. `Transaction.currentEntitlements` lists what's owned, and works offline
/// from the device's own copy. The answer is also kept in `UserDefaults`, only so the app opens in the right state
/// straight away while the entitlements are read.
@MainActor final class Store {
    static let shared = Store()
    static let fullVersionID = "amber.fullversion"
    static let didChange = Notification.Name("AmberStoreDidChange")

    /// Whether Full Library is owned: bought, restored, or shared by the family.
    private(set) var isUnlocked: Bool {
        didSet {
            guard isUnlocked != oldValue else { return }
            defaults.set(isUnlocked, forKey: Self.cacheKey)
            notify()
        }
    }
    /// The product, for its localised price. `nil` until it has loaded, or if the App Store can't be reached.
    private(set) var product: Product?
    private(set) var productError: StoreError?
    private var lookup: Task<Void, Never>?
    private let fetchProducts: () async throws -> [Product]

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
    init(defaults: UserDefaults = .standard, refreshOnLaunch: Bool = true, fetchProducts: @escaping () async throws -> [Product] = {
        try await Product.products(for: [Store.fullVersionID])
    }) {
        self.fetchProducts = fetchProducts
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
        if refreshOnLaunch { Task { await refresh() } }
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

    /// Launch and the unlock sheet can ask for the price at the same time.
    func loadProduct() async {
        guard product == nil else { return }
        if let lookup { return await lookup.value }
        productError = nil
        let request = Task {
            do {
                product = try await fetchProducts().first { $0.id == Self.fullVersionID }
                if product == nil {
                    productError = .missingProduct
                    storeLog.error("StoreKit returned no match for \(Self.fullVersionID, privacy: .public)")
                } else {
                    storeLog.info("Loaded \(Self.fullVersionID, privacy: .public)")
                }
            } catch {
                productError = StoreError.lookupFailure(error)
                logFailure("Product lookup", error)
            }
            lookup = nil
            notify()
        }
        lookup = request
        notify()
        await request.value
    }

    /// Buys Full Library. Apple's confirmation sheet shows in `scene`, the window the person is using.
    func purchase(confirmIn scene: UIScene) async throws -> PurchaseOutcome {
        guard let product else { throw productError ?? StoreError.unavailable }
        let outcome: Product.PurchaseResult
        do {
            outcome = try await product.purchase(confirmIn: scene)
        } catch {
            logFailure("Purchase", error)
            throw error
        }
        switch outcome {
        case .success(let result):
            guard case .verified = result else {
                storeLog.error("Purchase verification failed")
                throw StoreError.verification
            }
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
        do {
            try await syncWithAppStore()
        } catch {
            logFailure("Restore", error)
            throw error
        }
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
    case unavailable, missingProduct, connection, verification

    static func lookupFailure(_ error: Error) -> StoreError {
        if error is URLError { return .connection }
        if let storeError = error as? StoreKitError, case .networkError = storeError { return .connection }
        return .unavailable
    }

    var errorDescription: String? {
        switch self {
        case .missingProduct: "Full Library isn’t available in the App Store right now."
        case .connection: "Check your internet connection and try again."
        case .unavailable: "The App Store can’t be reached right now. Try again in a moment."
        case .verification: "Your purchase couldn’t be verified. Try Restore Purchase."
        }
    }
}
