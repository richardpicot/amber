import XCTest

final class BrowsingTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let fullAccess = springboard.buttons["Allow Full Access"]
        if fullAccess.waitForExistence(timeout: 3) { fullAccess.tap() }
        XCTAssertTrue(app.collectionViews["photoLibrary"].waitForExistence(timeout: 15), "Seed this simulator with photos and grant access before running browsing tests.")
        return app
    }

    func testPhotoPagingAndReturn() {
        let app = launch()
        let first = visibleCell(app, prefix: "photo-")
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        XCTAssertTrue(app.buttons["closePhoto"].waitForExistence(timeout: 5))
        let position = app.staticTexts["photoPosition"]
        let count = Int(position.label.components(separatedBy: " of ").first!)!
        let total = Int(position.label.components(separatedBy: " of ").last!)!
        XCTAssertEqual(count, total, "The library opens at its newest photo, at the bottom.")
        app.swipeRight()
        XCTAssertTrue(position.waitForExistence(timeout: 3))
        XCTAssertTrue(position.label.hasPrefix("\(count - 1) of"))
        app.buttons["closePhoto"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Share"].exists)
        XCTAssertFalse(app.buttons["Delete"].exists)
        screenshot("Photo library", app: app)
    }

    func testTimescalesAndBookPages() {
        let app = launch()
        app.buttons["viewOptions"].tap()
        app.buttons["Years"].tap()
        XCTAssertTrue(visibleCell(app, prefix: "period-").exists)
        visibleCell(app, prefix: "period-").tap()
        XCTAssertTrue(visibleCell(app, prefix: "period-").exists)
        visibleCell(app, prefix: "period-").tap()
        XCTAssertTrue(visibleCell(app, prefix: "photo-").exists)
        app.buttons["viewOptions"].tap()
        app.buttons["Photo books"].tap()
        XCTAssertTrue(app.cells["book-0"].waitForExistence(timeout: 3))
        screenshot("Bookshelf", app: app)
        app.cells["book-0"].tap()
        XCTAssertTrue(app.buttons["openBook"].waitForExistence(timeout: 5))
        app.buttons["openBook"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["collagePhoto-0"].waitForExistence(timeout: 5))
        screenshot("Open book", app: app)
        app.descendants(matching: .any)["collagePhoto-0"].tap()
        XCTAssertTrue(app.buttons["closePhoto"].waitForExistence(timeout: 5))
        app.buttons["closePhoto"].tap()
        XCTAssertTrue(app.buttons["nextPage"].waitForExistence(timeout: 5))
        if app.buttons["nextPage"].isEnabled {
            app.buttons["nextPage"].tap()
            expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["previousPage"])
            waitForExpectations(timeout: 5)
            XCTAssertTrue(app.staticTexts["bookPageCount"].label.hasPrefix("2 of"))
            app.buttons["previousPage"].tap()
            expectation(for: NSPredicate(format: "label BEGINSWITH '1 of'"), evaluatedWith: app.staticTexts["bookPageCount"])
            waitForExpectations(timeout: 5)
        }
    }

    func testNativeSwipeDownDismissal() {
        let app = launch()
        visibleCell(app, prefix: "photo-").tap()
        XCTAssertTrue(app.buttons["closePhoto"].waitForExistence(timeout: 5))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        let finish = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        start.press(forDuration: 0.05, thenDragTo: finish)
        XCTAssertTrue(app.collectionViews["photoLibrary"].waitForExistence(timeout: 5))
    }

    func testNativeEdgeBackDismissalAndGridPinch() {
        let app = launch()
        visibleCell(app, prefix: "photo-").tap()
        XCTAssertTrue(app.buttons["closePhoto"].waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        XCTAssertTrue(app.collectionViews["photoLibrary"].waitForExistence(timeout: 5))
        app.collectionViews["photoLibrary"].pinch(withScale: 0.5, velocity: -1)
        XCTAssertTrue(visibleCell(app, prefix: "period-").exists)
    }

    func testMonthChromeTracksScrolling() {
        let app = launch()
        let title = app.staticTexts["visibleMonth"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Your photos"].exists)
        let initialContext = app.staticTexts["libraryDateContext"].label
        screenshot("Month chrome", app: app)
        for _ in 0..<3 { app.collectionViews["photoLibrary"].swipeDown() }
        XCTAssertNotEqual(app.staticTexts["libraryDateContext"].label, initialContext)
        XCTAssertTrue(app.buttons["viewOptions"].isHittable)
    }

    private func visibleCell(_ app: XCUIApplication, prefix: String) -> XCUIElement {
        let cells = app.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex
        return cells.last(where: { $0.isHittable && $0.frame.midY > 200 }) ?? cells.last!
    }

    private func screenshot(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
