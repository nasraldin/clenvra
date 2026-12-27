import XCTest

/// End to end for the gap features, on data seeded into the disposable VM by `scripts/e2e-gap-features.sh`
/// (opt-in, `CLENVRA_E2E=1`). Never run on a real Mac: these tests really remove what they find.
///
/// Seeded: `~/.Trash/Foo.app` (com.example.foo) with `~/Library/Application Support/com.example.foo`, a second
/// drive "TestDrive" with `.Trashes/501/old-file.bin`, blurry and dark photos in `~/Pictures/E2E`. The script
/// checks the files on disk afterwards.
final class GapFeaturesE2EUITests: XCTestCase {
    override func setUpWithError() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["CLENVRA_VM"] == "1" && env["CLENVRA_E2E"] == "1", "Disposable guest only")
        continueAfterFailure = false
    }

    @MainActor
    private func startApp() -> XCUIApplication {
        let app = launchApp(language: "en")
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        return app
    }

    /// Confirms the chosen action in the review sheet, then dismisses the cleanup notification.
    @MainActor
    private func confirmAndFinish(in app: XCUIApplication, action: String = "cleanup.trash") {
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 10), "No confirmation sheet")
        app.buttons[action].firstMatch.click()
        let done = app.buttons["operation.dismiss"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 120), "No result after confirming")
        done.click()
        XCTAssertTrue(app.sheets.firstMatch.waitForNonExistence(timeout: 10), "The result sheet did not close")
    }

    @MainActor
    func testLeftoversOfAppInTrash() {
        let app = startApp()
        open(section: "leftovers", in: app)
        scanAndWait(in: app)
        let checkbox = app.checkBoxes["Include com.example.foo"].firstMatch
        XCTAssertTrue(checkbox.waitForExistence(timeout: 30), "The trashed app's data was not listed")
        checkbox.click()
        let dismiss = app.buttons["operation.dismiss"].firstMatch
        if dismiss.exists { dismiss.click() }
        app.buttons["page.primaryAction"].firstMatch.click()
        confirmAndFinish(in: app)
        XCTAssertTrue(checkbox.waitForNonExistence(timeout: 30), "The leftover is still listed after removal")
    }

    @MainActor
    func testTrashOnOtherDrive() {
        let app = startApp()
        open(section: "cleanup", in: app)
        scanAndWait(in: app)
        let checkbox = app.checkBoxes["Include old-file.bin"].firstMatch
        XCTAssertTrue(checkbox.waitForExistence(timeout: 60), "The other drive's Trash was not listed")
        // Clear suggested caches so only the seeded drive is affected.
        XCTAssertEqual(checkbox.value as? Int, 0, "A drive's Trash item was preselected")
        app.descendants(matching: .any)["cleanup.presets"].firstMatch.click()
        app.menuItems["Select None"].firstMatch.click()
        app.buttons["page.search"].firstMatch.click()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("old-file.bin")
        XCTAssertTrue(checkbox.wait(for: \.isHittable, toEqual: true, timeout: 10))
        checkbox.click()
        let dismiss = app.buttons["operation.dismiss"].firstMatch
        if dismiss.exists { dismiss.click() }
        app.buttons["page.primaryAction"].firstMatch.click()
        confirmAndFinish(in: app, action: "cleanup.delete")
        XCTAssertTrue(checkbox.waitForNonExistence(timeout: 30), "The item is still listed after emptying")
    }

    @MainActor
    func testBlurryAndDarkPhotos() {
        let app = startApp()
        open(section: "similarPhotos", in: app)
        app.buttons["review.scan"].firstMatch.click()
        let find = app.buttons["Find Similar Photos"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 10))
        find.click()
        let section = app.descendants(matching: .any)["similarPhotos.lowQuality"].firstMatch
        XCTAssertTrue(section.waitForExistence(timeout: 180), "No blurry or dark photos were listed")
        // A checkbox of the low-quality section, by its label (the section header does not contain the grid).
        let mark = app.checkBoxes["Select photo2-dark.jpg for removal"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 10), "No checkbox for the dark test photo")
        // A scan selects suggestions by default. Start empty before choosing the single fixture.
        let choose = app.descendants(matching: .any)["similarPhotos.presets"].firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 5), "No photo selection menu")
        choose.click()
        let clear = app.menuItems["Select None"].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.click()
        XCTAssertEqual(mark.value as? Int, 0)
        mark.click()
        XCTAssertEqual(mark.value as? Int, 1)
        let dismiss = app.buttons["operation.dismiss"].firstMatch
        if dismiss.exists { dismiss.click() }
        app.buttons["page.primaryAction"].firstMatch.click()
        confirmAndFinish(in: app)
    }

    @MainActor
    func testRemoveSimulatorRuntime() {
        let app = startApp()
        open(section: "developerTools", in: app)
        let check = app.buttons["review.scan"].firstMatch
        if check.waitForExistence(timeout: 10) { check.click() }
        let expand = app.buttons["page.expandAll"].firstMatch
        XCTAssertTrue(expand.wait(for: \.isEnabled, toEqual: true, timeout: 120))
        let scanning = app.descendants(matching: .any)["review.scanning"].firstMatch
        XCTAssertTrue(scanning.waitForNonExistence(timeout: 120))
        if expand.label == "Expand All" { expand.click() }
        let runtime = ProcessInfo.processInfo.environment["CLENVRA_TEST_RUNTIME"] ?? "xrOS 27.0"
        let clean = app.buttons.matching(
            NSPredicate(
                format:
                    "identifier BEGINSWITH 'tools.clean.simulators.runtime.' AND value == %@",
                "\(runtime) Simulator runtime"
            )
        ).firstMatch
        XCTAssertTrue(clean.waitForExistence(timeout: 120), "The \(runtime) runtime was not listed")
        clean.click()
        let run = app.buttons["Run"].firstMatch
        XCTAssertTrue(run.waitForExistence(timeout: 10), "No confirmation for the runtime")
        run.click()
        let details = app.buttons["operation.details"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 300), "No tool report")
        XCTAssertTrue(details.wait(for: \.isHittable, toEqual: true, timeout: 5))
        details.click()
        attachWindow(app)
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "The runtime removal did not finish")
        XCTAssertTrue(app.staticTexts["Finished"].exists, "simctl reported a failure")
        done.click()
    }

    @MainActor private func attachWindow(_ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testPermissionsPageReads() {
        let app = startApp()
        open(section: "permissions", in: app)
        app.buttons["review.scan"].firstMatch.click()
        // The test build has no Full Disk Access in the VM: the page must say so, never show an empty list.
        let prompt = app.staticTexts["Allow Full Disk Access"].firstMatch
        let list = app.outlines.matching(NSPredicate(format: "identifier != 'Sidebar'")).firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 20) || list.exists, "Neither the access prompt nor a list")
        XCTAssertFalse(app.staticTexts["No Permissions"].exists, "An unreadable database looked like no permissions")
    }
}
