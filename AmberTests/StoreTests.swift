import StoreKit
import StoreKitTest
import XCTest
@testable import Amber

/// Full Library against the local StoreKit configuration, `Amber.storekit`, with no App Store involved.
@MainActor
final class StoreTests: XCTestCase {
    private var session: SKTestSession!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "Amber")
        session.disableDialogs = true
        session.resetToDefaultState()
        session.clearTransactions()
        defaults = UserDefaults(suiteName: "StoreTests")
        defaults.removePersistentDomain(forName: "StoreTests")
    }

    override func tearDown() async throws {
        session.clearTransactions()
        defaults.removePersistentDomain(forName: "StoreTests")
    }

    /// A store that has finished its launch check and is listening for transactions, as the app is by the time anyone
    /// can buy. A purchase made in the first moments, while StoreKit is still connecting the listener, is never
    /// delivered to it. StoreKit doesn't say when it has connected, hence the short pause.
    private func listeningStore() async throws -> Store {
        let store = Store(defaults: defaults)
        await store.refresh()
        try await Task.sleep(for: .milliseconds(250))
        return store
    }

    /// Waits for the store to reach a state that arrives later, through `Transaction.updates`.
    private func wait(for store: Store, unlocked: Bool, timeout: TimeInterval = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while store.isUnlocked != unlocked && Date() < deadline { try? await Task.sleep(for: .milliseconds(100)) }
    }

    private static func ownsFullLibrary() async -> Bool {
        for await _ in Transaction.currentEntitlements(for: Store.fullVersionID) { return true }
        return false
    }

    /// A store whose Restore reads the local test session rather than asking the real App Store, which would ask
    /// to sign in.
    private func localStore() -> Store {
        let store = Store(defaults: defaults)
        store.syncWithAppStore = {}
        return store
    }

    func testMissingProductCanRetryWithoutBuying() async throws {
        var available = false
        let store = Store(defaults: defaults, refreshOnLaunch: false) {
            guard available else { return [] }
            return try await Product.products(for: [Store.fullVersionID])
        }
        await store.refresh()
        XCTAssertEqual(store.productError, .missingProduct)
        XCTAssertNil(store.product)
        available = true
        await store.loadProduct()
        XCTAssertEqual(store.product?.id, Store.fullVersionID)
        XCTAssertNil(store.productError)
        XCTAssertFalse(store.isUnlocked)
        XCTAssertTrue(session.allTransactions().isEmpty)
    }

    func testNetworkFailureIsDistinctFromMissingProduct() async {
        let store = Store(defaults: defaults, refreshOnLaunch: false) { throw URLError(.notConnectedToInternet) }
        await store.refresh()
        XCTAssertEqual(store.productError, .connection)
        XCTAssertNil(store.product)
        XCTAssertFalse(store.isUnlocked)
    }

    func testProductLoadsAndStartsLocked() async {
        let store = Store(defaults: defaults)
        await store.refresh()
        XCTAssertEqual(store.product?.id, Store.fullVersionID)
        XCTAssertEqual(store.product?.type, .nonConsumable)
        XCTAssertEqual(store.product?.isFamilyShareable, true)
        XCTAssertFalse(store.isUnlocked)
    }

    // Purchases are made through the test session, as the App Store would deliver them. Buying through the store's
    // own `purchase(confirmIn:)` waits on a confirmation screen that unit tests can't show, and the session's purchases
    // skip Ask to Buy, so both are checked by hand, running from Xcode with the scheme's StoreKit configuration.

    func testPurchaseUnlocksAndIsRemembered() async throws {
        let store = try await listeningStore()
        XCTAssertFalse(store.isUnlocked)
        _ = try await session.buyProduct(identifier: Store.fullVersionID)
        await wait(for: store, unlocked: true)
        XCTAssertTrue(store.isUnlocked)
        // The next launch opens unlocked straight away, before the App Store has been asked.
        let nextLaunch = Store(defaults: defaults)
        XCTAssertTrue(nextLaunch.isUnlocked)
    }

    func testRefundLocksAgain() async throws {
        let store = try await listeningStore()
        XCTAssertFalse(store.isUnlocked)
        _ = try await session.buyProduct(identifier: Store.fullVersionID)
        await wait(for: store, unlocked: true)
        XCTAssertTrue(store.isUnlocked)
        let purchase = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: purchase.identifier)
        await wait(for: store, unlocked: false)
        XCTAssertFalse(store.isUnlocked)
        XCTAssertFalse(Store(defaults: defaults).isUnlocked, "A refund is remembered for the next launch too.")
    }

    func testRestoreFindsAnEarlierPurchase() async throws {
        // Bought earlier, as if on another device; this install doesn't know yet.
        _ = try await session.buyProduct(identifier: Store.fullVersionID)
        // The test session records the purchase straight away, but StoreKit's list of what's owned catches up a
        // moment later. A real earlier purchase would already be there, so wait for it before restoring.
        let deadline = Date().addingTimeInterval(5)
        while await !Self.ownsFullLibrary() && Date() < deadline { try? await Task.sleep(for: .milliseconds(100)) }
        let store = localStore()
        let restored = try await store.restore()
        XCTAssertTrue(restored)
        XCTAssertTrue(store.isUnlocked)
    }

    func testRestoreWithNothingBoughtStaysLocked() async throws {
        let store = localStore()
        let restored = try await store.restore()
        XCTAssertFalse(restored)
        XCTAssertFalse(store.isUnlocked)
    }
}
