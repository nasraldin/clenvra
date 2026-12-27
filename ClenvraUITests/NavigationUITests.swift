import XCTest

/// Smoke navigation through every section in each language × appearance.
final class NavigationUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor func testNavigationEnglishLight() { runNavigation(language: "en", appearance: .light) }
    @MainActor func testNavigationEnglishDark() { runNavigation(language: "en", appearance: .dark) }
    @MainActor func testNavigationArabicLight() { runNavigation(language: "ar", appearance: .light) }
    @MainActor func testNavigationArabicDark() { runNavigation(language: "ar", appearance: .dark) }

    @MainActor
    private func runNavigation(language: String, appearance: Appearance) {
        let app = launchApp(language: language, appearance: appearance)
        defer { app.terminate() }
        XCTAssertTrue(app.descendants(matching: .any)["section.overview"].waitForExistence(timeout: 5))

        if language == "ar" {
            XCTAssertTrue(app.buttons["sidebar.storage"].firstMatch.label == "التخزين")
            XCTAssertTrue(app.buttons["sidebar.advanced"].firstMatch.label == "أدوات المطوّر")
        }
        assertAppearance(appearance, of: app)

        for section in allSections {
            open(section: section, in: app)
            if section == "overview" {
                XCTAssertFalse(app.buttons["page.help"].firstMatch.exists)
                XCTAssertFalse(app.buttons["page.home"].firstMatch.exists)
            } else {
                XCTAssertTrue(app.buttons["page.help"].firstMatch.waitForExistence(timeout: 5))
                XCTAssertTrue(app.buttons["page.back"].firstMatch.exists)
                XCTAssertTrue(app.buttons["page.home"].firstMatch.exists)
                XCTAssertTrue(
                    app.descendants(matching: .any)["page.introduction"].firstMatch.waitForExistence(timeout: 5))
            }
        }
    }

    @MainActor
    func testVirtualMachineScanSurvivesNavigation() {
        let app = launchApp(language: "en")
        defer { app.terminate() }
        open(section: "virtualMachines", in: app)
        let scan = app.buttons["review.scan"].firstMatch
        scan.click()
        XCTAssertTrue(waitUntil { !scan.exists })

        let home = app.buttons["page.home"].firstMatch
        home.click()
        XCTAssertTrue(app.buttons["group.virtualMachines"].firstMatch.waitForExistence(timeout: 5))
        home.click()
        XCTAssertTrue(app.buttons["overview.activity"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(home.exists)
        open(section: "virtualMachines", in: app)
        let elements = app.descendants(matching: .any)
        XCTAssertTrue(
            waitUntil {
                elements["review.scanning"].firstMatch.exists || elements["virtualMachines.count"].firstMatch.exists
                    || elements["virtualMachines.empty"].firstMatch.exists
            })
        XCTAssertFalse(scan.exists)
        app.buttons["page.back"].firstMatch.click()
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        XCTAssertTrue(["View Progress", "View Results"].contains(scan.label), "Unexpected action \(scan.label)")
    }

    @MainActor
    func testActivityHomeHelpAndBack() {
        let app = launchApp(language: "en")
        defer { app.terminate() }
        XCTAssertFalse(app.buttons["sidebar.activity"].firstMatch.exists)
        XCTAssertTrue(app.buttons["overview.settings"].firstMatch.waitForExistence(timeout: 5))
        open(section: "activity", in: app)
        app.buttons["review.scan"].firstMatch.click()
        let home = app.descendants(matching: .any)["page.introduction"].firstMatch
        XCTAssertTrue(home.waitForNonExistence(timeout: 5))
        app.buttons["page.help"].firstMatch.click()
        let done = app.buttons["activity.help.done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.click()
        app.buttons["page.back"].firstMatch.click()
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        app.buttons["page.back"].firstMatch.click()
        XCTAssertTrue(app.descendants(matching: .any)["section.overview"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testToolBackReturnsToGroupThenOverview() {
        let app = launchApp(language: "en")
        defer { app.terminate() }
        open(section: "downloads", in: app)
        let back = app.buttons["page.back"].firstMatch
        back.click()
        XCTAssertTrue(app.buttons["group.duplicates"].firstMatch.waitForExistence(timeout: 5))
        back.click()
        XCTAssertTrue(app.buttons["overview.activity"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testAboutAndInspectorHeader() {
        let app = launchApp(language: "en", appearance: .dark)
        defer { app.terminate() }
        app.buttons["sidebar.about"].firstMatch.click()
        XCTAssertTrue(app.staticTexts["about.version"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["page.back"].firstMatch.click()
        XCTAssertTrue(app.buttons["overview.activity"].firstMatch.waitForExistence(timeout: 5))

        open(section: "applications", in: app)
        app.buttons["review.scan"].firstMatch.click()
        let bar = app.toolbars.firstMatch
        let show = bar.buttons["Show Details"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        show.click()
        XCTAssertTrue(bar.buttons["Hide Details"].firstMatch.waitForExistence(timeout: 5))
        assertHeaderBounds(app)
        bar.buttons["page.search"].firstMatch.click()
        XCTAssertTrue(bar.searchFields.firstMatch.waitForExistence(timeout: 5))
        assertHeaderBounds(app)
    }

    @MainActor
    private func assertHeaderBounds(_ app: XCUIApplication) {
        let bounds = app.windows.firstMatch.frame.insetBy(dx: 16, dy: 0)
        let controls = app.toolbars.firstMatch.descendants(matching: .any)
            .matching(
                NSPredicate(
                    format: "elementType IN %@",
                    [
                        XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.menuButton.rawValue,
                        XCUIElement.ElementType.popUpButton.rawValue, XCUIElement.ElementType.searchField.rawValue,
                    ]))
        for item in controls.allElementsBoundByIndex where !item.frame.isEmpty {
            XCTAssertTrue(bounds.contains(item.frame), "Outside header: \(item.label) \(item.frame)")
        }
    }

    @MainActor
    func testDiskHealthReport() {
        let app = launchApp(language: "en", appearance: .dark)
        defer { app.terminate() }
        open(section: "diskHealth", in: app)
        app.buttons["review.scan"].firstMatch.click()
        let row = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "drive.disk")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.click()
        let close = app.buttons["diskHealth.close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["diskHealth.save"].firstMatch.exists)
        close.click()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        row.click()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
    }

    /// Proves the forced appearance took effect: the window is clearly dark or clearly light.
    @MainActor
    private func assertAppearance(_ appearance: Appearance, of app: XCUIApplication) {
        app.activate()
        let window = app.windows.firstMatch
        guard let luminance = meanLuminance(of: window.screenshot()) else {
            return XCTFail("Could not read the window screenshot")
        }
        switch appearance {
        case .dark: XCTAssertLessThan(luminance, 0.35, "Window is not dark (mean luminance \(luminance))")
        case .light: XCTAssertGreaterThan(luminance, 0.6, "Window is not light (mean luminance \(luminance))")
        }
    }

    /// View › Hide Sidebar hides it completely; the toolbar's sidebar button must bring it back.
    @MainActor
    func testSidebarButtonShowsAHiddenSidebar() {
        let app = launchApp(language: "en")
        defer { app.terminate() }
        let row = app.buttons["sidebar.storage"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.windows.firstMatch.click()
        app.typeKey("s", modifierFlags: [.command, .control])  // View › Hide Sidebar
        XCTAssertTrue(waitUntil { !row.exists || !row.isHittable }, "View › Hide Sidebar did not hide the sidebar")
        app.buttons["sidebar.toggle"].firstMatch.click()
        XCTAssertTrue(waitUntil { row.exists && row.isHittable }, "The sidebar button did not show the sidebar")
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }

    @MainActor
    func testPermissionsGuideAppearsOnFirstLaunchAndCanBeDismissed() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)", "-AppleLocale", "en", "-ApplePersistenceIgnoreState", "YES",
            "-ClenvraUITestMainDisplay", "YES",
            "-clenvra.permissionsGuideSeen", "NO",
        ]
        app.launch()
        defer { app.terminate() }
        let guide = app.descendants(matching: .any)["permissionsGuide"]
        XCTAssertTrue(guide.waitForExistence(timeout: 3))
        app.buttons["guide.continue"].click()
        XCTAssertTrue(guide.waitForNonExistence(timeout: 3))
    }
}
