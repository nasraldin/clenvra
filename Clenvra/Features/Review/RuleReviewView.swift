import AppKit
import ClenvraKit
import SwiftUI

/// The review page for rule-based cleanup (System Junk, Developer Junk): scan on request, a table of collapsible
/// categories with a checkbox per item, details in the inspector, and one prominent Move to Trash action.
///
/// Highlighting a row (click, arrows) shows its details; the checkbox decides what is cleaned, as in Finder lists
/// with checkboxes. Nothing scans until the person asks.
struct RuleReviewView<MoreActions: View>: View {
    @Environment(\.narrowTable) private var narrowTable
    @Environment(OperationFeedback.self) private var feedback
    let section: AppSection
    let session: CleanupSession
    /// What this page looks for, shown before the first scan.
    let introduction: LocalizedStringResource
    /// Adds a folder to the exclusions (Settings › Exclusions); nil hides the command.
    var exclude: ((String) -> Void)?
    /// Extra commands in the toolbar's More menu.
    @ViewBuilder var moreActions: MoreActions

    @State private var highlighted: Set<ReviewRow.ID> = []
    @State private var sortOrder = [KeyPathComparator(\ReviewRow.size, order: .reverse)]
    @State private var searchText = ""
    private var query: String { AppSearch.normalized(searchText) }
    @State private var showsUnavailable = false
    @State private var showsInspector = false
    @State private var isConfirming = false
    @State private var shownSummary: ShownSummary?
    /// Categories the person closed, remembered per page across launches.
    private let groups: ExpandedGroups

    init(
        section: AppSection, session: CleanupSession, introduction: LocalizedStringResource,
        exclude: ((String) -> Void)? = nil, @ViewBuilder moreActions: () -> MoreActions
    ) {
        self.section = section
        self.session = session
        self.introduction = introduction
        self.exclude = exclude
        self.moreActions = moreActions()
        groups = ExpandedGroups(section.rawValue, opensByDefault: section != .smartClean)
    }

    var body: some View {
        VStack(spacing: 8) {
            if section == .smartClean {
                if session.phase == .ready {
                    let count = session.unavailableGroups.reduce(0) { $0 + $1.candidates.count }
                    if count > 0 {
                        HStack {
                            if showsUnavailable {
                                Text("Unavailable items are excluded from cleanup.").foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                showsUnavailable.toggle()
                                highlighted.removeAll()
                                searchText = ""
                            } label: {
                                if showsUnavailable {
                                    Text("Back to Cleanup")
                                } else {
                                    Text("View Unavailable Items (\(count))")
                                }
                            }
                            .accessibilityIdentifier("smartClean.unavailable")
                        }
                    }
                }
            }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: session.lastScanned) { showsUnavailable = false }
        .workspaceFooter {
            if !showsUnavailable && !session.reviewGroups.isEmpty && !isScanning { statusBar }
        }
        .pageSearch(text: $searchText, prompt: "Search by Name or Location", section: section)
        .workspaceToolbar { toolbar }
        .animation(nil, value: showsInspector)
        .detailsPanel(isPresented: $showsInspector) {
            ReviewInspector(candidates: highlightedCandidates, session: session)
        }
        .workspaceSheet(isPresented: $isConfirming) {
            RuleDeleteReview(session: session, smartClean: section == .smartClean) { mode in
                isConfirming = false
                Task { feedback.cleanup(await feedback.removing { await session.clean(mode: mode) }) }
            }
        }
        .workspaceSheet(item: $shownSummary) { shown in
            CleanupResultSheet(summary: shown.summary, isPreview: shown.isPreview)
        }
    }

    // MARK: - Content

    private var content: some View {
        VStack(spacing: 8) {
            if !isBusy && !session.helperAvailable
                && visibleGroups.contains(where: {
                    $0.candidates.contains(where: session.requiresHelper)
                })
            {
                HStack {
                    Label("System caches and logs require Clenvra’s helper.", systemImage: "lock.shield")
                    Spacer()
                    HelperSetupButton()
                }.font(.callout).padding(.horizontal, 8)
            }
            table
        }
        .accessibilityIdentifier("review.results")
        .accessibilityLabel(Text(section.title))
        .pageState(isShown: showsState) { state }
    }

    /// Before the first scan, while the first results come in, and when nothing is listed.
    private var showsState: Bool {
        isScanning || session.lastScanned == nil || visibleGroups.isEmpty
    }

