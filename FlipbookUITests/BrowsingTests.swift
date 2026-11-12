import XCTest

final class BrowsingTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        // Start from the whole library, whatever album an earlier run selected. A launch argument
        // overrides the saved UserDefaults value for this launch, and the app then clears it.
        app.launchArguments += ["-selectedAlbumID", ""]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let fullAccess = springboard.buttons["Allow Full Access"]
        if fullAccess.waitForExistence(timeout: 3) { fullAccess.tap() }
        XCTAssertTrue(app.collectionViews["photoLibrary"].waitForExistence(timeout: 15), "Seed this simulator with photos and grant access before running browsing tests.")
        return app
    }

    func testPhotoPagingAndReturn() throws {
        let app = launch()
        // The grid is newest first and opens at the top, so its first cell is the newest photo.
        let first = app.cells["photo-0-0"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        XCTAssertTrue(app.buttons["closePhoto"].waitForExistence(timeout: 5))
        // The viewer draws no position label; the photo's accessibility value carries "N of M" for VoiceOver.
        let photo = app.descendants(matching: .any).matching(identifier: "photoDetail").firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        let position = try XCTUnwrap(photo.value as? String)
        XCTAssertTrue(position.hasPrefix("1 of"), "The newest photo is first. Found \(position).")
        app.swipeLeft()
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", "2 of"), evaluatedWith: photo)
        waitForExpectations(timeout: 3)
        app.buttons["closePhoto"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Share"].exists)
        XCTAssertFalse(app.buttons["Delete"].exists)
        screenshot("Photo library", app: app)
    }

    func testTimescales() {
        let app = launch()
        app.buttons["viewOptions"].tap()
        app.buttons["Years"].tap()
        XCTAssertTrue(visibleCell(app, prefix: "period-").exists)
        visibleCell(app, prefix: "period-").tap()
        XCTAssertTrue(visibleCell(app, prefix: "period-").exists)
        visibleCell(app, prefix: "period-").tap()
        XCTAssertTrue(visibleCell(app, prefix: "photo-").exists)
        app.buttons["viewOptions"].tap()
        XCTAssertFalse(app.buttons["Photo books"].exists, "Photo books are hidden from the menu for now.")
    }

    /// Matches `LibraryViewController.showsPhotoBooks`, which UI tests can't read because they run the app separately.
    private let photoBooksInMenu = false

    func testBookPages() throws {
        try XCTSkipUnless(photoBooksInMenu, "Photo books are hidden from the menu for now.")
        let app = launch()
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

    func testSwipeDownDismissal() {
        let app = launch()
        visibleCell(app, prefix: "photo-").tap()
        XCTAssertTrue(app.buttons["closePhoto"].waitForExistence(timeout: 5))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        let finish = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        start.press(forDuration: 0.05, thenDragTo: finish)
        assertViewerClosed(app)
    }

    func testEdgeSwipeDismissalAndGridPinch() {
        let app = launch()
        visibleCell(app, prefix: "photo-").tap()
        XCTAssertTrue(app.buttons["closePhoto"].waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        assertViewerClosed(app)
        app.collectionViews["photoLibrary"].pinch(withScale: 0.5, velocity: -1)
        XCTAssertTrue(visibleCell(app, prefix: "period-").exists)
    }

    func testEdgeSwipeGoesUpALevel() {
        let app = launch()
        XCTAssertTrue(visibleCell(app, prefix: "photo-").exists)
        let swipe = { app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))) }
        // Year cards are labelled "2026, 18 photos"; month cards "November 2026, 6 photos".
        let yearCard = app.cells.matching(NSPredicate(format: "identifier BEGINSWITH 'period-' AND label MATCHES %@", "[0-9]{4}, .*")).firstMatch
        swipe()
        XCTAssertTrue(visibleCell(app, prefix: "period-").exists, "All photos goes up to months.")
        XCTAssertFalse(yearCard.exists, "One swipe goes up one level, to months.")
        swipe()
        XCTAssertTrue(yearCard.waitForExistence(timeout: 3), "Months go up to years.")
    }

    func testHeaderNamesLibrary() {
        let app = launch()
        let album = app.navigationBars.staticTexts["Library"]
        XCTAssertTrue(album.waitForExistence(timeout: 5), "With no album selected, the bar names the whole library.")
        XCTAssertFalse(app.staticTexts["Your photos"].exists)
        screenshot("Library header", app: app)
        for _ in 0..<3 { app.collectionViews["photoLibrary"].swipeDown() }
        XCTAssertEqual(album.label, "Library", "Scrolling back up keeps the bar showing.")
        XCTAssertTrue(app.buttons["viewOptions"].isHittable)
    }

    /// The grid stays in the view hierarchy behind the viewer, so its existence doesn't prove the viewer closed.
    /// Wait for the viewer's own Back button to disappear, which also waits out the closing animation: the
    /// viewer ignores touches until it finishes.
    private func assertViewerClosed(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.buttons["closePhoto"].waitForNonExistence(timeout: 5), "The photo viewer is still open.", file: file, line: line)
    }

    private func visibleCell(_ app: XCUIApplication, prefix: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let query = app.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
        XCTAssertTrue(query.firstMatch.waitForExistence(timeout: 5), "No cell whose identifier starts with \"\(prefix)\".", file: file, line: line)
        return query.allElementsBoundByIndex.last(where: { $0.isHittable && $0.frame.midY > 200 }) ?? query.firstMatch
    }

    private func screenshot(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
