import AppKit
import ClenvraKit
import SwiftUI

/// Each window owns its own notifications, including work that outlives the initiating page.
@MainActor @Observable
final class OperationFeedback {
    enum Status {
        case success, partial, failure, cancelled

        var displayDuration: Duration {
            switch self {
            case .success, .cancelled: .seconds(4)
            case .partial, .failure: .seconds(8)
            }
        }
    }

    enum Report {
        case scan(AppSection, [ScanIssue])
        case cleanup(CleanupSummary)
        case tool(ToolStorageSession.Run)
        case tools([ToolStorageSession.Run])
        case applications(AppsSession.BatchUninstallResult, permanent: Bool)
        case homebrew(CommandResult, [String])
    }

    struct Notice: Identifiable {
        let id = UUID()
        let status: Status
        let title: LocalizedStringResource
        let detail: String
        let report: Report?
        let settingsURL: URL?
    }

    private(set) var notices: [Notice] = []
    var details: Notice?

    /// Keep the progress page visible through the session's follow-up scan.
    private(set) var removalTitle: LocalizedStringResource?

    func removing<T>(_ title: LocalizedStringResource = "Removing selected items…", _ work: () async -> T) async -> T {
        removalTitle = title
        defer { removalTitle = nil }
        return await work()
    }

    func show(
        _ status: Status, _ title: LocalizedStringResource, _ detail: String, report: Report? = nil,
        settingsURL: URL? = nil
    ) {
        // A new result supersedes transient progress feedback. Keep unresolved problems available.
        notices.removeAll {
            $0.status == .success || $0.status == .cancelled || ($0.status == .partial && $0.report == nil)
        }
        notices.insert(
            Notice(status: status, title: title, detail: detail, report: report, settingsURL: settingsURL), at: 0)
    }

    func dismiss(_ notice: Notice) {
        notices.removeAll { $0.id == notice.id }
    }

    func openSkipped(_ section: AppSection, issues: [ScanIssue]) {
        clearScanNotice(section)
        details = Notice(
            status: .partial, title: "Scan incomplete", detail: String(localized: section.title),
            report: .scan(section, issues), settingsURL: nil)
    }

    private func clearScanNotice(_ section: AppSection) {
        notices.removeAll {
            if case .scan(let previous, _) = $0.report { return previous == section }
            return false
        }
    }

    func scan(
        _ section: AppSection, count: Int, bytes: Int64? = nil, skipped issues: [ScanIssue] = [],
        cancelled: Bool = false
    ) {
        clearScanNotice(section)
        let skipped = issues.count
        let size = bytes.map { $0.formatted(.byteCount(style: .file, spellsOutZero: false)) }
        var parts = [String(localized: section.title), String(localized: "\(count) items")]
        if let size { parts.append(size) }
        if skipped > 0 { parts.append(String(localized: "\(skipped) items were skipped")) }
        let status: Status = cancelled ? .cancelled : skipped > 0 ? .partial : .success
        show(
            status, cancelled ? "Scan cancelled" : skipped > 0 ? "Scan incomplete" : "Scan complete",
            parts.joined(separator: " · "), report: issues.isEmpty ? nil : .scan(section, issues))
    }

    func cleanup(_ summary: CleanupSummary) {
        let moved = summary.movedToTrashCount
        let removed = summary.removedPermanentlyCount
        let skipped = summary.problems.count
        let size = summary.freedBytes.formatted(.byteCount(style: .file, spellsOutZero: false))
        var parts: [String] = []
        if moved > 0 { parts.append(String(localized: "Moved \(moved) items to the Trash")) }
        if removed > 0 { parts.append(String(localized: "\(removed) permanently deleted")) }
        if moved + removed > 0 { parts.append(size) }
        if skipped > 0 { parts.append(String(localized: "\(skipped) items were skipped")) }
        let completed = summary.commands.filter(\.succeeded).count
        if !summary.commands.isEmpty {
            parts.append(String(localized: "\(completed) of \(summary.commands.count) tools finished"))
        }
        if parts.isEmpty { parts.append(String(localized: "Nothing was changed.")) }
        let status: Status =
            moved + removed + completed == 0
            ? .failure : skipped == 0 && completed == summary.commands.count ? .success : .partial
        show(
            status,
            status == .success ? "Cleanup complete" : status == .failure ? "Cleanup failed" : "Cleanup incomplete",
            parts.joined(separator: " · "), report: .cleanup(summary))
    }

    func tools(_ runs: [ToolStorageSession.Run], batch: Bool) {
        guard let first = runs.first else {
            show(.failure, "Cleanup failed", String(localized: AppSection.developerTools.title))
            return
        }
        let succeeded = runs.filter(\.succeeded).count
        let status: Status = succeeded == runs.count ? .success : succeeded == 0 ? .failure : .partial
        show(
            status,
            status == .success ? "Cleanup complete" : status == .partial ? "Cleanup incomplete" : "Cleanup failed",
            batch ? String(localized: "\(succeeded) of \(runs.count) tools finished") : String(localized: first.tool),
            report: batch ? .tools(runs) : .tool(first))
    }

    func applications(_ result: AppsSession.BatchUninstallResult, permanent: Bool) {
        let failed = result.removed.isEmpty || !result.skipped.isEmpty || !result.summary.problems.isEmpty
        let status: Status = !failed ? .success : result.removed.isEmpty ? .failure : .partial
        show(
            status,
            status == .success ? "Cleanup complete" : status == .partial ? "Cleanup incomplete" : "Cleanup failed",
            String(localized: "Removed \(result.removed.count) apps") + " · "
                + result.summary.freedBytes.formatted(.byteCount(style: .file, spellsOutZero: false)),
            report: .applications(result, permanent: permanent))
    }