    @ViewBuilder private var state: some View {
        if session.lastScanned == nil && !isScanning {
            ScanPrompt(section: section, description: introduction) {
                Task { await feedback.scanRules(session, section: section) }
            }
        } else if case .scanning(let completed, let total) = session.phase {
            ScanProgressPage(
                title: Text("Scanning \(Text(section.title))…"),
                fraction: total > 0 ? Double(completed) / Double(total) : nil, symbol: section.symbol
            ) {
                Text("\(completed) of \(total) locations").foregroundStyle(Color.supportingText)
            }
            .accessibilityIdentifier("review.scanning")
        } else if query.isEmpty && session.groups.contains(where: { !$0.skipped.isEmpty }) {
            ContentUnavailableView {
                Label("Scan incomplete", systemImage: "exclamationmark.triangle")
            } actions: {
                Button("Details") { feedback.openSkipped(section, issues: ScanIssue.rules(session.groups)) }
            }
            .accessibilityIdentifier("review.results")
        } else if query.isEmpty && !session.unavailableGroups.isEmpty {
            ContentUnavailableView {
                Label("No files ready to clean", systemImage: "checkmark.circle")
            } description: {
                Text("Review unavailable items to see why they were kept. Quit open apps and rescan to check again.")
            }
            .accessibilityIdentifier("review.results")
        } else if query.isEmpty {
            ContentUnavailableView {
                Label {
                    Text("Nothing to clean")
                } icon: {
                    PageSuccessMark()
                }
            } description: {
                Text("No items were found in this section on this Mac.").foregroundStyle(Color.supportingText)
            }
            .accessibilityIdentifier("review.results")
        } else {
            EmptySearchPage(query: query)
                .accessibilityIdentifier("review.results")
        }
    }

    private var table: some View {
        GeometryReader { bounds in
            table(compact: bounds.size.width < 690)
        }
    }

    private func table(compact: Bool) -> some View {
        let data = WorkspaceRows(
            visibleGroups, header: { ReviewRow(group: $0) }, expanded: { expandedBinding($0.category) },
            children: { sortedRows(of: $0) })
        return WorkspaceTable(data, selection: $highlighted, sortOrder: $sortOrder) {
            TableColumn(Text("Name"), value: \.name) { row in
                TableNameCell(
                    name: Text(row.category.title), expanded: data.expansion[row.id], check: { checkbox(for: row) }
                ) {
                    ReviewNameCell(row: row)
                }
            }
            .width(min: 146, ideal: 146)

            TableColumn(Text("Size"), value: \.size) { row in
                SizeText(bytes: row.size)
                    .fontWeight(row.candidate == nil ? .semibold : .regular)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(compact ? 72 : 88)

            TableColumn(Text("Status")) { row in
                if row.command != nil {
                    Text("Safe").foregroundStyle(.secondary)
                } else if let candidate = row.candidate {
                    if candidate.status == .inUse, let id = candidate.ownerBundleID {
                        QuitForReview(bundleID: id, compact: true) {
                            guard !isBusy else { return }
                            await feedback.scanRules(session, section: section)
                        }.disabled(isBusy)
                    } else {
                        StatusBadge(
                            candidate: candidate,
                            needsHelper: session.requiresHelper(candidate) && !session.helperAvailable)
                    }
                } else {
                    Text("\(row.itemCount) items")
                        .foregroundStyle(Color.supportingText)
                }
            }
            .width(compact ? 94 : 174)

            TableColumnForEach(narrowTable ? [] : [0], id: \.self) { _ in
                TableColumn(Text("Modified"), value: \.modifiedSort) { row in
                    if row.modifiedSort > .distantPast {
                        Text(row.modifiedSort, format: .dateTime.year().month(.abbreviated).day())
                            .foregroundStyle(Color.supportingText)
                    } else {
                        Text(verbatim: "—")
                            .foregroundStyle(Color.supportingText)
                            .accessibilityLabel(Text("Unknown"))
                    }
                }
                .width(compact ? 86 : 116)
            }

        }
        .contextMenu(forSelectionType: ReviewRow.ID.self) { ids in
            contextMenu(for: ids)
        } primaryAction: { ids in
            highlighted = ids
            showsInspector = true
        }
        .disabled(session.phase == .cleaning)
    }

    @ViewBuilder private func checkbox(for row: ReviewRow) -> some View {
        if row.category == .packageCaches && section == .smartClean {
            let ids = row.command.map { [$0.id] } ?? matchingCommands.map(\.id)
            TableCheck(
                label: row.command == nil ? Text("Developer Tools") : Text(verbatim: row.name), ids: ids,
                selected: Binding(get: { session.checkedCommands }, set: session.setCommands))
        } else if let candidate = row.candidate {
            if session.requiresHelper(candidate) && !session.helperAvailable {
                lockedCheck
            } else if session.canSelect(candidate) {
                TableCheck(label: Text("Include \(candidate.name)"), checks: [checkedBinding(candidate)])
            }
        } else if let group = displayedGroups.first(where: { $0.category == row.category }) {
            let checks = matches(in: group).filter(session.canSelect).map(checkedBinding)
            if checks.isEmpty && !session.helperAvailable && group.candidates.contains(where: session.requiresHelper) {
                lockedCheck
            } else {
                TableCheck(label: Text("Include all \(Text(group.category.title))"), checks: checks)
            }
        }
    }

    private var lockedCheck: some View {
        Toggle("Requires System Helper", isOn: .constant(false))
            .toggleStyle(.checkbox).labelsHidden().disabled(true).help("Requires System Helper")
    }

    @ViewBuilder private func contextMenu(for ids: Set<ReviewRow.ID>) -> some View {
        let items = candidates(for: ids)
        if !items.isEmpty {
            Button {
                highlighted = ids
                showsInspector = true
            } label: {
                Text("Show Details")
            }
            Button {
                NSWorkspace.shared.activateFileViewerSelecting(items.map { URL(filePath: $0.path) })
            } label: {
                Text("Show in Finder")
            }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(items.map(\.path).joined(separator: "\n"), forType: .string)
            } label: {
                Text(items.count == 1 ? "Copy Path" : "Copy Paths")
            }
            Divider()
            let selectable = items.filter { session.canSelect($0) }
            if !selectable.isEmpty {
                let allChecked = selectable.allSatisfy { session.selection.contains($0.path) }
                Button {
                    for item in selectable where session.selection.contains(item.path) == allChecked {
                        session.toggle(item.path)
                    }
                } label: {
                    Text(allChecked ? "Don’t Include" : "Include")
                }
            }
            if let exclude, items.count == 1, let item = items.first {
                Button {
                    if session.selection.contains(item.path) { session.toggle(item.path) }
                    exclude(item.path)
                } label: {
                    Text("Exclude from Scans")
                }
            }
        }
    }

