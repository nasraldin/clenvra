import ClenvraKit
import SwiftUI

/// The storage pages: Space Map, Large & Old Files and Downloads share one scan; Similar Photos has its own.
/// Each is its own sidebar page.
struct StorageView: View {
    @Environment(OperationFeedback.self) private var feedback
    let session: StorageSession
    let similarPhotos: SimilarPhotosSession
    let page: StoragePage
    /// Opens another page, for the links in "What's in System Data".
    let navigate: (AppSection) -> Void

    @State private var isConfirming = false
    @State private var isShowingSystemData = false
    private var showsSimilarPhotos: Bool { page == .similarPhotos }

    private var pageSection: AppSection {
        switch page {
        case .browser: .storage
        case .largeFiles: .largeFiles
        case .clutter: .downloads
        case .similarPhotos: .similarPhotos
        case .otherClutter: .otherClutter
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // The disks belong to Space Map; the cleanup pages show only their own results.
            if page == .browser {
                VolumeBarsView(session: session)
                    .padding(.bottom, WorkspaceLayout.gap)
                Divider()
            }
            if session.isPartial, !scanningStorage, page == .browser || page == .largeFiles {
                partialNotice
                Divider()
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Anchored to the top: if the page is ever taller than the window, it is cut at the bottom, never pushed up
        // under the toolbar.
        .frame(maxHeight: .infinity, alignment: .top)
        .workspaceToolbar { toolbar }
        .workspaceSheet(isPresented: $isConfirming) {
            ConfirmCleanupSheet(paths: session.selection, bytes: session.selectedBytes, symbol: "folder.fill") { mode in
                isConfirming = false
                Task { feedback.cleanup(await feedback.removing { await session.moveSelectionToTrash(mode: mode) }) }
            }
        }
        .task {
            if let list = page.list {
                session.list = list
                session.clutterSource = page.clutterSource
            } else {
                // Nothing selected in a hidden list may be moved to the Trash.
                session.setSelection([])
            }
            await session.refreshVolumes()
        }
    }

    private func scanClutter() async {
        await session.loadClutter()
        let items = session.clutter.filter { $0.source == page.clutterSource }
        feedback.scan(
            pageSection, count: items.count, bytes: items.reduce(0) { $0 + $1.item.allocatedSize },
            skipped: page == .clutter ? session.downloadIssues.map { ScanIssue($0) } : [])
    }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        if showsSimilarPhotos {
            SimilarPhotosView(session: similarPhotos)
        } else {
            scanContent
        }
    }

    @ViewBuilder private var scanContent: some View {
        switch page.list ?? .browser {
        case .clutter:
            ClutterView(session: session, source: page.clutterSource ?? .downloads, review: { isConfirming = true })
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("review.results")
                .accessibilityLabel(Text(pageSection.title))
                .pageState(isShown: session.isLoadingClutter) {
                    ScanProgressPage("Checking files…", symbol: "folder")
                }
                .pageState(isShown: !session.hasLoadedClutter && !session.isLoadingClutter) {
                    ScanPrompt(
                        section: pageSection,
                        description: page == .otherClutter
                            ? "Find screenshots, screen recordings and other files that do not belong to the other tabs."
                            : "List the files in Downloads by kind, age and source, so you can remove what you no longer need."
                    ) {
                        Task { await scanClutter() }
                    }
                }
        case .browser:
            StorageBrowserView(session: session, review: { isConfirming = true })
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("review.results")
                .accessibilityLabel(Text(pageSection.title))
                .disabled(isBusy)
                .pageState(isShown: session.snapshot == nil || scanningStorage) { scanState }
        case .largeFiles:
            LargeFilesView(session: session, review: { isConfirming = true })
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("review.results")
                .accessibilityLabel(Text(pageSection.title))
                .disabled(isBusy)
                .pageState(isShown: session.snapshot == nil || scanningStorage) { scanState }
        }
    }

    @ViewBuilder private var scanState: some View {
        switch session.phase {
        case .scanning(let progress):
            ScanProgressView(progress: progress) { session.cancelScan() }
        case .failed:
            ContentUnavailableView {
                Label {
                    Text("Could not read this location")
                } icon: {
                    EmptyPageIcon("exclamationmark.triangle", color: .orange)
                }
            } description: {
                Text("Check that the disk is connected and that Clenvra has Full Disk Access.")
            } actions: {
                Button {
                    Task { await feedback.scanStorage(session, section: pageSection) }
                } label: {
                    Text("Try Again")
                }
            }
        case .idle, .ready, .deleting:
            ScanPrompt(
                section: pageSection,
                description: page == .largeFiles
                    ? "Find the biggest files you have not opened in a long time."
                    : "See which folders use the most space, and open any folder to look inside."
            ) {
                Task { await feedback.scanStorage(session, section: pageSection) }
            }
        }
    }

    private var partialNotice: some View {
        HStack {
            Label {
                Text("Partial results: the scan was stopped before it finished, so sizes may be too small.")
            } icon: {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            .font(.callout)
            Spacer()
            Button {
                Task { await feedback.scanStorage(session, section: pageSection) }
            } label: {
                Text("Scan Again")
            }
            .disabled(isBusy)
        }
        .workspaceBar()
    }

    // MARK: - Toolbar and status

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if !showsSimilarPhotos { scanToolbar }
    }

    @ToolbarContentBuilder private var scanToolbar: some ToolbarContent {
        if page == .largeFiles {
            WorkspaceToolbarItem {
                ScanTargetMenu(session: session)
            }
        }

        if page == .browser {
            WorkspaceToolbarItem {
                Button {
                    isShowingSystemData.toggle()
                } label: {
                    ToolbarLabel(title: "What's in System Data", symbol: "info.circle")
                }
                .help(Text("What's in System Data"))
                .accessibilityIdentifier("storage.systemDataButton")
                .popover(isPresented: $isShowingSystemData, arrowEdge: .bottom) {
                    SystemDataView(rootVolume: session.volumes.first(where: \.isRoot)) { section in
                        isShowingSystemData = false
                        navigate(section)
                    }
                }
            }
        }

        WorkspaceToolbarGroup {
            ScanButton(
                isScanning: { if case .scanning = session.phase { true } else { false } }(), title: "Rescan",
                isDisabled: isBusy,
                scan: {
                    Task {
                        if page.list == .clutter {
                            await scanClutter()
                        } else {
                            await feedback.scanStorage(session, section: pageSection)
                        }
                    }
                }, stop: { session.cancelScan() })
        }

        ToolbarSpacer(.fixed)

        WorkspaceToolbarItem {
            PrimaryActionButton(isDisabled: isBusy || session.selection.isEmpty) {
                isConfirming = true
            }
        }
    }

    private var scanningStorage: Bool {
        if case .scanning = session.phase { return true }
        return false
    }

    private var isBusy: Bool {
        switch session.phase {
        case .idle, .ready, .failed: session.isLoadingClutter
        case .scanning, .deleting: true
        }
    }

}

/// The storage pages: the scan's three lists, plus Similar Photos. Downloads (`clutter`) and Other (`otherClutter`)
/// share the clutter list; each shows only its own source.
enum StoragePage: Hashable {
    case browser, largeFiles, clutter, similarPhotos, otherClutter

