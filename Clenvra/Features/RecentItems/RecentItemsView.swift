import AppKit
import ClenvraKit
import SwiftUI

/// Recent Items: the Apple menu's lists and Finder's Recent Folders ("Mac"), or each app's File › Open Recent list
/// ("Apps"), in collapsible groups with a checkbox per list. Nothing is chosen automatically.
struct RecentItemsView: View {
    @Environment(OperationFeedback.self) private var feedback
    enum Page { case mac, apps }

    let session: RecentItemsSession
    let page: Page

    @State private var highlighted: Set<RecentRow.ID> = []
    @State private var searchText = ""
    private var query: String { AppSearch.normalized(searchText) }
    @State private var reviewed: Set<String> = []
    /// Bundle identifiers of the apps open now; their lists cannot be cleared.
    @State private var openApps: Set<String> = []
    // The page draws only its own state, copied from the session when a read or a clear finishes. Both tabs share
    // one session; a table that read it directly was still updated while SwiftUI took it down after a tab switch,
    // and macOS 27 aborted ("AGGraphGetAttributeSubgraph").
    @State private var allGroups: [RecentRow] = []
    /// Chosen lists (`RecentList` raw values) or apps (bundle identifiers).
    @State private var checked: Set<String> = []
    @State private var isLoading = true
    @State private var isWorking = false
    private let groups: ExpandedGroups

    init(session: RecentItemsSession, page: Page) {
        self.session = session
        self.page = page
        groups = ExpandedGroups(page == .mac ? "recentItems" : "appRecentItems", opensByDefault: false)
    }

    private var section: AppSection { page == .mac ? .recentItems : .appRecentItems }

