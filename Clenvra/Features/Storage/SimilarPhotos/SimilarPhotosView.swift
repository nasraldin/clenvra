import AppKit
import ClenvraKit
import QuickLook
import SwiftUI

/// Storage › Similar Photos: choose folders → scan → review groups (each group's keeper always kept, every other
/// photo pre-selected) → confirm → move the selected photos to the Trash. Clicking a photo compares it with its
/// group's keeper in the details panel.
struct SimilarPhotosView: View {
    @Environment(OperationFeedback.self) private var feedback

    private func scan() async {
        await session.scan()
        feedback.scan(
            .similarPhotos,
            count: Set(session.groups.flatMap(\.photos).map(\.path) + session.lowQualityPhotos.map(\.path)).count,
            bytes: session.markedBytes,
            skipped: session.skipped.sorted { $0.key < $1.key }.map {
                ScanIssue(path: $0.key, reason: String(localized: $0.value.explanation))
            }, cancelled: !session.lastScanWasComplete)
    }
    let session: SimilarPhotosSession

    @State private var isShowingOptions = false
    @State private var isConfirming = false
    @State private var previewURL: URL?
    @State private var focusedPath: String?
    @State private var showsInspector = false
    @State private var searchText = ""

    /// Groups the person closed, remembered across launches (F4).
    private let expansion = ExpandedGroups("similarPhotos")

    var body: some View {
        VStack(spacing: 0) { content }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .pageSearch(text: $searchText, prompt: "Search by File Name", section: .similarPhotos)
            .workspaceToolbar { toolbar }
            .workspaceFooter {
                if hasResults { statusBar }
            }
            .detailsPanel(isPresented: $showsInspector, style: .comparison) {
                SimilarPhotoComparison(session: session, path: focusedPath)
            }
            .workspaceSheet(isPresented: $isConfirming) {
                ConfirmCleanupSheet(paths: session.marked, bytes: session.markedBytes, symbol: "photo") { mode in
                    isConfirming = false
                    Task { feedback.cleanup(await feedback.removing { await session.moveMarkedToTrash(mode: mode) }) }
                }
            }
            .quickLookPreview($previewURL, in: previewURLs)
            .task { await session.loadDefaultRoots() }
    }

    /// Unlike the table pages, the start and progress screens replace the photo list: drawn over it, the list's
    /// photo grid confuses the accessibility tree. The page's toolbar does not depend on the list, so it stays put.
    @ViewBuilder private var content: some View {
        if showsState {
            state
        } else {
            SimilarPhotoGroupsList(
                session: session, focusedPath: $focusedPath, previewURL: $previewURL, showsInspector: $showsInspector,
                isExpanded: { id in expansion.binding(id) { sectionIDs } }, query: AppSearch.normalized(searchText)
            )
            .accessibilityIdentifier("review.results")
        }
    }

    private var showsState: Bool {
        switch session.phase {
        case .idle, .scanning: true
        case .ready: !hasResults
        case .removing: false
        }
    }

