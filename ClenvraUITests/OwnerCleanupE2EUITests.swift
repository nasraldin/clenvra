import AppKit
import XCTest

/// The fixtures and filesystem postconditions are in scripts/e2e-owner-cleanup.sh.
final class OwnerCleanupE2EUITests: XCTestCase {
    override func setUpWithError() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["CLENVRA_VM"] == "1" && env["CLENVRA_OWNER_E2E"] == "1")
        continueAfterFailure = false
    }

    @MainActor
    private func click(_ control: XCUIElement, timeout: TimeInterval = 20) {
        XCTAssertTrue(control.waitForExistence(timeout: timeout), "Missing \(control)")
        XCTAssertTrue(control.wait(for: \.isEnabled, toEqual: true, timeout: timeout))
        control.click()
    }

    @MainActor
    func testBrowserBackgroundHelper() throws {
        let helper = Process()
        helper.executableURL = URL(
            filePath: "/Users/admin/Applications/ClenvraBrowserFixture.app/Contents/MacOS/BackgroundFixture")
        helper.arguments = ["120"]
        try helper.run()
        defer { if helper.isRunning { helper.terminate() } }
        let app = launchApp(language: "en")
        defer { app.terminate() }
        open(section: "browserData", in: app)
        click(app.buttons["browserData.scan"].firstMatch)
        let recheck = app.buttons["browserData.recheck.chrome"].firstMatch
        XCTAssertTrue(recheck.waitForExistence(timeout: 60))
        XCTAssertFalse(app.buttons["owner.quit.com.google.Chrome"].firstMatch.exists)
        XCTAssertFalse(app.buttons["browserData.remove"].firstMatch.isEnabled)
        XCTAssertTrue(helper.isRunning)
        helper.terminate()
        helper.waitUntilExit()
        click(recheck)
        XCTAssertTrue(app.buttons["browserData.details.chrome"].firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(recheck.exists)
        XCTAssertTrue(app.checkBoxes["browserData.select.chrome"].firstMatch.isEnabled)
    }

    @MainActor
    func testOneBrowserCategory() throws {
        let app = launchApp(language: "en")
        defer { app.terminate() }
        open(section: "browserData", in: app)
        click(app.buttons["browserData.scan"].firstMatch)
        click(app.buttons["browserData.details.chrome"].firstMatch, timeout: 90)
        let history = app.checkBoxes["browserData.group.chrome.history"].firstMatch
        click(history)
        XCTAssertEqual(history.value as? Int, 1)
        let remove = app.buttons["browserData.remove"].firstMatch
        click(remove)
        click(app.buttons["browserData.cancel"].firstMatch)
        XCTAssertEqual(history.value as? Int, 1)
        click(remove)
        click(app.buttons["browserData.trash"].firstMatch)
        XCTAssertTrue(history.waitForNonExistence(timeout: 30))
        XCTAssertTrue(app.checkBoxes["browserData.group.chrome.cookies"].firstMatch.waitForExistence(timeout: 20))
    }

    @MainActor
    func testRefusedQuitKeepsRemovalBlocked() throws {
        let id = "com.example.ClenvraRefusal"
        let fixture = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: id).first)
        XCTAssertEqual(fixture.bundleURL?.path, "/Users/admin/Applications/ClenvraRefusal.app")
        let app = launchApp(language: "en")
        defer { app.terminate() }
        open(section: "applications", in: app)
        click(app.buttons["review.scan"].firstMatch)
        click(app.buttons["page.search"].firstMatch)
        app.searchFields.firstMatch.typeText("ClenvraRefusal")
        click(app.checkBoxes["Check ClenvraRefusal"].firstMatch, timeout: 60)
        click(app.buttons["applications.uninstall"].firstMatch)
        click(app.buttons["owner.quit." + id].firstMatch)
        click(app.buttons["owner.quit.confirm"].firstMatch)
        click(app.buttons["Check Again"].firstMatch, timeout: 30)
        XCTAssertFalse(fixture.isTerminated)
        for action in ["trash", "delete"] {
            let button = app.buttons["applications.uninstall." + action].firstMatch
            XCTAssertTrue(button.exists)
            XCTAssertFalse(button.isEnabled)
        }
        click(app.buttons["applications.uninstall.cancel"].firstMatch)
    }

    @MainActor
    func testResetRunningFixture() throws {
        let id = "com.example.ClenvraResetFixture"
        let fixture = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: id).first)
        XCTAssertEqual(fixture.bundleURL?.path, "/Users/admin/Applications/ClenvraResetFixture.app")
        let app = launchApp(language: "en", appearance: .dark)
        defer { app.terminate() }
        open(section: "applications", in: app)
        click(app.buttons["review.scan"].firstMatch)
        click(app.buttons["page.search"].firstMatch)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("ClenvraResetFixture")
        click(app.staticTexts["ClenvraResetFixture"].firstMatch, timeout: 60)
        click(app.descendants(matching: .any)["applications.more"].firstMatch)
        click(app.menuItems["Reset App…"].firstMatch)
        let sheet = app.sheets.firstMatch
        click(sheet.buttons["owner.quit." + id].firstMatch)
        click(app.buttons["owner.quit.confirm"].firstMatch)
        click(sheet.buttons["Reset…"].firstMatch)
        XCTAssertTrue(fixture.isTerminated)
        click(app.buttons["cleanup.trash"].firstMatch)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["ClenvraResetFixture"].firstMatch.waitForExistence(timeout: 20))
    }
}
