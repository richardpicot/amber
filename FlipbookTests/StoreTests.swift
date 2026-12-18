import StoreKitTest
import XCTest
@testable import Flipbook

/// Amber Full Version against the local StoreKit configuration, `Amber.storekit`, with no App Store involved.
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

    /// Waits for the store to reach a state that arrives later, through `Transaction.updates`.
    private func wait(for store: Store, unlocked: Bool, timeout: TimeInterval = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while store.isUnlocked != unlocked && Date() < deadline { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// A store whose Restore reads the local test session rather than asking the real App Store, which would ask
    /// to sign in.
    private func localStore() -> Store {
        let store = Store(defaults: defaults)
        store.syncWithAppStore = {}
        return store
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
        let store = Store(defaults: defaults)
        _ = try await session.buyProduct(identifier: Store.fullVersionID)
        await wait(for: store, unlocked: true)
        XCTAssertTrue(store.isUnlocked)
        // The next launch opens unlocked straight away, before the App Store has been asked.
        let nextLaunch = Store(defaults: defaults)
        XCTAssertTrue(nextLaunch.isUnlocked)
    }

    func testRefundLocksAgain() async throws {
        let store = Store(defaults: defaults)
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
