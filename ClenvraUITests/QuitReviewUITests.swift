import AppKit
import XCTest

final class QuitReviewUITests: XCTestCase {
    /// Only scripts/e2e-quit-review.sh creates and opts in a disposable, uniquely named Cocoa app.
    @MainActor
    func testQuitRequiresConsentAndReturnsToReview() throws {
        guard let name = ProcessInfo.processInfo.environment["CLENVRA_QUIT_FIXTURE"],
            name.hasPrefix("ClenvraFixture"), UUID(uuidString: String(name.dropFirst("ClenvraFixture".count))) != nil
        else { throw XCTSkip("Run scripts/e2e-quit-review.sh") }
        continueAfterFailure = false
        let id = "com.example." + name
        let fixture = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: id).first)
        let url = try XCTUnwrap(fixture.bundleURL)
        let expected = try XCTUnwrap(ProcessInfo.processInfo.environment["CLENVRA_QUIT_BUNDLE"])
        XCTAssertTrue(expected.hasSuffix("/Applications/" + name + ".app"))
        XCTAssertEqual(url.standardizedFileURL.path, expected)
        let app = launchApp(language: "en", appearance: .dark)
        defer { app.terminate() }
        open(section: "applications", in: app)
        app.buttons["review.scan"].firstMatch.click()
        let search = app.buttons["page.search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.click()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(name)
        let check = app.checkBoxes["Check " + name].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 30))
        check.click()
        app.buttons["applications.uninstall"].firstMatch.click()
        let quit = app.buttons["owner.quit." + id].firstMatch
        XCTAssertTrue(quit.waitForExistence(timeout: 30))
        let trash = app.buttons["applications.uninstall.trash"].firstMatch
        XCTAssertFalse(trash.isEnabled)
        quit.click()
        let cancel = app.buttons["owner.quit.cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        let image = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        image.lifetime = .keepAlways
        add(image)
        cancel.click()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertFalse(fixture.isTerminated)
        XCTAssertFalse(trash.isEnabled)
        quit.click()
        app.buttons["owner.quit.confirm"].firstMatch.click()
        XCTAssertTrue(trash.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        XCTAssertTrue(fixture.isTerminated)
        app.buttons["applications.uninstall.cancel"].firstMatch.click()
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }
}
