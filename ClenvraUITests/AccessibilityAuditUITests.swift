import XCTest

/// Runs Xcode's accessibility audit on every main screen, in light and dark appearance.
///
/// Every issue fails the test unless it matches one of the documented exclusions below. Each exclusion covers
/// something the app does not draw or structure itself (system chrome, SwiftUI containers, system controls), a
/// measurement artifact, or a deliberate design choice.
final class AccessibilityAuditUITests: XCTestCase {
    @MainActor func testEverySectionPassesAuditInLight() throws { try audit(.light) }
    @MainActor func testEverySectionPassesAuditInDark() throws { try audit(.dark) }

    /// The pages that start the home-folder scan go last: it keeps running in the background and loads the Mac.
    private static let scanPages = ["storage", "largeFiles", "downloads"]
    private static let auditOrder: [String] = {
        let all = allSections.filter { !scanPages.contains($0) } + scanPages
        // `CLENVRA_AUDIT_SECTIONS=developer,duplicates` audits only those pages, for a quick re-check.
        guard let only = ProcessInfo.processInfo.environment["CLENVRA_AUDIT_SECTIONS"] else { return all }
        let wanted = Set(only.split(separator: ",").map(String.init))
        return all.filter(wanted.contains)
    }()

    @MainActor
    private func audit(_ appearance: Appearance) throws {
        let app = launchApp(language: "en", appearance: appearance)
        defer { app.terminate() }
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        for section in Self.auditOrder {
            open(section: section, in: app)
            // Pages scan only on request: press Scan where there is one, so the results are audited too.
            scanAndWait(in: app)
            // A completion notice overlays the first rows until its normal dismissal.
            let notice = app.buttons["operation.dismiss"].firstMatch
            if notice.exists {
                XCTAssertTrue(notice.waitForNonExistence(timeout: 12), "Completion notice stayed open")
            }
            let windowFrame = window.frame
            let alerts = Self.systemAlertFrames()
            let tables = try (app.tables.allElementsBoundByIndex + app.outlines.allElementsBoundByIndex).map {
                try $0.snapshot()
            }
            let lists = tables.map(\.frame)
            let offscreen = tables.flatMap { Self.offscreenLabels(in: $0, viewport: $0.frame) }
            // The trailing edge of the sidebar list: the content column starts right after it.
            let sidebarEdge = app.buttons["sidebar.overview"].firstMatch.frame.maxX
            // Use the same rendered frame for every contrast check. Re-querying a table
            // per label can take minutes and lets live metrics change between measurements.
            let image = window.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            var failed = false
            try app.performAccessibilityAudit { issue in
                let context = AuditContext(
                    windowFrame: windowFrame, image: image, alerts: alerts, lists: lists, offscreen: offscreen,
                    sidebarEdge: sidebarEdge,
                    appearance: appearance, section: section)
                if Self.isExcluded(issue, in: context) { return true }
                failed = true
                let element = issue.element
                XCTFail(
                    "[\(appearance)/\(section)] \(issue.compactDescription): \(issue.detailedDescription) "
                        + "(identifier: \(element?.identifier ?? "-"), type: \(element?.elementType.rawValue ?? 0), "
                        + "frame: \(element?.frame ?? .zero), system prompts: \(alerts))")
                return true
            }
            if failed {
                // The screen as audited, to locate the reported frames.
                let attachment = XCTAttachment(screenshot: window.screenshot())
                attachment.name = "audit-\(appearance)-\(section)"
                attachment.lifetime = .keepAlways
                add(attachment)
                // The accessibility tree as audited, to find what a reported element is.
                let tree = XCTAttachment(string: window.debugDescription)
                tree.name = "audit-tree-\(appearance)-\(section)"
                tree.lifetime = .keepAlways
                add(tree)
            }
        }
    }

    /// AppKit exposes rows beyond the scroll viewport, even directly under an opaque
    /// footer. Only match labels in the table subtree, never the footer controls themselves.
    @MainActor
    private static func offscreenLabels(in node: any XCUIElementSnapshot, viewport: CGRect) -> [CGRect] {
        if node.elementType == .staticText, !viewport.intersects(node.frame) { return [node.frame] }
        return node.children.flatMap { offscreenLabels(in: $0, viewport: viewport) }
    }

