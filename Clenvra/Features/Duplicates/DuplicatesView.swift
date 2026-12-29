import ClenvraKit
import QuickLook
import SwiftUI

/// Choose folders → scan → review groups (one copy always kept) → confirm → move extra copies to the Trash.
struct DuplicatesView: View {
    @Environment(OperationFeedback.self) private var feedback

    private func scan() async {
        await session.scan()
        feedback.scan(
            .duplicates, count: session.groups.reduce(0) { $0 + $1.files.count }, bytes: session.markedBytes,
            skipped: session.skipped.sorted { $0.key < $1.key }.map {
                ScanIssue(SkippedPath(path: $0.key, reason: .error($0.value)))
            }, cancelled: !session.lastScanWasComplete)
    }
    @State private var session: DuplicatesSession
    @State private var isShowingOptions = false
    @State private var isConfirming = false
    @State private var previewURL: URL?
    @State private var highlighted: Set<DuplicateRow.ID> = []
    @State private var showsInspector = false
    @State private var query = ""

    init(session: DuplicatesSession) {
        _session = State(initialValue: session)
    }

    var body: some View {
        VStack(spacing: 0) { content }
            .accessibilityElement(children: .contain)
            .pageSearch(text: $query, prompt: "Search by Name or Location", section: .duplicates)
            .workspaceToolbar { toolbar }
            .workspaceFooter {
                if !session.groups.isEmpty {
                    let filter = AppSearch.normalized(query)
                    let eligible = session.groups.flatMap { group in
                        let kept = group.files.filter { !session.marked.contains($0.path) }
                        return group.files.filter {
                            (kept.count > 1 || session.marked.contains($0.path))
                                && (filter.isEmpty || $0.path.localizedStandardContains(filter))
                        }.map(\.path)
                    }
                    TableSelectionFooter(
                        page: "duplicates", selected: session.marked, eligible: Set(eligible),
                        bytes: session.markedBytes, busy: session.phase != .ready,
                        selectTitle: "Select All Except One Copy",
                        update: { paths in
                            if paths.isEmpty { session.unmarkAll() } else { session.markCopies(in: paths) }
                        }, review: { isConfirming = true })
                }
            }
            .detailsPanel(isPresented: $showsInspector) {
                DuplicateInspector(session: session, highlighted: highlighted)
            }
            .workspaceSheet(isPresented: $isConfirming) {
                ConfirmCleanupSheet(paths: session.marked, bytes: session.markedBytes, symbol: "doc.on.doc") { mode in
                    isConfirming = false
                    Task { feedback.cleanup(await feedback.removing { await session.moveMarkedToTrash(mode: mode) }) }
                }
            }
            .quickLookPreview($previewURL)
            .task { await session.loadDefaultRoots() }
    }

    private var content: some View {
        DuplicateGroupsList(
            session: session, previewURL: $previewURL, highlighted: $highlighted,
            showsInspector: $showsInspector, query: AppSearch.normalized(query)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review.results")
        .accessibilityLabel(Text(AppSection.duplicates.title))
        .pageState(isShown: showsState) { state }
    }

    private var showsState: Bool {
        switch session.phase {
        case .idle, .scanning: true
        case .ready: session.groups.isEmpty
        case .removing: false
        }
    }

    @ViewBuilder private var state: some View {
        switch session.phase {
        case .idle:
            DuplicatesStartView(session: session) {
                Task { await scan() }
            }
        case .scanning(let progress):
            DuplicatesProgressView(progress: progress) {
                session.cancelScan()
            }
        case .ready, .removing:
            ContentUnavailableView {
                Label {
                    Text("No duplicates found")
                } icon: {
                    if session.lastScanWasComplete {
                        PageSuccessMark()
                    } else {
                        EmptyPageIcon("stop.circle", color: .secondary)
                    }
                }
            } description: {
                if session.lastScanWasComplete {
                    Text("No identical files were found in the folders you chose.")
                } else {
                    Text("The scan was stopped before it finished.")
                }
            } actions: {
                Button {
                    isShowingOptions = true
                } label: {
                    Text("Search Options")
                }
            }
            .accessibilityIdentifier("review.results")
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        WorkspaceToolbarGroup {
            ScanButton(
                isScanning: { if case .scanning = session.phase { true } else { false } }(),
                isDisabled: session.phase == .removing || session.roots.isEmpty,
                scan: { Task { await scan() } }, stop: { session.cancelScan() })

            Menu {
                Button {
                    session.keepNewest()
                } label: {
                    Text("Keep Newest in Each Group")
                }
                Button {
                    session.keepOldest()
                } label: {
                    Text("Keep Oldest in Each Group")
                }
                Menu {
                    ForEach(session.scannedRoots, id: \.self) { root in
                        Button {
                            session.keepCopies(inFolder: root)
                        } label: {
                            Text(verbatim: root)
                        }
                    }
                } label: {
                    Text("Keep Copies in Folder")
                }
                Divider()
                Button {
                    session.unmarkAll()
                } label: {
                    Text("Unmark All")
                }
            } label: {
                ToolbarLabel(title: "Choose Copies", symbol: "checklist")
            }
            .disabled(session.phase != .ready || session.groups.isEmpty)

            Button {
                isShowingOptions.toggle()
            } label: {
                ToolbarLabel(title: "Search Options", symbol: "slider.horizontal.3")
            }
            .help(Text("Choose the folders to search and the smallest file size"))
            .disabled(session.phase == .idle)
            .popover(isPresented: $isShowingOptions, arrowEdge: .bottom) {
                DuplicatesSearchOptions(session: session, inPopover: true)
            }
        }

        ToolbarSpacer(.fixed)

        WorkspaceToolbarItem {
            PrimaryActionButton(
                help: "Review selected items (⌘⌫)",
                isDisabled: session.phase != .ready || session.markedCount == 0
            ) {
                isConfirming = true
            }
        }

        WorkspaceToolbarItem {
            InspectorToggle(isPresented: $showsInspector)
        }
    }
}

/// First screen: what will be searched, and the button to start.
private struct DuplicatesStartView: View {
    let session: DuplicatesSession
    let start: () -> Void

    var body: some View {
        FolderSearchStart(
            section: .duplicates, explanation: "One copy of every file is always kept.",
            buttonTitle: "Find Duplicates", canStart: !session.roots.isEmpty, start: start
        ) {
            DuplicatesSearchOptions(session: session)
        }
    }
}

/// Phase-aware scan progress with a Stop button.
private struct DuplicatesProgressView: View {
    let progress: DuplicateScanProgress
    let cancel: () -> Void

    var body: some View {
        ScanProgressPage(title: title, symbol: "doc.on.doc", stopTitle: "Stop", stop: cancel) {
            detail.foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("duplicates.progress")
    }

    private var title: Text {
        switch progress.phase {
        case .listing: Text("Looking for files…")
        case .grouping: Text("Comparing file sizes…")
        case .hashing: Text("Reading possible duplicates…")
        case .verifying: Text("Verifying identical files…")
        }
    }

    @ViewBuilder private var detail: some View {
        switch progress.phase {
        case .listing, .grouping:
            Text("\(progress.filesSeen) files found")
        case .hashing, .verifying:
            Text(
                "\(progress.candidateFiles) files to compare · \(progress.bytesHashed.formatted(.byteCount(style: .file))) read"
            )
        }
    }
}
