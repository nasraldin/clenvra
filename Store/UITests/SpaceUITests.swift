import AppKit
import XCTest

final class SpaceUITests: XCTestCase {
    // macOS 26 can flag black-on-white text. Require measurable contrast in the actual
    // rendered text crop, discarding outliers so one bright or dark pixel cannot pass it.
    @MainActor
    private static func textContrast(_ element: XCUIElement) -> Double? {
        guard element.exists, element.elementType == .staticText,
            let image = element.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: image)
        func linear(_ component: CGFloat) -> Double {
            let v = Double(component)
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        var samples: [Double] = []
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return nil }
                samples.append(
                    0.2126 * linear(pixel.redComponent) + 0.7152 * linear(pixel.greenComponent)
                        + 0.0722 * linear(pixel.blueComponent))
            }
        }
        guard samples.count >= 100 else { return nil }
        samples.sort()
        let trim = samples.count / 100
        return (samples[samples.count - 1 - trim] + 0.05) / (samples[trim] + 0.05)
    }

    @MainActor
    private func audit(_ app: XCUIApplication) throws {
        let window = app.windows.firstMatch.frame
        try app.performAccessibilityAudit { issue in
            // AppKit's noninteractive window content wrapper duplicates the enclosing window.
            if issue.auditType == .sufficientElementDescription, let item = try? issue.element?.snapshot(),
                item.elementType == .group, item.frame == window, item.label.isEmpty, !item.isEnabled
            {
                return true
            }
            // The native macOS window title sits over system glass outside our view.
            if issue.auditType == .contrast, let item = try? issue.element?.snapshot(),
                item.elementType == .staticText, item.frame.minY == window.minY,
                item.value as? String == "Clenvra Space"
            {
                return true
            }
            if ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26,
                let element = issue.element, let item = try? element.snapshot()
            {
                // The virtual Touch Bar is outside this app's window and has no app controls.
                if issue.auditType == .sufficientElementDescription, item.elementType == .touchBar,
                    !item.isEnabled, !window.intersects(item.frame), item.children.isEmpty
                {
                    return true
                }
                // AppKit's disabled decorative group is nested in the system full-screen button.
                if issue.auditType == .parentChild, item.elementType == .group, !item.isEnabled,
                    item.frame.size == CGSize(width: 14, height: 14)
                {
                    let button = app.windows.firstMatch.buttons["_XCUI:FullScreenWindow"]
                    if button.exists, button.frame.contains(item.frame) { return true }
                }
                if issue.auditType == .contrast, let ratio = Self.textContrast(element) {
                    print("Measured static text contrast: \(ratio)")
                    return ratio >= 4.5
                }
            }
            print("Audit: \(issue.compactDescription) on \(String(describing: issue.element))")
            return false
        }
    }

    @MainActor
    func testEnglish() throws { try runFlow(arabic: false) }

    @MainActor
    func testArabic() throws { try runFlow(arabic: true) }

    @MainActor
    private func runFlow(arabic: Bool) throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appending(path: "SpaceTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let bytes = Data(repeating: 21, count: 1_100_000)
        for name in ["First.bin", "Second.bin"] { try bytes.write(to: folder.appending(path: name)) }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en", "-ApplePersistenceIgnoreState", "YES"]
        if arabic {
            app.launchArguments = [
                "-AppleLanguages", "(ar)", "-AppleLocale", "ar", "-ApplePersistenceIgnoreState", "YES",
                "-NSForceRightToLeftWritingDirection", "YES", "-AppleTextDirection", "YES",
            ]
        }
        app.launch()
        defer { app.terminate() }
        let hasSavedFolder = app.buttons[arabic ? "فتح المجلد المحفوظ" : "Open Saved Folder"].exists
        try audit(app)
        app.buttons[arabic ? "اختيار مجلد…" : "Choose Folder…"].click()
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeText(folder.path + "/")
        app.typeKey(.return, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["scanRoot"].waitForExistence(timeout: 8))
        try audit(app)
        app.radioButtons[arabic ? "أكبر الملفات" : "Largest Files"].click()
        XCTAssertTrue(app.staticTexts["First.bin"].waitForExistence(timeout: 3))
        try audit(app)
        app.radioButtons[arabic ? "الملفات المكرّرة" : "Duplicates"].click()
        app.buttons[arabic ? "مقارنة الملفات" : "Compare Files"].click()
        XCTAssertTrue(app.staticTexts["Second.bin"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["First.bin"].exists)
        try audit(app)
        if !hasSavedFolder {
            app.toolbars.buttons[arabic ? "تذكّر المجلد" : "Remember Folder"].click()
            app.terminate()
            app.launch()
            app.buttons[arabic ? "فتح المجلد المحفوظ" : "Open Saved Folder"].click()
            XCTAssertTrue(app.staticTexts["scanRoot"].waitForExistence(timeout: 5))
            if !arabic {
                // The bookmark survives a restart, but it must not override lost filesystem permissions.
                app.terminate()
                let manager = FileManager.default
                try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
                defer { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
                app.launch()
                app.buttons["Open Saved Folder"].click()
                XCTAssertTrue(app.windows["main"].buttons["OK"].waitForExistence(timeout: 8))
                XCTAssertFalse(app.staticTexts["scanRoot"].exists)
                app.windows["main"].buttons["OK"].click()
                try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
                app.buttons["Open Saved Folder"].click()
                XCTAssertTrue(app.staticTexts["scanRoot"].waitForExistence(timeout: 8))
            }
            app.toolbars.buttons[arabic ? "نسيان المجلد" : "Forget Folder"].click()
            app.toolbars.buttons[arabic ? "إغلاق المجلد" : "Close Folder"].click()
            XCTAssertFalse(app.buttons[arabic ? "فتح المجلد المحفوظ" : "Open Saved Folder"].exists)
        }
        app.links[arabic ? "سياسة الخصوصية" : "Privacy Policy"].click()
        XCTAssertTrue(app.windows["privacy"].waitForExistence(timeout: 3))
        XCTAssertEqual(try Data(contentsOf: folder.appending(path: "First.bin")), bytes)
    }
}