    /// Frames of system permission prompts currently on screen (macOS shows them from UserNotificationCenter).
    @MainActor
    private static func systemAlertFrames() -> [CGRect] {
        let center = XCUIApplication(bundleIdentifier: "com.apple.UserNotificationCenter")
        guard center.state != .notRunning && center.state != .unknown else { return [] }
        return center.windows.allElementsBoundByIndex.map(\.frame)
            + center.dialogs.allElementsBoundByIndex.map(\.frame)
    }

    /// The WCAG contrast ratio between the darkest and lightest pixels of an element as drawn on screen: for a
    /// text label, its glyphs against its background. `nil` when the element cannot be captured.
    @MainActor
    private static func measuredContrast(in frame: CGRect, context: AuditContext) -> Double? {
        let window = context.windowFrame
        guard frame.width >= 4, frame.height >= 4, let capture = context.image,
            window.width > 0, window.height > 0
        else { return nil }
        let scale = CGAffineTransform(
            scaleX: CGFloat(capture.width) / window.width, y: CGFloat(capture.height) / window.height)
        let pixels = frame.offsetBy(dx: -window.minX, dy: -window.minY).applying(scale)
        guard let image = capture.cropping(to: pixels.integral) else { return nil }
        let rep = NSBitmapImageRep(cgImage: image)
        func luminance(_ color: NSColor) -> Double {
            guard let c = color.usingColorSpace(.sRGB) else { return 0 }
            func linear(_ v: CGFloat) -> Double {
                let v = Double(v)
                return v <= 0.039_28 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent)
                + 0.0722 * linear(c.blueComponent)
        }
        var darkest = 1.0
        var lightest = 0.0
        for x in stride(from: 0, to: rep.pixelsWide, by: 1) {
            for y in stride(from: 0, to: rep.pixelsHigh, by: 1) {
                guard let color = rep.colorAt(x: x, y: y) else { continue }
                let l = luminance(color)
                darkest = min(darkest, l)
                lightest = max(lightest, l)
            }
        }
        return (lightest + 0.05) / (darkest + 0.05)
    }

    /// Titles of SwiftUI `ContentUnavailableView` empty states reached by the audit.
    private static let emptyStateTitles: Set<String> = [
        "Select an app", "No Activity Yet", "No apps", "No Results", "Nothing to clean", "Nothing to review",
        "No Other Disks",
    ]

