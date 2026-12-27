import AppKit
import XCTest

/// Every tool remains reachable through a group or the Overview toolbar.
let allSections = [
    "overview", "activity", "cleanup", "browserData", "largeFiles", "downloads", "duplicates", "similarPhotos",
    "otherClutter",
    "recentItems", "appRecentItems", "storage", "disks", "diskHealth", "snapshots", "applications", "leftovers",
    "extensions",
    "startup", "processes", "security", "permissions", "developer", "developerTools", "virtualMachines",
]

enum Appearance: String, CaseIterable {
    case light, dark
}

/// Hovering the notice pauses its timer, including when it covers the last scan button.
@MainActor
func waitForClearScreenshot(in app: XCUIApplication) {
    app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.015)).hover()
    XCTAssertTrue(app.buttons["operation.dismiss"].firstMatch.waitForNonExistence(timeout: 15))
}

/// Launches the app in a given language and appearance, independent of the Mac's own settings.
///
/// Appearance is forced with `-ClenvraUITestAppearance`, which the debug app applies as its preferred color
/// scheme. (`-AppleInterfaceStyle` in the argument domain does not work: AppKit keeps the system appearance.)
@MainActor
func launchApp(language: String, appearance: Appearance = .light, arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += arguments
    app.launchArguments += [
        "-AppleLanguages", "(\(language))", "-AppleLocale", language, "-ApplePersistenceIgnoreState", "YES",
        "-ClenvraUITestMainDisplay", "YES",
        "-clenvra.permissionsGuideSeen", "YES",
        "-ClenvraUITestAppearance", appearance.rawValue,
    ]
    if language == "ar" {
        // What Xcode's right-to-left run option passes, so the layout mirrors as on an Arabic system.
        app.launchArguments += ["-NSForceRightToLeftWritingDirection", "YES", "-AppleTextDirection", "YES"]
    }
    // In the test VM only: banners macOS posts (such as "Quick Look Previewer Extensions Added" while Xcode registers
    // its apps) stay over the top of the window until closed.
    if ProcessInfo.processInfo.environment["CLENVRA_VM"] != nil { closeNotificationBanners() }
    // Windows other apps left open (Finder reopens its windows) must not cover the app or the audit measures them.
    for other in NSWorkspace.shared.runningApplications
    where other.activationPolicy == .regular && other.bundleIdentifier != Bundle.main.bundleIdentifier {
        other.hide()
    }
    app.launch()
    return app
}

/// Closes notification banners with Notification Center's own Close button (shown under the pointer), as a person
/// would.
@MainActor
private func closeNotificationBanners() {
    let center = XCUIApplication(bundleIdentifier: "com.apple.notificationcenterui")
    let banners = center.dialogs.scrollViews.groups.matching(NSPredicate(format: "label != ''"))
    for _ in 0..<5 {
        let banner = banners.firstMatch
        guard banner.waitForExistence(timeout: 1) else { return }
        banner.hover()
        let close = center.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Clear"])).firstMatch
        if close.waitForExistence(timeout: 2) {
            close.click()
        } else {
            XCTContext.runActivity(named: "Notification Center") { activity in
                let tree = XCTAttachment(string: center.debugDescription)
                tree.lifetime = .keepAlways
                activity.add(tree)
            }
            return
        }
        _ = banner.waitForNonExistence(timeout: 2)
    }
}

private let toolGroups = [
    "cleanUp": ["cleanup", "browserData", "recentItems", "appRecentItems"],
    "files": ["largeFiles", "downloads", "duplicates", "similarPhotos", "otherClutter"],
    "storage": ["storage", "disks", "diskHealth", "snapshots"],
    "applications": ["applications", "leftovers", "extensions", "startup"],
    "system": ["processes", "security", "permissions"],
    "advanced": ["developer", "developerTools", "virtualMachines"],
]

@MainActor
func open(section: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let group = toolGroups.first { $0.value.contains(section) }?.key
    app.buttons["sidebar.\(group ?? "overview")"].firstMatch.click()
    if section != "overview" {
        let id = section == "activity" ? "overview.activity" : "group.\(section)"
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Missing \(id)", file: file, line: line)
        button.click()
    }
    XCTAssertTrue(
        app.descendants(matching: .any)["section.\(section)"].waitForExistence(timeout: 5),
        "Section \(section) did not appear", file: file, line: line)
}

/// Mean relative luminance (0 black … 1 white) of a screenshot, sampled down to a small grid.
@MainActor
func meanLuminance(of screenshot: XCUIScreenshot) -> Double? {
    guard let cgImage = screenshot.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let side = 64
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
        guard
            let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        return true
    }
    guard drawn else { return nil }
    var total = 0.0
    for index in stride(from: 0, to: pixels.count, by: 4) {
        let red = Double(pixels[index])
        let green = Double(pixels[index + 1])
        let blue = Double(pixels[index + 2])
        total += 0.2126 * red + 0.7152 * green + 0.0722 * blue
    }
    return total / Double(side * side) / 255
}

/// Pages scan only when asked: press the page's Scan button if it shows one, then wait for the results to settle.
@MainActor
func scanAndWait(in app: XCUIApplication, timeout: TimeInterval = 90) {
    let scan =
        app.buttons["browserData.scan"].firstMatch.exists
        ? app.buttons["browserData.scan"].firstMatch : app.buttons["review.scan"].firstMatch
    // A number of tools have their own results layout or an empty state. Wait for the
    // shared introduction and progress screen to leave instead of assuming a results table.
    if scan.waitForExistence(timeout: 2) {
        scan.click()
        XCTAssertTrue(scan.waitForNonExistence(timeout: 10), "Scan did not start")
    }
    let progressIDs = ["review.scanning", "storage.scanning", "duplicates.progress"]
    let scanning = app.descendants(matching: .any)
        .matching(NSPredicate(format: "identifier IN %@", progressIDs)).firstMatch
    XCTAssertTrue(scanning.waitForNonExistence(timeout: timeout), "Scan did not finish")
}
