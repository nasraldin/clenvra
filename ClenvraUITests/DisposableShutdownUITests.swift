import XCTest

/// Run from the host only against the uniquely named, disposable Tart clone.
/// Never fall back to the first Stop button. Other running guests may contain live work.
final class DisposableShutdownUITests: XCTestCase {
    @MainActor
    func testCancelThenStop() throws {
        let env = ProcessInfo.processInfo.environment
        let name = env["CLENVRA_SHUTDOWN_FIXTURE"] ?? ""
        try XCTSkipUnless(name.wholeMatch(of: /clenvra-check-[A-F0-9]{8}/) != nil)
        continueAfterFailure = false
        let app = launchApp(language: "en")
        defer { app.terminate() }
        open(section: "virtualMachines", in: app)
        app.buttons["review.scan"].firstMatch.click()
        let stop = app.buttons.matching(
            NSPredicate(format: "identifier == 'virtualMachines.stop' AND value == %@", name)
        ).firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 60))
        stop.click()
        let sheet = app.sheets.firstMatch
        let cancel = sheet.buttons["virtualMachines.stop.cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertTrue(stop.exists)
        stop.click()
        let confirm = sheet.buttons["virtualMachines.stop.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(sheet.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", name)).firstMatch.exists)
        confirm.click()
        XCTAssertTrue(app.staticTexts["Virtual machine stopped"].firstMatch.waitForExistence(timeout: 90))
        XCTAssertFalse(stop.exists)
    }
}