    // MARK: - Toolbar and status

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        WorkspaceToolbarGroup {
            Button {
                Task { await feedback.scanRules(session, section: section) }
            } label: {
                ToolbarLabel(title: session.lastScanned == nil ? "Scan" : "Rescan", symbol: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .help(Text("Look for items again (⌘R)"))
            .disabled(isBusy)

            ExpandAllButton(allExpanded: groups.allBinding(displayedGroups.map(\.category.rawValue)))
                .disabled(displayedGroups.isEmpty)

            Menu {
                Button {
                    Task { shownSummary = ShownSummary(summary: await session.clean(dryRun: true), isPreview: true) }
                } label: {
                    Text("Preview Cleanup")
                }
                .disabled(showsUnavailable || isBusy || session.selectedCount == 0)
                moreActions
            } label: {
                ToolbarLabel(title: "More", symbol: "ellipsis")
            }
            .menuIndicator(.hidden)
            .help(Text("More actions"))
        }

        ToolbarSpacer(.fixed)

        WorkspaceToolbarItem {
            PrimaryActionButton(
                title: section == .smartClean ? "Review Cleanup…" : "Delete…",
                symbol: section == .smartClean ? section.symbol : "trash",
                help: "Review selected items (⌘⌫)",
                isDisabled: showsUnavailable || isBusy || session.selectedCount == 0
            ) {
                isConfirming = true
            }
        }

        WorkspaceToolbarItem {
            InspectorToggle(isPresented: $showsInspector)
        }
    }

    @ViewBuilder private var statusBar: some View {
        if section == .smartClean {
            SelectionFooter(
                title: session.selectedCount == 0
                    ? "Select None" : session.usesRecommendations ? "Recommended Selection" : "Custom Selection",
                count: session.selectedCount, bytes: session.selectedBytes,
                menuID: "smartClean.presets", deleteID: "smartClean.review",
                actionTitle: "Review Cleanup…", symbol: section.symbol, review: { isConfirming = true }
            ) {
                Button("Recommended Selection") { session.restoreRecommendations() }
                    .disabled(session.recommendedPaths.isEmpty && session.commands.isEmpty)
                if session.reviewGroups.contains(where: { $0.category == .trash }) {
                    Button("Trash Only") {
                        for path in session.selection { session.toggle(path) }
                        session.setCommands([])
                        session.setSelected(true, category: .trash)
                    }
                }
                Button("Select None") {
                    session.setCommands([])
                    for path in session.selection { session.toggle(path) }
                }
            }
            .disabled(isBusy)
        } else {
            standardFooter
        }
    }

    private var standardFooter: some View {
        let paths = session.groups.flatMap { matches(in: $0) }.filter(session.canSelect).map(\.path)
        return TableSelectionFooter(
            page: section.rawValue, selected: session.selection, eligible: Set(paths),
            bytes: session.selectedBytes, busy: isBusy, scanned: session.lastScanned,
            update: { paths in
                for path in session.selection.symmetricDifference(paths) { session.toggle(path) }
            }, review: { isConfirming = true })
    }

    // MARK: - Data

    private var isScanning: Bool {
        if case .scanning = session.phase { true } else { false }
    }

    private var isBusy: Bool {
        switch session.phase {
        case .idle, .ready: false
        case .scanning, .cleaning: true
        }
    }

    private var displayedGroups: [CleanupSession.Group] {
        showsUnavailable ? session.unavailableGroups : session.reviewGroups
    }

    /// Groups with at least one item matching the search.
    private var visibleGroups: [CleanupSession.Group] {
        displayedGroups.filter { !$0.commands.isEmpty ? !matchingCommands.isEmpty : !matches(in: $0).isEmpty }
    }

    private var matchingCommands: [ToolStorage] {
        session.commands.filter { row in
            AppSearch.matches(
                query,
                any: [
                    String(localized: "Developer Tools"), String(localized: row.tool), row.location,
                    row.cleanup?.summary,
                ])
        }
    }

    private func matches(in group: CleanupSession.Group) -> [CleanupCandidate] {
        // A search for the group's own title ("Xcode", "Logs"…) shows the whole group.
        if AppSearch.matches(query, String(localized: group.category.title)) { return group.candidates }
        return group.candidates.filter { AppSearch.matches(query, any: [$0.name, $0.path]) }
    }

    private func sortedRows(of group: CleanupSession.Group) -> [ReviewRow] {
        if !group.commands.isEmpty { return matchingCommands.map { ReviewRow(command: $0) }.sorted(using: sortOrder) }
        return matches(in: group).map { ReviewRow(candidate: $0, category: group.category) }.sorted(using: sortOrder)
    }

    private var highlightedCandidates: [CleanupCandidate] { candidates(for: highlighted) }

    private func candidates(for ids: Set<ReviewRow.ID>) -> [CleanupCandidate] {
        displayedGroups.flatMap(\.candidates).filter { ids.contains($0.path) }
    }

    private func checkedBinding(_ candidate: CleanupCandidate) -> Binding<Bool> {
        Binding(
            get: { session.selection.contains(candidate.path) },
            set: { checked in
                if session.selection.contains(candidate.path) != checked { session.toggle(candidate.path) }
            })
    }

    private func expandedBinding(_ category: CleanupCategory) -> Binding<Bool> {
        groups.binding(category.rawValue) { displayedGroups.map(\.category.rawValue) }
    }
}

extension RuleReviewView where MoreActions == EmptyView {
    init(
        section: AppSection, session: CleanupSession, introduction: LocalizedStringResource,
        exclude: ((String) -> Void)? = nil
    ) {
        self.init(section: section, session: session, introduction: introduction, exclude: exclude) {
            EmptyView()
        }
    }
}

/// One table row: a category (with its items as children) or one item. Plain data, not tied to the main actor, so
/// the table can sort by its key paths.
nonisolated struct ReviewRow: Identifiable, Sendable {
    let id: String
    let category: CleanupCategory
    let candidate: CleanupCandidate?
    var command: ToolStorage?
    let name: String
    let size: Int64
    let modifiedSort: Date
    let itemCount: Int

    init(group: CleanupSession.Group) {
        id = "category:" + group.category.rawValue
        category = group.category
        candidate = nil
        name = group.category.rawValue  // Category rows are not sorted; the cell shows the localized title.
        size = group.candidates.reduce(0) { $0 + $1.reclaimableSize } + group.commands.reduce(0) { $0 + ($1.size ?? 0) }
        modifiedSort = group.candidates.compactMap(\.modificationDate).max() ?? .distantPast
        itemCount = group.candidates.count + group.commands.count
    }

    init(command: ToolStorage) {
        id = "tool:" + command.id
        category = .packageCaches
        candidate = nil
        self.command = command
        name = String(localized: command.tool)
        size = command.size ?? 0
        modifiedSort = command.lastUsed ?? .distantPast
        itemCount = 1
    }

    init(candidate: CleanupCandidate, category: CleanupCategory) {
        id = candidate.path
        self.category = category
        self.candidate = candidate
        name = candidate.name
        size = candidate.reclaimableSize
        modifiedSort = candidate.modificationDate ?? .distantPast
        itemCount = 1
    }
}

/// Name with the Finder icon for an item, or the category symbol and item count for a category.
private struct ReviewNameCell: View {
    let row: ReviewRow

