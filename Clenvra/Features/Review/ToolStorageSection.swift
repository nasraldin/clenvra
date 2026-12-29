import ClenvraKit
import SwiftUI

/// The Developer Tools page: checks tools only when asked, then lists what each one stores.
struct DeveloperToolsView: View {
    @Environment(OperationFeedback.self) private var feedback
    /// Nil until the login-shell PATH is known (tools from Homebrew, nvm, volta… live there).
    let session: ToolStorageSession?

    @State private var showsInspector = false
    @State private var searchText = ""
    @State private var isConfirmingBatch = false
    private let expansion = ExpandedGroups("developerTools")

    var body: some View {
        page
    }

    @ViewBuilder private var page: some View {
        if let session {
            let query = AppSearch.normalized(searchText)
            ToolStorageSection(
                session: session, query: query, showsInspector: $showsInspector,
                reviewBatch: { isConfirmingBatch = true }, expansion: expansion
            )
            .accessibilityIdentifier("review.results")
            .accessibilityLabel(Text(AppSection.developerTools.title))
            .pageState(isShown: session.phase == .idle && session.rows.isEmpty) {
                ScanPrompt(
                    section: .developerTools,
                    description:
                        "See how much space npm, pnpm, Homebrew, Docker and your other tools keep, and clean it with each tool’s own command.",
                    buttonTitle: "Check Tools"
                ) {
                    Task {
                        await session.inspect()
                        feedback.scan(.developerTools, count: session.rows.count)
                    }
                }
            }
            .pageSearch(text: $searchText, prompt: "Search Tools", section: .developerTools)
            .workspaceToolbar {
                WorkspaceToolbarItem {
                    Button {
                        Task {
                            await session.inspect()
                            feedback.scan(.developerTools, count: session.rows.count)
                        }
                    } label: {
                        ToolbarLabel(title: "Check Again", symbol: "arrow.clockwise")
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    .help(Text("Check your tools again (⌘R)"))
                    .disabled(session.phase != .idle && session.phase != .ready)
                }
                WorkspaceToolbarItem {
                    ExpandAllButton(
                        allExpanded: expansion.allBinding(
                            Set(session.rows.map(\.category)).map(\.rawValue))
                    )
                    .disabled(session.rows.isEmpty)
                }
                WorkspaceToolbarItem { InspectorToggle(isPresented: $showsInspector) }
                ToolbarSpacer(.fixed)
                WorkspaceToolbarItem {
                    PrimaryActionButton(
                        title: "Clean \(session.checked.count) Tools…", symbol: "sparkles",
                        help: "Review and run the cleanup command of every checked tool (⌘⌫)",
                        isDisabled: session.checked.isEmpty || session.phase != .ready
                    ) {
                        isConfirmingBatch = true
                    }
                }
            }
            .workspaceSheet(isPresented: $isConfirmingBatch) {
                // Every checked tool, including any the search hides: the sheet lists exactly what will run.
                ConfirmToolBatchSheet(rows: session.checkedRows) {
                    isConfirmingBatch = false
                    Task {
                        feedback.tools(
                            await feedback.removing("Cleaning up…") { await session.runCheckedCleanups() }, batch: true)
                    }
                }
            }
        } else {
            ScanProgressPage("Finding your developer tools…", symbol: "terminal")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension CleanupCategory {
    fileprivate var toolsTitle: LocalizedStringResource {
        self == .simulators ? "Simulator platforms and devices" : title
    }
}

nonisolated private struct StoreRow: Identifiable, Sendable {
    let category: CleanupCategory
    let store: ToolStorage?
    let members: [ToolStorage]

    var id: String { store?.id ?? "group.\(category.rawValue)" }
    let name: String

    @MainActor init(category: CleanupCategory, store: ToolStorage?, members: [ToolStorage]) {
        self.category = category
        self.store = store
        self.members = members
        self.name = String(localized: store?.tool ?? category.toolsTitle)
    }
    var size: Int64 { members.compactMap(\.size).reduce(nil) { ($0 ?? 0) + $1 } ?? -1 }
}

private struct ToolStorageSection: View {
    @Environment(\.narrowTable) private var narrowTable
    @Environment(OperationFeedback.self) private var feedback
    let session: ToolStorageSession
    let query: String
    @Binding var showsInspector: Bool
    let reviewBatch: () -> Void
    @State private var confirming: ToolStorage?
    @State private var selection: String?
    @State private var sortOrder = [KeyPathComparator(\StoreRow.size, order: .reverse)]
    let expansion: ExpandedGroups

    private var groups: [StoreRow] {
        let filtered = session.rows.filter { $0.matches(query) }
        let grouped = Dictionary(grouping: filtered, by: \.category)
        return CleanupCategory.allCases.compactMap { category in
            grouped[category].map { StoreRow(category: category, store: nil, members: $0) }
        }
    }

    var body: some View {
        let visible = groups
        GeometryReader { proxy in
            table(visible, compact: proxy.size.width < 690)
        }
        .pageState(isShown: session.phase == .inspecting || (visible.isEmpty && session.phase != .idle)) {
            if session.phase == .inspecting {
                ScanProgressPage("Checking developer tools…", symbol: "terminal")
                    .accessibilityIdentifier("review.scanning")
            } else if !query.isEmpty {
                EmptySearchPage(query: query)
            } else {
                ContentUnavailableView {
                    Label {
                        Text("No tools found")
                    } icon: {
                        EmptyPageIcon("terminal")
                    }
                }
            }
        }
        .workspaceFooter {
            if session.phase != .idle && session.phase != .inspecting { statusBar }
        }
        .animation(nil, value: showsInspector)
        .detailsPanel(isPresented: $showsInspector) {
            inspector(visible)
        }
        .workspaceSheet(item: $confirming) { row in
            ConfirmToolCleanupSheet(row: row) {
                confirming = nil
                Task {
                    _ = await feedback.removing("Cleaning up…") { await session.runCleanup(rowID: row.id) }
                    feedback.tools(session.lastRun.map { [$0] } ?? [], batch: false)
                }
            }
        }
    }

    private func table(_ visible: [StoreRow], compact: Bool) -> some View {
        let data = WorkspaceRows(
            visible, header: { $0 },
            expanded: { expansion.binding($0.category.rawValue) { visible.map { $0.category.rawValue } } },
            children: { children($0) })
        return WorkspaceTable(data, selection: $selection, sortOrder: $sortOrder) {
            TableColumn(Text("Name"), value: \.name) { row in
                nameCell(row, expanded: data.expansion[row.id])
            }.width(min: 146, ideal: 146)
            TableColumn(Text("Size"), value: \.size) { row in
                Group {
                    if row.size >= 0 {
                        SizeText(bytes: row.size)
                    } else {
                        Text(verbatim: "—").accessibilityLabel("Unknown")
                    }
                }
                .fontWeight(row.store == nil ? .semibold : .regular)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }.width(compact ? 72 : 88)
            TableColumnForEach(narrowTable ? [] : [0], id: \.self) { _ in
                TableColumn(Text("Status")) { row in
                    status(row).foregroundStyle(Color.supportingText)
                }.width(compact ? 94 : 174)
            }
            TableColumn(Text("Action")) { row in
                if let store = row.store, store.cleanup != nil {
                    if session.phase == .running(rowID: store.id) {
                        ProgressView().controlSize(.small).accessibilityLabel("Running")
                    } else {
                        TableRowAction(title: "Clean…") { confirming = store }
                            .accessibilityIdentifier("tools.clean." + store.id)
                            .accessibilityValue(Text(store.tool))
                            .disabled(session.phase != .ready || store.size == 0)
                    }
                } else {
                    Text(verbatim: "—")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("None")
                }
            }.width(compact ? 86 : 116)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first {
                Button("Show Inspector") {
                    selection = id
                    showsInspector = true
                }
            }
        } primaryAction: { ids in
            selection = ids.first
            showsInspector = true
        }
    }

    private func children(_ group: StoreRow) -> [StoreRow] {
        group.members.map { StoreRow(category: group.category, store: $0, members: [$0]) }.sorted(using: sortOrder)
    }

    private func nameCell(_ row: StoreRow, expanded: Binding<Bool>?) -> some View {
        let checks = row.members.filter { $0.cleanup != nil && $0.size != 0 }.map { store in
            Binding(
                get: { session.checked.contains(store.id) },
                set: { included in
                    if included != session.checked.contains(store.id) { session.toggleChecked(store.id) }
                })
        }
        return TableNameCell(
            name: Text(row.category.toolsTitle), expanded: expanded,
            check: {
                TableCheck(label: Text("Include \(row.name)"), checks: checks).disabled(session.phase != .ready)
            },
            content: {
                if let store = row.store {
                    FileNameCell(
                        name: row.name, path: store.location,
                        icon: store.location == nil
                            ? NSImage(systemSymbolName: row.category.symbol, accessibilityDescription: nil) : nil)
                } else {
                    Label {
                        Text(row.category.toolsTitle).fontWeight(.semibold)
                    } icon: {
                        Image(systemName: row.category.symbol)
                    }
                }
            })
    }

    @ViewBuilder private func status(_ row: StoreRow) -> some View {
        if let store = row.store {
            if store.olderRuntime {
                Text("Older")
            } else if store.cleanup == nil {
                Text("Read Only")
            } else if store.size == 0 {
                Text("Empty")
            } else {
                Label("Review", systemImage: "eye")
            }
        } else {
            Text("\(row.members.count) items")
        }
    }

    @ViewBuilder private func inspector(_ visible: [StoreRow]) -> some View {
        if let group = visible.first(where: { $0.id == selection || $0.members.contains { $0.id == selection } }) {
            let store = group.members.first { $0.id == selection }
            let row = store.map { StoreRow(category: group.category, store: $0, members: [$0]) } ?? group
            ItemInspector(
                name: row.name, path: store?.location,
                icon: store?.location == nil
                    ? NSImage(systemSymbolName: group.category.symbol, accessibilityDescription: nil) : nil
            ) {
                Section {
                    LabeledContent {
                        status(row)
                    } label: {
                        Text("Status")
                    }
                    LabeledContent {
                        if row.size >= 0 { SizeText(bytes: row.size) } else { Text("Unknown") }
                    } label: {
                        Text("Size on Disk")
                    }
                    if let date = store?.lastUsed {
                        LabeledContent {
                            Text(date, style: .date)
                        } label: {
                            Text("Last used")
                        }
                    }
                }
                if let note = store?.note {
                    Section {
                        Text(note)
                    } header: {
                        Text(group.category.toolsTitle)
                    }
                }
                if store?.cleanup != nil {
                    Section { Text("Cleaning runs the tool’s own command and bypasses the Trash.") }
                }
            }
        } else {
            NoSelectionInspector()
        }
    }

    private var statusBar: some View {
        let sizes = session.checkedRows.compactMap(\.size)
        let eligible = Set(groups.flatMap(\.members).filter { $0.cleanup != nil && $0.size != 0 }.map(\.id))
        return TableSelectionFooter(
            page: "tools", selected: session.checked, eligible: eligible,
            bytes: sizes.count == session.checked.count ? sizes.reduce(0, +) : nil,
            busy: session.phase != .ready, scanned: session.lastScanned,
            actionTitle: "Clean…", symbol: "sparkles", update: session.setChecked, review: reviewBatch)
    }
}

extension ToolStorage {
    /// Whether the tool's name matches the (already trimmed) search text; empty matches every tool.
    fileprivate func matches(_ query: String) -> Bool {
        AppSearch.matches(
            query,
            any: [
                String(localized: tool), location, String(localized: category.toolsTitle),
                note.map { String(localized: $0) },
            ])
    }
}

/// Shows exactly what will run and that it cannot be undone.
struct ConfirmToolCleanupSheet: View {
    let row: ToolStorage
    let confirm: () -> Void
    var body: some View { ConfirmToolBatchSheet(rows: [row], confirm: confirm) }
}

struct ToolRunResultSheet: View {
    let run: ToolStorageSession.Run

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WorkspaceSheetHeading(
                title: run.succeeded ? Text("Finished") : Text("The command did not finish successfully"),
                symbol: run.succeeded ? "checkmark.circle" : "xmark.octagon",
                tint: run.succeeded ? .green : .red)
            Text(verbatim: run.summary).font(.callout.monospaced()).foregroundStyle(.secondary)
            ScrollView {
                Text(verbatim: outputText)
                    .font(.caption.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }.workspaceScrolling()
                .frame(minHeight: 140, maxHeight: 280)
                .environment(\.layoutDirection, .leftToRight)
            HStack {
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
        .frame(width: 560)
    }

    private var outputText: String { run.outputText }
}

extension ToolStorageSession.Run {
    var succeeded: Bool {
        if let result, result.terminationReason == .exited, result.exitStatus == 0 { true } else { false }
    }

    fileprivate var outputText: String {
        let lines = output.map(\.text)
        if !lines.isEmpty { return lines.joined(separator: "\n") }
        return [result?.standardOutput, result?.standardError].compactMap { $0 }.joined(separator: "\n")
    }
}

/// One confirmation for several tools: every checked tool with the exact command that will run.
private struct ConfirmToolBatchSheet: View {
    let rows: [ToolStorage]
    let confirm: () -> Void

    var body: some View {
        DeleteReviewSheet(
            title: rows.count == 1 ? Text("Run this command?") : Text("Run these commands?"),
            count: rows.count, allowsTrash: false, permanentTitle: "Run"
        ) {
            ForEach(rows) { row in
                if row.id != rows.first?.id { Divider() }
                DeleteReviewRow(title: Text(row.tool), bytes: row.size) {
                    PopoverRow.icon("terminal")
                } details: {
                    if let summary = row.cleanup?.summary {
                        Text(verbatim: summary).font(.callout.monospaced())
                            .environment(\.layoutDirection, .leftToRight).textSelection(.enabled)
                    }
                    if let note = row.note { Text(note).font(.callout).foregroundStyle(.secondary) }
                }
            }
        } options: {
            Text("This does not use the Trash and cannot be undone.").font(.callout)
        } confirm: { _ in
            confirm()
        }
    }
}

/// What happened for each tool of a batch, in the order they ran.
struct ToolBatchResultSheet: View {
    let runs: [ToolStorageSession.Run]

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WorkspaceSheetHeading(title: Text("Finished"), symbol: "terminal")
            List(runs, id: \.rowID) { run in
                DisclosureGroup {
                    Text(verbatim: run.outputText)
                        .font(.caption.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .leftToRight)
                        .textSelection(.enabled)
                } label: {
                    HStack(spacing: 8) {
                        if run.succeeded {
                            Image(systemName: "checkmark.circle").foregroundStyle(.green)
                                .accessibilityLabel(Text("Finished"))
                        } else {
                            Image(systemName: "xmark.octagon").foregroundStyle(.red)
                                .accessibilityLabel(Text("The command did not finish successfully"))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(run.tool)
                            Text(verbatim: run.summary).font(.callout.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                }
            }.workspaceScrolling(.native)
                .frame(minHeight: 160, idealHeight: 280, maxHeight: 360)
            HStack {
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
        .frame(width: 560)
    }
}