    func appUnavailable() {
        show(
            .failure, "Nothing was removed",
            String(localized: "The app is open, or it changed after you reviewed it. Quit it and try again."))
    }

    func scanRules(_ session: CleanupSession, section: AppSection) async {
        guard session.phase == .ready || session.phase == .idle else { return }
        await session.scan()
        let items = session.reviewGroups.flatMap(\.candidates)
        scan(
            section, count: items.count + session.commands.count,
            bytes: items.reduce(0) { $0 + $1.reclaimableSize } + session.commands.reduce(0) { $0 + ($1.size ?? 0) },
            skipped: ScanIssue.rules(session.groups))
    }

    func scanStorage(_ session: StorageSession, section: AppSection) async {
        await session.scan()
        guard session.phase == .ready, let result = session.snapshot else {
            if session.phase == .failed { show(.failure, "Scan failed", String(localized: section.title)) }
            return
        }
        let total = result.aggregate(at: result.root)
        scan(
            section, count: total?.fileCount ?? 0, bytes: total?.allocated,
            skipped: result.skipped.map { ScanIssue($0) },
            cancelled: !result.isComplete)
    }
}

struct OperationBanner: View {
    let feedback: OperationFeedback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredNoticeID: UUID?

    var body: some View {
        if let notice = feedback.notices.first {
            HStack(spacing: 14) {
                statusIcon(notice.status)
                    .font(.system(size: 30, weight: .medium))
                    .symbolRenderingMode(.palette)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(notice.title).font(.headline)
                    Text(verbatim: notice.detail).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if let url = notice.settingsURL {
                    Link("Open Privacy Settings", destination: url)
                }
                if notice.report != nil {
                    Button("Details") {
                        feedback.details = notice
                        feedback.dismiss(notice)
                    }.buttonStyle(.borderless).accessibilityIdentifier("operation.details")
                }
                Button {
                    feedback.dismiss(notice)
                } label: {
                    Label("Dismiss", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly).font(.title3).foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("operation.dismiss")
            }
            .padding(16)
            .frame(maxWidth: 560)
            .background(.regularMaterial, in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16).strokeBorder(.separator.opacity(0.55))
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
            .padding(16)
            .onHover { inside in
                if inside {
                    hoveredNoticeID = notice.id
                } else if hoveredNoticeID == notice.id {
                    hoveredNoticeID = nil
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("operation.notice")
            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            .task(id: notice.id) {
                AccessibilityNotification.Announcement(String(localized: notice.title) + ". " + notice.detail).post()
            }
            .task(id: hoveredNoticeID == notice.id) {
                guard hoveredNoticeID != notice.id else { return }
                do { try await Task.sleep(for: notice.status.displayDuration) } catch { return }
                guard !Task.isCancelled, feedback.notices.first?.id == notice.id else { return }
                feedback.dismiss(notice)
            }
            .id(notice.id)
        }
    }

    @ViewBuilder private func statusIcon(_ status: OperationFeedback.Status) -> some View {
        switch status {
        case .success: Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, .green)
        case .failure: Image(systemName: "xmark.circle.fill").foregroundStyle(.white, .red)
        case .partial: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.white, .orange)
        case .cancelled: Image(systemName: "stop.circle.fill").foregroundStyle(.secondary)
        }
    }
}

/// One record per skipped location, including repeated paths from different scan rules.
struct ScanIssue {
    let source: String?
    let path: String?
    let reason: String

    init(source: String? = nil, path: String? = nil, reason: String) {
        self.source = source
        self.path = path
        self.reason = reason
    }

    init(_ skipped: SkippedPath, source: String? = nil) {
        self.source = source
        path = skipped.path
        reason =
            switch skipped.reason {
            case .permissionDenied: String(localized: "macOS denied read access.")
            case .mountPoint: String(localized: "This folder is on another volume.")
            case .excluded: String(localized: "Excluded from this scan.")
            case .changedDuringScan: String(localized: "This item changed during the scan.")
            case .unreadableEntries(let count): String(localized: "Unreadable entries in this folder: \(count)")
            case .error(let code):
                NSError(domain: NSPOSIXErrorDomain, code: Int(code)).localizedDescription + " (\(code))"
            }
    }

    static func rules(_ groups: [CleanupSession.Group]) -> [Self] {
        groups.flatMap { group in
            group.skipped.map { ScanIssue($0, source: String(localized: group.category.title)) }
        }
    }
}

struct ScanIssuesSheet: View {
    let section: AppSection
    let issues: [ScanIssue]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WorkspaceSheetHeading(
                title: Text("\(issues.count) items were skipped"), symbol: "exclamationmark.triangle", tint: .orange)
            Text(section.title).font(.headline)
            List(issues.indices, id: \.self) { index in
                let issue = issues[index]
                VStack(alignment: .leading, spacing: 5) {
                    if let source = issue.source { Text(verbatim: source).font(.headline) }
                    Text(verbatim: issue.reason)
                    if let path = issue.path {
                        Text(verbatim: path).font(.callout).foregroundStyle(Color.supportingText)
                            .environment(\.layoutDirection, .leftToRight)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .textSelection(.enabled)
                .padding(.vertical, 6)
            }
            .workspaceScrolling(.native)
            .frame(height: 320)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 580)
    }
}