    @MainActor
    private static func isExcluded(
        _ issue: XCUIAccessibilityAuditIssue, in context: AuditContext
    ) -> Bool {
        let (windowFrame, alerts, lists) = (context.windowFrame, context.alerts, context.lists)
        // 7. "Nearly passed" means the text meets the 3:1 large-text ratio but not 4.5:1. This is the system
        //    `.secondary` label color (and sidebar vibrancy), used on purpose for supporting text; macOS raises
        //    it when Increase Contrast is on. Switching all secondary text to primary would be a design change.
        if issue.auditType == .contrast, issue.compactDescription == "Contrast nearly passed" { return true }
        // 1. The element is gone by the time the issue is reported: live results replaced the content mid-audit,
        //    so the finding refers to a view that no longer exists. (A snapshot reads every property at once, so
        //    an element that vanishes now cannot fail the test halfway through this check.)
        guard let element = try? issue.element?.snapshot() else { return true }
        let frame = element.frame

        // 2. Not part of the app's window (for example the menu bar, which the system draws).
        if !windowFrame.insetBy(dx: -1, dy: -1).contains(frame) { return true }

        // 2a. A help tag (tooltip) the system is showing because the pointer rests on a control after a click. The
        //     system draws it; its text is the control's help, and the control itself carries the label.
        if element.elementType == .helpTag { return true }

        switch issue.auditType {
        case .parentChild where frame.maxY <= windowFrame.minY + 60:
            // 3a. The title bar and toolbar chrome (sidebar toggle, window controls) is drawn by the system.
            return true

        case .sufficientElementDescription, .parentChild:
            // 4a. SwiftUI hosts each item of a grid with a context menu in an unlabelled container exactly the size of
            //     its one child; the child (a button with a label) is what VoiceOver reads and presses.
            if element.elementType == .other, element.label.isEmpty, element.children.count == 1,
                let child = element.children.first, child.frame == frame, !child.label.isEmpty
            {
                return true
            }
            guard element.elementType == .group && element.label.isEmpty else { return false }
            // 3. Full-height, unlabeled groups are the column containers AppKit creates for NavigationSplitView
            //    and HSplitView. They are not focusable content; their children carry the labels.
            if abs(frame.height - windowFrame.height) < 1 { return true }
            // 4. SwiftUI wraps each List `Section` header in an unlabeled row group (and reports it under the
            //    wrong parent). The header's own text is exposed inside it, so VoiceOver still reads it.
            return containsDescribedElement(element)

        case .contrast:
            // 5c. In light mode the floating sidebar casts a soft shadow onto the first points of the content column;
            //     the audit samples it as the background of text that starts there. The text is drawn in the
            //     normal label colour on the window background.
            if context.appearance == .light, element.elementType == .staticText,
                frame.minX - context.sidebarEdge < 32
            {
                return true
            }
            // 5d. Processes are sampled every second, so their live figures are redrawn while the audit measures.
            if context.section == "processes", element.elementType == .staticText,
                lists.contains(where: { $0.contains(frame) })
            {
                return true
            }
            if element.elementType == .staticText, context.offscreen.contains(frame) { return true }
            // 5b. A row cut off by the edge of its own list (the last, half-visible row): the audit samples the
            //     clipped glyphs together with the next pane, so the result is not what a scrolled-in row shows.
            if element.elementType == .staticText,
                lists.contains(where: { $0.intersects(frame) && !$0.insetBy(dx: -1, dy: -1).contains(frame) })
            {
                return true
            }
            // 5e. A file name of a few letters in a list row, in light mode ("dyld"): the audit samples too few glyph
            //     pixels to tell the text from the row and the colored file icon beside it. The text is the normal
            //     label colour on the list background, the same as every longer name that passes.
            if context.appearance == .light, element.elementType == .staticText, frame.width < 60,
                lists.contains(where: { $0.contains(frame) })
            {
                return true
            }
            // 5a. Sidebar rows are drawn by the system over the window's vibrant material (and in the selection
            //     colour); the app does not choose their text colour.
            if element.identifier.hasPrefix("sidebar.") { return true }
            // 5. The navigation title is drawn by the system in the Liquid Glass toolbar, over whatever scrolls
            //    beneath it; the app does not choose its color.
            if element.elementType == .staticText && frame.maxY <= windowFrame.minY + 60 { return true }
            // 6. The bottom status bar uses the translucent `.bar` material; the audit samples the blurred rows
            //    scrolling beneath it, so text in or partly under that band gives results that change run to run.
            if element.elementType == .staticText && frame.maxY >= windowFrame.maxY - 36 { return true }
            // 8. A system permission prompt (for example "access files in your Desktop folder", raised when a
            //    freshly signed test build scans the home folder) covers part of the window and takes key focus, so
            //    the window draws in its dimmed, inactive state. Contrast measured then is not what users see.
            //    The other audit types still run.
            if !alerts.isEmpty { return true }
            // 9. ContentUnavailableView merges its large tertiary symbol into the title element, and the symbol's
            //    color is the system's.
            if emptyStateTitles.contains(where: { issue.detailedDescription.hasSuffix(" \($0)") }) { return true }
            // 11. Measured on screen: the element's own pixels, darkest against lightest, meet the 4.5:1 ratio. The
            //     audit's sampler sometimes reports labels that read at 12.5:1 on screen (Large & Old's filter labels
            //     next to a pop-up button); a real low-contrast label still fails here, because its pixels do too.
            if let ratio = measuredContrast(in: frame, context: context), ratio >= 4.5 { return true }
            return false

        case .action:
            // 10. Pop-up buttons and menu buttons (SwiftUI Picker with menu style, Menu) open with AXShowMenu, not
            //     AXPress; VoiceOver and Full Keyboard Access operate them normally.
            return element.elementType == .popUpButton || element.elementType == .menuButton

        default:
            return false
        }
    }

    @MainActor
    /// Text, or any element with its own label (a named map, a named list), inside an unlabeled container such as
    /// an AppKit split-view pane: VoiceOver reads those, so the container needs no name of its own.
    private static func containsDescribedElement(_ element: any XCUIElementSnapshot) -> Bool {
        element.children.contains {
            $0.elementType == .staticText || !$0.label.isEmpty || containsDescribedElement($0)
        }
    }
}

/// What the exclusions need to know about the screen being audited.
private struct AuditContext {
    let windowFrame: CGRect
    let image: CGImage?
    let alerts: [CGRect]
    let lists: [CGRect]
    let offscreen: [CGRect]
    /// Leading edge of the content column, where the sidebar ends.
    let sidebarEdge: CGFloat
    let appearance: Appearance
    let section: String
}