    var list: StorageList? {
        switch self {
        case .browser: .browser
        case .largeFiles: .largeFiles
        case .clutter, .otherClutter: .clutter
        case .similarPhotos: nil
        }
    }

    /// The part of the clutter list the page shows; `nil` on the other pages.
    var clutterSource: ClutterSource? {
        switch self {
        case .clutter: .downloads
        case .otherClutter: .screenshots
        case .browser, .largeFiles, .similarPhotos: nil
        }
    }
}

/// Indeterminate progress with live counters, the folder being read and a Stop button.
private struct ScanProgressView: View {
    let progress: ScanProgress?
    let stop: () -> Void

    var body: some View {
        ScanProgressPage(title: Text("Scanning storage…"), symbol: "internaldrive", stop: stop) {
            if let progress {
                VStack(spacing: 6) {
                    Text(
                        "\(progress.filesScanned) files · \(progress.allocatedBytesSeen.formatted(.byteCount(style: .file))) found"
                    )
                    .font(.headline)
                    PathText(path: progress.currentDirectory).frame(maxWidth: 420)
                }
            }
        }
        .accessibilityIdentifier("storage.scanning")
    }
}

extension StorageView {
    /// Builds the long-lived session for this section from the app's shared services.
    @MainActor
    static func makeSession(environment: AppEnvironment) -> StorageSession {
        let ownership = environment.ownership
        return StorageSession(
            home: environment.home, policy: environment.policy,
            deleter: environment.makeDeleter { ownership.state(of: $0) },
            screenshotsLocation: UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"))
    }
}

struct StorageSelectionFooter: View {
    let session: StorageSession
    let items: [StorageItem]
    let review: () -> Void

    var body: some View {
        if session.list == .clutter ? session.hasLoadedClutter && !session.isLoadingClutter : session.snapshot != nil {
            TableSelectionFooter(
                page: "storage", selected: session.selection,
                eligible: Set(items.filter(\.isSelectable).map(\.path)),
                bytes: session.selectedBytes, busy: session.phase == .deleting,
                update: session.setSelection, review: review)
        }
    }
}