    var body: some View {
        VStack(spacing: WorkspaceLayout.gap) {
            if !allGroups.isEmpty {
                SummaryStrip {
                    SummaryMetric("Lists", "list.bullet", allGroups.count)
                    SummaryMetric("Items", "doc.on.doc", allGroups.reduce(0) { $0 + $1.count })
                    SummaryMetric("Selected", "checkmark.circle", clearable.count)
                }
            }
            table(visibleGroups)
                .accessibilityIdentifier("review.results")
                .accessibilityLabel(Text(section.title))
                .pageState(isShown: visibleGroups.isEmpty) { state }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .workspaceFooter {
            if !allGroups.isEmpty {
                let shown = Set(visibleGroups.compactMap { $0.list?.rawValue ?? $0.app })
                TableSelectionFooter(
                    page: section.rawValue, selected: clearable,
                    eligible: shown.subtracting(page == .apps ? openApps : []), bytes: nil,
                    busy: isWorking, actionTitle: "Clear…", symbol: "clock.badge.xmark", showsSize: false,
                    update: { checked = $0 }, review: { reviewed = clearable })
            }
        }
        .pageSearch(text: $searchText, prompt: "Search Recent Items", section: section)
        .workspaceToolbar { toolbar }
        .workspaceSheet(isPresented: Binding(get: { !reviewed.isEmpty }, set: { if !$0 { reviewed = [] } })) {
            let groups = allGroups.filter { reviewed.contains($0.list?.rawValue ?? $0.app ?? "") }
            DeleteReviewSheet(
                title: confirmationTitle, count: groups.count, allowsTrash: page == .apps,
                permanentTitle: page == .apps ? "Delete Permanently" : "Clear",
                ownerIDs: page == .apps ? reviewed : []
            ) {
                ForEach(groups) { group in
                    if group.id != groups.first?.id { Divider() }
                    DeleteReviewRow(title: Text(verbatim: group.title), count: group.count) {
                        PopoverRow.icon("clock")
                    } details: {
                        ForEach(group.children) { row in
                            Text(verbatim: row.title).font(.callout).lineLimit(1)
                        }
                    }
                }
            } options: {
                Text(confirmationMessage).font(.callout).foregroundStyle(.secondary).fixedSize(
                    horizontal: false, vertical: true)
            } confirm: { mode in
                let chosen = reviewed
                reviewed = []
                clear(chosen, mode: mode)
            }
        }
        // Reading the lists is instant and changes nothing.
        .task { await reload() }
        .onReceive(
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)
        ) { _ in
            refreshOpenApps()
        }
        .onReceive(
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)
        ) { _ in
            refreshOpenApps()
        }
    }

    @ViewBuilder private var state: some View {
        if isLoading {
            ScanProgressPage("Reading recent items…", symbol: "clock")
        } else if !query.isEmpty {
            EmptySearchPage(query: query)
        } else {
            VStack(spacing: 10) {
                PageSuccessMark().padding(.bottom, 10)
                Text("Nothing recent")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                if page == .mac {
                    Text("The Apple menu’s Recent Items and Finder’s Recent Folders are empty.")
                } else {
                    Text("No app has a list of recently opened documents.")
                }
            }
            .foregroundStyle(.primary)
            .multilineTextAlignment(.center)
            .padding()
        }
    }

    // MARK: - Table

    private func table(_ visibleGroups: [RecentRow]) -> some View {
        let data = WorkspaceRows(
            visibleGroups, header: { $0 }, expanded: { groups.binding($0.id) { visibleGroups.map(\.id) } },
            children: { $0.children })
        return WorkspaceTable(data, selection: $highlighted) {
            TableColumn(Text("Name")) { row in
                TableNameCell(
                    name: Text(verbatim: row.title), expanded: data.expansion[row.id], check: { checkbox(for: row) }
                ) {
                    RecentNameCell(row: row)
                }
            }
            .width(min: 168, ideal: 168)

            TableColumn(Text("Items")) { row in
                if row.isGroup {
                    HStack(spacing: 8) {
                        Text("\(row.count) items")
                            .foregroundStyle(.secondary)
                        if let app = row.app, openApps.contains(app) {
                            QuitForReview(bundleID: app) { await reload() }
                        }
                    }
                } else if let path = row.path {
                    PathText(path: (path as NSString).deletingLastPathComponent)
                } else if let list = row.list {
                    Text(list.title)
                        .foregroundStyle(.secondary)
                }
            }
            .width(210)
        }
        .contextMenu(forSelectionType: RecentRow.ID.self) { ids in
            contextMenu(for: ids)
        }
        .disabled(isWorking)
    }

    @ViewBuilder private func checkbox(for row: RecentRow) -> some View {
        if row.isGroup, let key = row.list?.rawValue ?? row.app {
            Toggle(
                isOn: Binding(
                    get: { checked.contains(key) },
                    set: { if $0 { checked.insert(key) } else { checked.remove(key) } })
            ) {
                Text("Include \(row.title)")
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(row.app.map(openApps.contains) ?? false)
        }
    }

    @ViewBuilder private func contextMenu(for ids: Set<RecentRow.ID>) -> some View {
        let rows = visibleGroups.flatMap { [$0] + $0.children }.filter { ids.contains($0.id) }
        let paths = rows.compactMap(\.path)
        if !paths.isEmpty {
            FileActionsMenu(paths: paths) {}
        }

    }

    // MARK: - Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        WorkspaceToolbarGroup {
            Button {
                Task { await reload() }
            } label: {
                ToolbarLabel(title: "Refresh", symbol: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .help(Text("Read the recent items again (⌘R)"))
            .disabled(isLoading || isWorking)

            ExpandAllButton(allExpanded: groups.allBinding(visibleGroups.map(\.id)))
                .disabled(visibleGroups.isEmpty)
        }

        ToolbarSpacer(.fixed)

        WorkspaceToolbarItem {
            PrimaryActionButton(
                title: "Clear…", symbol: "clock.badge.xmark",
                help: "Review and clear the selected lists (⌘⌫)",
                isDisabled: isWorking || clearable.isEmpty
            ) {
                reviewed = clearable
            }
        }
    }

    // MARK: - Clearing

    /// The chosen lists that are shown; for apps, those of apps that are closed.
    private var clearable: Set<String> {
        let shown = Set(allGroups.compactMap { $0.list?.rawValue ?? $0.app })
        return checked.intersection(shown).subtracting(page == .apps ? openApps : [])
    }

    private var confirmationTitle: Text {
        page == .mac
            ? Text("Clear \(reviewed.count) lists?")
            : Text("Clear the recent documents of \(reviewed.count) apps?")
    }

    private var confirmationMessage: LocalizedStringResource {
        if page == .apps {
            return "Only recent lists are removed. Your documents stay in place."
        }
        if reviewed.contains(RecentList.finderFolders.rawValue) {
            if LiveRecentListStore.openFinderWindows() > 0 {
                return
                    "The documents and folders stay where they are; only the lists are emptied. To clear Recent Folders, Finder quits and opens again. It reopens its windows, and their folders are listed again: close Finder’s windows first to clear them too."
            }
            return
                "The documents and folders stay where they are; only the lists are emptied. To clear Recent Folders, Finder quits and opens again."
        }
        return "The documents and apps stay where they are; only the lists are emptied, as with Clear Menu."
    }

    private func clear(_ chosen: Set<String>, mode: DeletionMode) {
        refreshOpenApps()
        guard !isWorking, !chosen.isEmpty, chosen == clearable else {
            feedback.show(.failure, "Cleanup failed", String(localized: "The selection changed. Review it again."))
            return
        }
        highlighted = []
        isWorking = true
        Task {
            let message: LocalizedStringResource
            var report: OperationFeedback.Report?
            var status = OperationFeedback.Status.success
            if page == .mac {
                for list in RecentList.allCases { session.setSelected(chosen.contains(list.rawValue), list: list) }
                let includesFinder = chosen.contains(RecentList.finderFolders.rawValue)
                let failed = await feedback.removing("Clearing recent items…") { await session.clearSelectedLists() }
                if !failed.isEmpty { status = failed.count == chosen.count ? .failure : .partial }
                if failed.isEmpty, includesFinder, !session.names(in: .finderFolders).isEmpty {
                    message = "Cleared. Finder reopened its windows, so their folders are listed again."
                } else if failed.isEmpty {
                    message = "The lists are empty now."
                } else {
                    message =
                        "Some lists could not be cleared. Try again, or use Clear Menu in the Apple menu or Finder’s Go menu."
                }
            } else {
                session.setSelectedApps(chosen)
                let summary = await feedback.removing("Clearing recent items…") {
                    await session.clearSelectedApps(mode: mode)
                }
                let kept = summary.problems.count
                if kept > 0 {
                    report = .cleanup(summary)
                    status = summary.movedToTrashCount + summary.removedPermanentlyCount == 0 ? .failure : .partial
                    message = "\(kept) lists were kept, because their app is open or the list changed."
                } else if !session.listServiceRestarted {
                    status = .partial
                    message =
                        "Apps may still show recent items until you log out and back in."
                } else {
                    message =
                        mode == .irreversible
                        ? "The lists are empty now." : "Cleared. The lists are in the Trash, so you can put them back."
                }
            }
            feedback.show(status, section.title, String(localized: message), report: report)
            checked = []
            refreshOpenApps()
            rebuildRows()
            isWorking = false
        }
    }

    private func reload() async {
        refreshOpenApps()
        isLoading = true
        await session.load()
        rebuildRows()
        isLoading = false
    }

    /// Copies the session's lists into the page's rows.
    private func rebuildRows() {
        highlighted = []
        allGroups =
            page == .mac
            ? RecentList.allCases.compactMap { list in
                let names = session.names(in: list)
                return names.isEmpty ? nil : RecentRow(list: list, names: names)
            }
            : session.appLists.map(RecentRow.init(app:))
        checked = checked.intersection(allGroups.compactMap { $0.list?.rawValue ?? $0.app })
    }

    private func refreshOpenApps() {
        let open = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if open != openApps { openApps = open }
    }

    // MARK: - Rows

    private var visibleGroups: [RecentRow] {
        guard !query.isEmpty else { return allGroups }
        return allGroups.compactMap { $0.filtered(by: query) }
    }
}