    var body: some View {
        if let command = row.command {
            Label(row.name, systemImage: "terminal").help(command.cleanup?.summary ?? "")
        } else if row.category == .packageCaches && row.candidate == nil {
            Label("Developer Tools", systemImage: "terminal").fontWeight(.semibold)
        } else if let candidate = row.candidate {
            FileNameCell(name: candidate.name, path: candidate.path)
        } else {
            Label {
                Text(row.category.title)
                    .fontWeight(.semibold)
            } icon: {
                Image(systemName: row.category.symbol)
            }
            .help(Text(row.category.explanation))
        }
    }
}

private struct ShownSummary: Identifiable {
    let id = UUID()
    let summary: CleanupSummary
    let isPreview: Bool
}

private struct RuleDeleteReview: View {
    let session: CleanupSession
    let smartClean: Bool
    let confirm: (DeletionMode) -> Void

    var body: some View {
        let selected = session.selection
        let groups = session.groups.compactMap { group -> (category: CleanupCategory, files: [CleanupCandidate])? in
            let files = group.candidates.filter { selected.contains($0.path) }
            return files.isEmpty ? nil : (group.category, files)
        }
        let commands = session.selectedCommands
        let forced = session.selectionIncludesPermanentRemoval
        let canDelete = session.canDeletePermanently
        DeleteReviewSheet(
            title: commands.isEmpty ? Text("Delete selected items?") : Text("Review Cleanup"),
            count: session.selectedCount, bytes: session.selectedBytes,
            allowsTrash: session.selectionIncludesTrashableItems, allowsPermanent: canDelete,
            permanentTitle: commands.isEmpty
                ? "Delete Permanently" : (selected.isEmpty ? "Run Commands" : "Delete & Run Commands"),
            trashTitle: commands.isEmpty
                ? (forced ? (smartClean ? "Delete Trash Items & Move Others" : "Clean Up") : "Move to Trash")
                : "Move Files & Run Commands",
            ownerIDs: Set(groups.flatMap { $0.files.compactMap(\.ownerBundleID) })
        ) {
            ForEach(groups, id: \.category) { group in
                if group.category != groups.first?.category { Divider() }
                DeleteReviewRow(
                    title: Text(group.category.title), count: group.files.count,
                    bytes: group.files.reduce(0) { $0 + $1.reclaimableSize },
                    identifier: "cleanup.review." + group.category.rawValue
                ) {
                    PopoverRow.icon(group.category.symbol)
                } details: {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(group.files, id: \.path) { item in
                            HStack {
                                PathText(path: item.path)
                                Spacer()
                                SizeText(bytes: item.reclaimableSize).fixedSize()
                            }
                        }
                    }
                }
            }
            if !commands.isEmpty {
                SmartCommandRows(commands: commands)
            }
        } options: {
            if !commands.isEmpty {
                Text("Tool commands bypass Trash and cannot be undone. Cache sizes may exceed the space freed.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if smartClean && forced {
                if session.selectionIncludesTrashableItems {
                    Text(
                        "Both actions permanently delete selected Trash items. This cannot be undone. Other files can be deleted permanently or moved to Trash."
                    )
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Selected Trash items will be permanently deleted. This cannot be undone.").font(.callout)
                }
            } else if smartClean && !selected.isEmpty {
                Text("Permanent deletion cannot be undone. Items moved to Trash take up space until you empty it.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if forced && session.selectionIncludesTrashableItems {
                Text(
                    "Clean Up permanently deletes Trash contents and archived system logs and moves other items to Trash."
                )
                .font(.callout)
            } else if forced {
                Text("This selection includes items that can only be deleted permanently.").font(.callout)
            }
        } confirm: {
            confirm($0)
        }
    }
}
