import XCTest

/// End to end for Recent Items, on lists filled in the disposable VM by `scripts/e2e-recent-items.sh` (opt-in,
/// `CLENVRA_E2E=1`). Never run on a real Mac: these tests really clear the lists. The script checks the lists
/// afterwards.
final class RecentItemsE2EUITests: XCTestCase {
    override func setUpWithError() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["CLENVRA_VM"] == "1" && env["CLENVRA_E2E"] == "1", "Disposable guest only")
        continueAfterFailure = false
    }

    /// Clears the checked lists: the primary action, Clear in the confirmation (Cancel is its default button, so
    /// Clear is clicked inside the dialog, never a Touch Bar copy), then dismiss the result.
    @MainActor
    private func clear(in app: XCUIApplication, expecting results: [String], action: String = "cleanup.delete") {
        app.buttons["page.primaryAction"].firstMatch.click()
        let clear = app.buttons[action].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 10), "No confirmation")
        clear.click()
        let predicates = results.map { NSPredicate(format: "value BEGINSWITH %@", $0) }
        let done = app.staticTexts.matching(NSCompoundPredicate(orPredicateWithSubpredicates: predicates)).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 60), "No result “\(results)”")
        app.buttons["operation.dismiss"].firstMatch.click()
        XCTAssertTrue(
            app.buttons["operation.dismiss"].firstMatch.waitForNonExistence(timeout: 10), "The result stayed open")
    }

    @MainActor
    func testClearsMacListsThenAnAppsList() {
        let app = launchApp(language: "en")
        defer { app.terminate() }
        open(section: "recentItems", in: app)
        app.buttons["review.scan"].firstMatch.click()
        for list in ["Recent Applications", "Recent Documents", "Finder’s Recent Folders"] {
            let checkbox = app.checkBoxes["Include \(list)"].firstMatch
            XCTAssertTrue(checkbox.waitForExistence(timeout: 10), "\(list) is not listed")
            checkbox.click()
        }
        // As a person would: a list highlighted while it is cleared (its rows then go away).
        app.staticTexts["Recent Documents"].firstMatch.click()
        clear(in: app, expecting: ["The lists are empty now.", "Cleared."])
        sleep(5)
        XCTAssertEqual(app.state, .runningForeground, "Clenvra stopped after clearing")
        XCTAssertTrue(
            app.checkBoxes["Include Recent Documents"].waitForNonExistence(timeout: 10),
            "Recent Documents is still listed")

        open(section: "appRecentItems", in: app)
        app.buttons["review.scan"].firstMatch.click()
        let textEdit = app.checkBoxes["Include TextEdit"].firstMatch
        XCTAssertTrue(textEdit.waitForExistence(timeout: 10), "TextEdit's list is not listed")
        textEdit.click()
        clear(in: app, expecting: ["Cleared."], action: "cleanup.trash")
        sleep(5)
        XCTAssertEqual(app.state, .runningForeground, "Clenvra stopped after clearing")

        // Switching between the two tabs after clearing used to stop the app on macOS 27.
        for section in ["recentItems", "appRecentItems", "recentItems", "appRecentItems"] {
            open(section: section, in: app)
        }
        sleep(3)
        XCTAssertEqual(app.state, .runningForeground, "Clenvra stopped while switching tabs")
        XCTAssertTrue(textEdit.waitForNonExistence(timeout: 10), "TextEdit's list is still listed")
    }
}