/// A list (with its entries as children) or one entry.
nonisolated struct RecentRow: Identifiable, Sendable {
    let id: String
    let title: String
    let list: RecentList?
    /// The app whose list this is, for the Apps page.
    let app: String?
    /// A document's recorded path.
    let path: String?
    let isGroup: Bool
    let children: [RecentRow]
    var count: Int { children.count }

    init(list: RecentList, names: [String]) {
        id = "list:" + list.rawValue
        title = String(localized: list.title)
        self.list = list
        app = nil
        path = nil
        isGroup = true
        children = names.enumerated().map { index, name in
            RecentRow(id: "list:\(list.rawValue):\(index):\(name)", title: name, path: nil, list: list)
        }
    }

    init(app list: AppRecentList) {
        id = "app:" + list.bundleIdentifier
        title = Self.appName(list.bundleIdentifier)
        self.list = nil
        app = list.bundleIdentifier
        path = nil
        isGroup = true
        children = list.documents.enumerated().map { index, path in
            RecentRow(
                id: "app:\(list.bundleIdentifier):\(index):\(path)", title: (path as NSString).lastPathComponent,
                path: path,
                list: nil)
        }
    }

    private init(id: String, title: String, path: String?, list: RecentList?) {
        self.id = id
        self.title = title
        self.list = list
        app = nil
        self.path = path
        isGroup = false
        children = []
    }

    private init(copy row: RecentRow, children: [RecentRow]) {
        id = row.id
        title = row.title
        list = row.list
        app = row.app
        path = row.path
        isGroup = row.isGroup
        self.children = children
    }

    /// The group whole when its own name matches, otherwise only the matching entries.
    func filtered(by query: String) -> RecentRow? {
        if AppSearch.matches(query, any: [title, app]) { return self }
        let matching = children.filter { AppSearch.matches(query, any: [$0.title, $0.path]) }
        return matching.isEmpty ? nil : RecentRow(copy: self, children: matching)
    }

    /// The installed app's name, or its bundle identifier when it is not installed.
    static func appName(_ bundleIdentifier: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return bundleIdentifier
        }
        return FileManager.default.displayName(atPath: url.path(percentEncoded: false))
            .replacingOccurrences(of: ".app", with: "")
    }
}

private struct RecentNameCell: View {
    let row: RecentRow

    var body: some View {
        if row.isGroup {
            Label {
                Text(verbatim: row.title)
                    .fontWeight(.semibold)
                    .lineLimit(1)
            } icon: {
                if let app = row.app {
                    Image(nsImage: Self.icon(for: app))
                        .resizable()
                        .frame(width: TableRowLayout.icon, height: TableRowLayout.icon)
                } else if let list = row.list {
                    Image(systemName: list.symbol)
                }
            }
        } else {
            FileNameCell(name: row.title, path: row.path)
        }
    }

    private static func icon(for bundleIdentifier: String) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return IconCache.shared.icon(forFile: url.path(percentEncoded: false))
        }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }
}

extension RecentList {
    nonisolated var title: LocalizedStringResource {
        switch self {
        case .applications: "Recent Applications"
        case .documents: "Recent Documents"
        case .servers: "Recent Servers"
        case .finderFolders: "Finder’s Recent Folders"
        }
    }

    nonisolated var symbol: String {
        switch self {
        case .applications: "square.grid.2x2"
        case .documents: "doc"
        case .servers: "server.rack"
        case .finderFolders: "folder"
        }
    }
}
