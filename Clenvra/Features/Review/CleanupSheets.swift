import AppKit
import ClenvraKit
import SwiftUI

/// Common review and action area. Only the list scrolls, keeping actions in reach.
struct DeleteReviewSheet<Rows: View, Options: View>: View {
    let title: Text
    let count: Int
    var bytes: Int64? = nil
    var identifier = "cleanup"
    var allowsTrash = true
    var allowsPermanent = true
    var permanentTitle: LocalizedStringResource = "Delete Permanently"
    var trashTitle: LocalizedStringResource = "Move to Trash"
    var enabled = true
    var ownerIDs: Set<String> = []
    @State private var openOwners: [String: String] = [:]

    // Apps can start while a review is on screen. The executor also rechecks
    // ownership independently immediately before touching each file.
    private func refreshOwners() {
        var names: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            guard let id = app.bundleIdentifier, ownerIDs.contains(id) else { continue }
            names[id] = app.localizedName ?? id
        }
        openOwners = names
    }
    @ViewBuilder let rows: () -> Rows
    @ViewBuilder let options: () -> Options
    let confirm: (DeletionMode) -> Void
    @State private var listHeight: CGFloat = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    title.font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    HStack(spacing: 6) {
                        Text("\(count) items selected")
                        if let bytes {
                            Text(verbatim: "·")
                            SizeText(bytes: bytes)
                        }
                    }.foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Label("Cancel", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly).font(.title2).foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier(identifier + ".cancel")
            }

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(openOwners.keys.sorted(), id: \.self) { id in
                        HStack {
                            Text("Quit \(openOwners[id] ?? id) first").font(.callout)
                            Spacer()
                            QuitForReview(bundleID: id) { refreshOwners() }
                        }.padding(.vertical, 8)
                        Divider()
                    }
                    rows()
                }
                .padding(.horizontal, 12).workspacePanel()
                .padding(.trailing, listHeight > 276 ? 12 : 0)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    listHeight = $0
                }
            }.workspaceScrolling().frame(height: min(listHeight, 276))
                .scrollBounceBehavior(.basedOnSize)

            options()

            HStack(spacing: 12) {
                if allowsPermanent {
                    Button(role: .destructive) {
                        confirm(.irreversible)
                    } label: {
                        Label {
                            Text(permanentTitle)
                        } icon: {
                            Image(systemName: "trash.slash")
                        }
                        .frame(maxWidth: .infinity)
                    }.tint(.red).accessibilityIdentifier(identifier + ".delete")
                }
                if allowsTrash {
                    Button {
                        confirm(.moveToTrash)
                    } label: {
                        Label {
                            Text(trashTitle)
                        } icon: {
                            Image(systemName: "trash")
                        }.frame(maxWidth: .infinity)
                    }.tint(.blue).accessibilityIdentifier(identifier + ".trash")
                }
            }
            .disabled(!enabled || count == 0 || !openOwners.isEmpty)
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .fontWeight(.medium)
        }
        .padding(22).frame(width: 560)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier + ".confirm")
        .onChange(of: ownerIDs, initial: true) { refreshOwners() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) {
            _ in refreshOwners()
        }
        .onReceive(
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)
        ) { _ in refreshOwners() }
    }
}

struct DeleteReviewRow<Icon: View, Details: View>: View {
    let title: Text
    var count: Int? = nil
    var bytes: Int64? = nil
    var identifier = "cleanup.review"
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let details: () -> Details
    @State private var open = false

    var body: some View {
        Button {
            open.toggle()
        } label: {
            HStack(spacing: 10) {
                icon().frame(width: 28, height: 28).accessibilityHidden(true)
                title.font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                if let count { Text("\(count) items").foregroundStyle(.secondary).fixedSize() }
                if let bytes { SizeText(bytes: bytes).frame(minWidth: 72, alignment: .trailing).fixedSize() }
                Image(systemName: open ? "chevron.up" : "chevron.down")
                    .font(.caption.bold()).foregroundStyle(.secondary)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(identifier)
        if open {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                details()
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 12)
        }
    }
}

struct ConfirmCleanupSheet: View {
    let paths: Set<String>
    let bytes: Int64
    var symbol = "folder.fill"
    var title = Text("Delete selected items?")
    var ownerIDs: Set<String> = []
    let confirm: (DeletionMode) -> Void

    var body: some View {
        let groups = Dictionary(grouping: paths.sorted()) { ($0 as NSString).deletingLastPathComponent }
        let folders = groups.keys.sorted()
        DeleteReviewSheet(
            title: title, count: paths.count, bytes: bytes, ownerIDs: ownerIDs
        ) {
            ForEach(folders, id: \.self) { folder in
                let files = groups[folder] ?? []
                if folder != folders.first { Divider() }
                DeleteReviewRow(
                    title: Text(
                        verbatim: files.count == 1
                            ? (files[0] as NSString).lastPathComponent : (folder as NSString).lastPathComponent),
                    count: files.count > 1 ? files.count : nil
                ) {
                    PopoverRow.icon(symbol)
                } details: {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(files, id: \.self) { PathText(path: $0).font(.callout).foregroundStyle(.secondary) }
                    }
                }
            }
        } options: {
        } confirm: {
            confirm($0)
        }
    }
}

