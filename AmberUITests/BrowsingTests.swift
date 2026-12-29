import XCTest

final class BrowsingTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    /// - Parameter unlocked: whether Full Library is owned. Debug builds take it from a launch argument, so the
    ///   browsing tests, which need years of photos, don't go through the App Store.
    private func launch(unlocked: Bool = true, oldestFirst: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        // Start from the whole library, newest on top, whatever album or order an earlier run left.
        // A launch argument overrides the saved UserDefaults value for this launch only.
        app.launchArguments += ["-selectedAlbumID", "", "-oldestFirst", oldestFirst ? "YES" : "NO", "-AmberUnlocked", unlocked ? "YES" : "NO"]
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
        // A playing video hides the toolbar after 3 seconds; a tap on the photo brings it back.
        let close = app.buttons["closePhoto"]
        if !close.exists { photo.tap() }
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        close.tap()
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

    /// With oldest on top, scrolling away from the latest photos offers a way back to them, at every level.
    func testScrollToBottomWithOldestOnTop() {
        let app = launch(oldestFirst: true)
        let grid = app.collectionViews["photoLibrary"], button = app.buttons["scrollToBottom"]
        XCTAssertTrue(visibleCell(app, prefix: "photo-").exists)
        XCTAssertFalse(button.exists, "The grid opens at the bottom.")
        for level in ["All photos", "Months", "Years"] {
            if level != "All photos" {
                app.buttons["viewOptions"].tap()
                app.buttons[level].tap()
                XCTAssertTrue(visibleCell(app, prefix: "period-").exists)
            }
            grid.swipeDown()
            XCTAssertTrue(button.waitForExistence(timeout: 3), "\(level): scrolled away from the bottom.")
            button.tap()
            XCTAssertTrue(button.waitForNonExistence(timeout: 3), "\(level): back at the bottom.")
        }
    }

    func testNoScrollToBottomWithNewestOnTop() {
        let app = launch()
        XCTAssertTrue(visibleCell(app, prefix: "photo-").exists)
        app.collectionViews["photoLibrary"].swipeUp()
        XCTAssertFalse(app.buttons["scrollToBottom"].waitForExistence(timeout: 1))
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
        // Fully on screen: a cell cut off by the bottom edge can put its tap in the system gesture area there.
        let bottom = app.frame.maxY - 60
        return query.allElementsBoundByIndex.last(where: { $0.isHittable && $0.frame.midY > 200 && $0.frame.maxY < bottom }) ?? query.firstMatch
    }

    private func screenshot(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Without the full version: the newest photos, then the note offering it, with Restore Purchase; Months shows
    /// the oldest months dimmed, and tapping one opens the sheet.
    func testFreeVersionShowsTheNewestPhotosAndOffersTheRest() {
        let app = launch(unlocked: false)
        let grid = app.collectionViews["photoLibrary"]
        let last = grid.cells["photo-0-49"]
        for _ in 0..<15 where !last.exists { grid.swipeUp(velocity: .fast) }
        XCTAssertTrue(last.exists, "The newest 50 photos show.")
        grid.swipeUp(velocity: .fast)
        XCTAssertFalse(grid.cells["photo-0-50"].exists, "Only the newest 50 photos show.")

        // Scrolling down tucks the bar away; scrolling back up brings it and the menu back.
        grid.swipeDown()
        XCTAssertTrue(app.buttons["viewOptions"].waitForExistence(timeout: 3))
        app.buttons["viewOptions"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Months")).firstMatch.tap()
        // The oldest month has none of the newest photos, so it's dimmed and offers the full version.
        let months = grid.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", "period-"))
        XCTAssertTrue(months.firstMatch.waitForExistence(timeout: 5), "Months shows the whole library's months.")
        for _ in 0..<12 { grid.swipeUp(velocity: .fast) }
        months.element(boundBy: months.count - 1).tap()
        XCTAssertTrue(app.otherElements["unlockSheet"].waitForExistence(timeout: 3), "A locked month card opens the full version's sheet.")
        XCTAssertTrue(app.buttons["restorePurchase"].exists)
        app.buttons["closeUnlockSheet"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 3))
    }
}
