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

    func scan(_ section: AppSection, count: Int, bytes: Int64? = nil, skipped: Int = 0, cancelled: Bool = false) {
        let size = bytes.map { $0.formatted(.byteCount(style: .file, spellsOutZero: false)) }
        var parts = [String(localized: section.title), String(localized: "\(count) items")]
        if let size { parts.append(size) }
        if skipped > 0 { parts.append(String(localized: "\(skipped) items were skipped")) }
        let status: Status = cancelled ? .cancelled : skipped > 0 ? .partial : .success
        show(
            status, cancelled ? "Scan cancelled" : skipped > 0 ? "Scan incomplete" : "Scan complete",
            parts.joined(separator: " · "))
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
        if parts.isEmpty { parts.append(String(localized: "Nothing was changed.")) }
        let status: Status = moved + removed == 0 ? .failure : skipped == 0 ? .success : .partial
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
        let items = session.groups.flatMap(\.candidates)
        scan(
            section, count: items.count, bytes: items.reduce(0) { $0 + $1.reclaimableSize },
            skipped: session.groups.reduce(0) { $0 + $1.skipped.count })
    }

    func scanStorage(_ session: StorageSession, section: AppSection) async {
        await session.scan()
        guard session.phase == .ready, let result = session.snapshot else {
            if session.phase == .failed { show(.failure, "Scan failed", String(localized: section.title)) }
            return
        }
        let total = result.aggregate(at: result.root)
        scan(
            section, count: total?.fileCount ?? 0, bytes: total?.allocated, skipped: result.skipped.count,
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