/// What happened, including every skipped item with a plain reason.
struct CleanupResultSheet: View {
    let summary: CleanupSummary
    let isPreview: Bool

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isPreview {
                WorkspaceSheetHeading(
                    title: Text("Preview: \(summary.wouldRemoveCount) items can be removed"), symbol: "eye")
                if !summary.previewCommands.isEmpty {
                    ScrollView {
                        Text(verbatim: summary.previewCommands.joined(separator: "\n")).font(.callout.monospaced())
                    }.frame(maxHeight: 115)
                }
                Text("Nothing was changed.")
                    .foregroundStyle(.secondary)
            } else {
                if summary.movedToTrashCount > 0 {
                    WorkspaceSheetHeading(
                        title: Text("Moved \(summary.movedToTrashCount) items to the Trash"), symbol: "trash")
                } else if summary.removedPermanentlyCount == 0 && !summary.commands.isEmpty {
                    WorkspaceSheetHeading(title: Text("Developer Tools"), symbol: "terminal")
                } else if summary.removedPermanentlyCount == 0 {
                    WorkspaceSheetHeading(title: Text("Nothing was changed."), symbol: "info.circle")
                }
                if summary.removedPermanentlyCount > 0 {
                    let label = Text("\(summary.removedPermanentlyCount) permanently deleted")
                    if summary.movedToTrashCount == 0 {
                        WorkspaceSheetHeading(title: label, symbol: "trash.slash")
                    } else {
                        label.font(.headline)
                    }
                }
                if summary.movedToTrashCount > 0 {
                    // Items in the Trash still use the disk until the Trash is emptied (field issue F2).
                    Text(
                        "About \(summary.trashedBytes.formatted(.byteCount(style: .file))) is now in the Trash. Empty the Trash to free that space; until then you can put items back."
                    )
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                } else if summary.removedPermanentlyCount > 0 {
                    Text("Freed about \(summary.freedBytes.formatted(.byteCount(style: .file))).")
                }
            }

            if !summary.commands.isEmpty {
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(summary.commands.indices, id: \.self) { index in
                            let run = summary.commands[index]
                            Label(
                                run.command,
                                systemImage: run.succeeded ? "checkmark.circle" : "exclamationmark.triangle"
                            )
                            .foregroundStyle(run.succeeded ? Color.green : Color.orange)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 115)
            }
            if !summary.problems.isEmpty {
                Text("\(summary.problems.count) items were skipped")
                    .font(.headline)
                List(summary.problems, id: \.path) { problem in
                    CleanupProblemRow(problem: problem)
                }.workspaceScrolling(.native)
                    .frame(minHeight: 120, maxHeight: 260)
            }

            HStack {
                if !isPreview, summary.movedToTrashCount > 0 {
                    Button {
                        NSWorkspace.shared.open(
                            URL(filePath: NSHomeDirectory() + "/.Trash", directoryHint: .isDirectory))
                    } label: {
                        Text("Open Trash")
                    }
                    .help(Text("Show the Trash in Finder, where you can empty it"))
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("Done")
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}

struct CleanupProblemRow: View {
    let problem: CleanupSummary.Problem

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(problem.reason.explanation)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: problem.path)
                .font(.callout).foregroundStyle(Color.supportingText)
                .environment(\.layoutDirection, .leftToRight)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textSelection(.enabled)
        .padding(.vertical, 5)
    }
}

extension ActivityRecord.Outcome {
    /// Plain-language reason shown next to a skipped or failed item.
    var explanation: LocalizedStringResource {
        switch self {
        case .skipped(let refusal): refusal.explanation
        case .failed(EACCES), .failed(EPERM): "macOS denied permission to remove this item."
        case .failed(let code): "macOS reported an error (\(Int(code)))."
        case .anomaly: "The item in the Trash was not the one checked, so the cleanup was stopped."
        case .notAttempted: "Left in place because an earlier step did not finish."
        case .intent, .movedToTrash, .removedPermanently, .wouldDelete, .restored: "Done."
        }
    }
}

extension SafetyRefusal {
    var explanation: LocalizedStringResource {
        switch self {
        case .invalidPath, .isVolumeRoot, .outsideRoot: "This location is not allowed."
        case .pathChanged: "A folder on the way to this item changed."
        case .notFound: "It no longer exists."
        case .permissionDenied: "macOS did not allow access."
        case .protected(.secret), .containsProtectedItem(.secret):
            "Kept because a file or folder name indicates a possible key, certificate or credential."
        case .protected(.excluded): "Kept because it is in your exclusions."
        case .protected(.system), .protected(.homeRoot): "Kept because this is a system or home folder."
        case .protected(.userData), .containsProtectedItem(.userData): "Kept to protect personal data."
        case .protected(.custom): "Kept because this app or location is protected."
        case .protected(.invalid): "This location is not allowed."
        case .containsProtectedItem: "It is protected or contains protected items."
        case .changedSinceScan: "It changed after you reviewed it."
        case .differentVolume: "It is on another disk."
        case .flagged: "It is locked or protected by macOS."
        case .inUse: "The app that uses it is open."
        case .programStillInstalled: "Its program is still installed, so it is not left over."
        case .ioError(let code): "macOS reported an error (\(Int(code)))."
        }
    }
}