    @ViewBuilder private var state: some View {
        switch session.phase {
        case .idle:
            SimilarPhotosStartView(session: session) {
                Task { await scan() }
            }
        case .scanning(let progress):
            SimilarPhotosProgressView(progress: progress) {
                session.cancelScan()
            }
        case .ready, .removing:
            VStack(spacing: 0) {
                ContentUnavailableView {
                    Label {
                        Text("No similar photos found")
                    } icon: {
                        if session.lastScanWasComplete {
                            PageSuccessMark()
                        } else {
                            EmptyPageIcon("stop.circle", color: .secondary)
                        }
                    }
                } description: {
                    if session.lastScanWasComplete {
                        Text("No photos that look alike were found in the folders you chose.")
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
                SimilarPhotosSkippedList(skipped: session.skipped)
                    .padding(16)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("review.results")
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        WorkspaceToolbarGroup {
            ScanButton(
                isScanning: { if case .scanning = session.phase { true } else { false } }(),
                isDisabled: session.phase == .removing || session.roots.isEmpty,
                scan: { Task { await scan() } }, stop: { session.cancelScan() })

            ExpandAllButton(allExpanded: expansion.allBinding(sectionIDs))
                .disabled(!hasResults)

            Menu {
                Button {
                    session.selectSuggested()
                } label: {
                    Text("Select Suggested")
                }
                .help(Text("Select every photo except the one kept in each group, and every blurry or dark photo."))
                .accessibilityIdentifier("similarPhotos.selectSuggested")
                Divider()
                Button {
                    session.clearSelection()
                } label: {
                    Text("Clear Selection")
                }
                .disabled(session.markedCount == 0)
                .accessibilityIdentifier("similarPhotos.clearSelection")
            } label: {
                ToolbarLabel(title: "Choose Photos", symbol: "checklist")
            }
            .help(Text("Select the suggested photos or clear the selection"))
            .disabled(session.phase != .ready || !hasResults)

            Button {
                isShowingOptions.toggle()
            } label: {
                ToolbarLabel(title: "Search Options", symbol: "slider.horizontal.3")
            }
            .disabled(session.phase == .idle)
            // A popover, not an inspector: an inspector here would push the results under the toolbar.
            .popover(isPresented: $isShowingOptions, arrowEdge: .bottom) {
                SimilarPhotosFolders(session: session, inPopover: true)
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

    /// Whether there is anything to review: similar groups or blurry or dark photos.
    private var hasResults: Bool { !session.groups.isEmpty || !session.lowQualityPhotos.isEmpty }

    /// Expansion ids of every section shown, the blurry or dark photos first.
    private var sectionIDs: [String] {
        (session.lowQualityPhotos.isEmpty ? [] : [SimilarPhotoGroupsList.lowQualityID]) + session.groups.map(\.id)
    }

    /// Every photo shown, once, in page order, for Quick Look.
    private var previewURLs: [URL] {
        var seen = Set<String>()
        return (session.lowQualityPhotos + session.groups.flatMap(\.photos)).compactMap { photo in
            seen.insert(photo.path).inserted ? URL(filePath: photo.path) : nil
        }
    }

    private var statusBar: some View {
        let query = AppSearch.normalized(searchText)
        var photos = session.groups.filter { SimilarPhotoGroupsList.matches($0.photos, query) }.flatMap(\.photos)
        if SimilarPhotoGroupsList.matches(session.lowQualityPhotos, query) { photos += session.lowQualityPhotos }
        let keepers = Set(session.groups.map { session.keeper(of: $0) })
        let eligible = Set(photos.map(\.path)).subtracting(keepers)
        return TableSelectionFooter(
            page: "similarPhotos", selected: session.marked, eligible: eligible,
            bytes: session.markedBytes, busy: session.phase != .ready, selectTitle: "Select All Except Kept Photos",
            update: { paths in
                if paths.isEmpty {
                    session.clearSelection()
                } else {
                    session.selectSuggested(matching: paths)
                }
            }, review: { isConfirming = true })
    }
}

/// The folders to search; used on the start screen and in the options popover.
private struct SimilarPhotosFolders: View {
    let session: SimilarPhotosSession

    var inPopover = false

    var body: some View {
        SearchFolderOptions(
            roots: session.roots, addRoot: session.addRoot, removeRoot: session.removeRoot,
            isBusy: isBusy, inPopover: inPopover)
    }

    private var isBusy: Bool {
        switch session.phase {
        case .scanning, .removing: true
        case .idle, .ready: false
        }
    }
}

/// First screen: what will be searched, and the button to start.
private struct SimilarPhotosStartView: View {
    let session: SimilarPhotosSession
    let start: () -> Void

    var body: some View {
        FolderSearchStart(
            section: .similarPhotos,
            explanation: "The best photo in every group is kept; the others are selected for you to review.",
            buttonTitle: "Find Similar Photos", canStart: !session.roots.isEmpty, start: start
        ) {
            SimilarPhotosFolders(session: session)
        }
    }
}

/// Stage-aware scan progress with a Stop button.
private struct SimilarPhotosProgressView: View {
    let progress: SimilarPhotoScanProgress
    let cancel: () -> Void

    var body: some View {
        let fraction =
            progress.phase == .analyzing && progress.imagesFound > 0
            ? Double(progress.imagesAnalyzed) / Double(progress.imagesFound) : nil
        ScanProgressPage(
            title: title, fraction: fraction, symbol: "photo.on.rectangle", stopTitle: "Stop", stop: cancel
        ) {
            detail.foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("review.scanning")
    }

    private var title: Text {
        switch progress.phase {
        case .listing: Text("Looking for photos…")
        case .analyzing: Text("Comparing photos…")
        case .grouping: Text("Grouping similar photos…")
        }
    }

    @ViewBuilder private var detail: some View {
        switch progress.phase {
        case .listing:
            Text("\(progress.filesSeen) files checked · \(progress.imagesFound) photos found")
        case .analyzing, .grouping:
            Text("\(progress.imagesAnalyzed) of \(progress.imagesFound) photos compared")
        }
    }
}
