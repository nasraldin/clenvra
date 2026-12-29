import SwiftUI

/// A single native table for plain lists and grouped results. Only expanded groups
/// materialize child rows. Checkbox selection stays separate from row focus.
struct WorkspaceRows<Row: Identifiable> {
    let items: [Row]
    private(set) var expansion: [Row.ID: Binding<Bool>] = [:]
    private(set) var firstChild: [Row.ID: Row.ID] = [:]
    private(set) var parent: [Row.ID: Row.ID] = [:]

    init(_ rows: [Row]) { items = rows }

    /// Flatten only open branches and keep keyboard navigation local to each parent.
    init(roots: [Row], expanded: (Row) -> Binding<Bool>?, children: (Row) -> [Row]) {
        var rows: [Row] = []
        var bindings: [Row.ID: Binding<Bool>] = [:]
        var first: [Row.ID: Row.ID] = [:]
        var parents: [Row.ID: Row.ID] = [:]
        func append(_ row: Row) {
            rows.append(row)
            guard let open = expanded(row) else { return }
            bindings[row.id] = open
            guard open.wrappedValue else { return }
            let members = children(row)
            first[row.id] = members.first?.id
            for member in members {
                parents[member.id] = row.id
                append(member)
            }
        }
        for root in roots { append(root) }
        items = rows
        expansion = bindings
        firstChild = first
        parent = parents
    }

    init<Group>(
        _ groups: [Group], header: (Group) -> Row,
        expanded: (Group) -> Binding<Bool>, children: (Group) -> [Row]
    ) {
        var rows = [Row]()
        for group in groups {
            let row = header(group)
            let open = expanded(group)
            rows.append(row)
            expansion[row.id] = open
            guard open.wrappedValue else { continue }
            let members = children(group)
            firstChild[row.id] = members.first?.id
            for member in members { parent[member.id] = row.id }
            rows.append(contentsOf: members)
        }
        items = rows
    }
}

struct WorkspaceTable<Row: Identifiable, Columns: TableColumnContent>: View where Columns.TableRowValue == Row {
    @Environment(\.layoutDirection) private var direction
    @Environment(\.narrowTable) private var narrow
    private let data: WorkspaceRows<Row>
    private let table: Table<Row, TableForEachContent<[Row]>, Columns>
    private let focus: Binding<Set<Row.ID>>

    init(
        _ data: WorkspaceRows<Row>, selection: Binding<Row.ID?>,
        @TableColumnBuilder<Row, Never> columns: () -> Columns
    ) {
        self.data = data
        focus = Binding(get: { selection.wrappedValue.map { [$0] } ?? [] }, set: { selection.wrappedValue = $0.first })
        table = Table(data.items, selection: selection, columns: columns)
    }

    init(
        _ data: WorkspaceRows<Row>, selection: Binding<Set<Row.ID>>,
        @TableColumnBuilder<Row, Never> columns: () -> Columns
    ) {
        self.data = data
        focus = selection
        table = Table(data.items, selection: selection, columns: columns)
    }

    init<Sort: SortComparator>(
        _ data: WorkspaceRows<Row>, selection: Binding<Row.ID?>,
        sortOrder: Binding<[Sort]>, @TableColumnBuilder<Row, Sort> columns: () -> Columns
    ) where Sort.Compared == Row {
        self.data = data
        focus = Binding(get: { selection.wrappedValue.map { [$0] } ?? [] }, set: { selection.wrappedValue = $0.first })
        table = Table(data.items, selection: selection, sortOrder: sortOrder, columns: columns)
    }

    init<Sort: SortComparator>(
        _ data: WorkspaceRows<Row>, selection: Binding<Set<Row.ID>>,
        sortOrder: Binding<[Sort]>, @TableColumnBuilder<Row, Sort> columns: () -> Columns
    ) where Sort.Compared == Row {
        self.data = data
        focus = selection
        table = Table(data.items, selection: selection, sortOrder: sortOrder, columns: columns)
    }

    var body: some View {
        table
            .workspaceScrolling(.native)
            .id(narrow)
            .alternatingRowBackgrounds(.disabled)
            .environment(\.defaultMinListRowHeight, WorkspaceLayout.row)
            .onKeyPress(.leftArrow) { navigate(expand: direction == .rightToLeft) }
            .onKeyPress(.rightArrow) { navigate(expand: direction == .leftToRight) }
    }

    private func navigate(expand: Bool) -> KeyPress.Result {
        guard focus.wrappedValue.count == 1, let id = focus.wrappedValue.first else { return .ignored }
        if let open = data.expansion[id] {
            if open.wrappedValue != expand {
                open.wrappedValue = expand
            } else if expand, let child = data.firstChild[id] {
                focus.wrappedValue = [child]
            }
            return .handled
        }
        if !expand, let parent = data.parent[id] {
            focus.wrappedValue = [parent]
            return .handled
        }
        return .ignored
    }
}

struct TableNameCell<Check: View, Content: View>: View {
    let name: Text
    var expanded: Binding<Bool>?
    var disclosureID = "table.disclosure"
    @ViewBuilder let check: Check
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: TableRowLayout.gap) {
            if let expanded {
                TableDisclosureButton(name: name, expanded: expanded)
                    .accessibilityIdentifier(disclosureID)
                check
            }
            content
        }
        .padding(.leading, expanded == nil ? TableRowLayout.indent : 0)
        .overlay(alignment: .leading) {
            if expanded == nil { check.frame(width: TableRowLayout.disclosure) }
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in TableRowLayout.indent }
    }
}

/// The disclosure and child checkbox share one column, keeping app icons aligned across machine states.
nonisolated enum TableRowLayout {
    static let gap: CGFloat = 8
    static let icon: CGFloat = 20
    static let disclosure: CGFloat = 26
    static let indent = disclosure + gap
}

struct TableDisclosureButton: View {
    let name: Text
    @Binding var expanded: Bool
    @State private var hovered = false
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        Button {
            expanded.toggle()
        } label: {
            Image(systemName: "chevron.forward")
                .font(.system(size: 11, weight: .semibold))
                .rotationEffect(.degrees(expanded ? (direction == .rightToLeft ? -90 : 90) : 0))
                .foregroundStyle(hovered ? .primary : .secondary)
                .frame(width: TableRowLayout.disclosure, height: TableRowLayout.disclosure)
                .workspaceNavigationStyle(hovered: hovered)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(expanded ? Text("Collapse \(name)") : Text("Expand \(name)"))

        .help(expanded ? Text("Collapse \(name)") : Text("Expand \(name)"))
    }
}

struct TableRowAction: View {
    let title: LocalizedStringResource
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .foregroundStyle(prominence == .increased ? Color.primary : Color.instrument)
                .padding(.horizontal, 8)
                .frame(height: TableRowLayout.disclosure)
                .workspaceNavigationStyle(hovered: hovered)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

enum InspectorStyle: CGFloat {
    case standard = 280
    case comparison = 360
    case application = 400
}

struct NarrowTablePreference: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension EnvironmentValues {
    /// Omit secondary columns when the inspector leaves less than a full table's minimum width.
    @Entry var narrowTable = false
}

/// A details panel on the trailing side of the page. Drawn by the page itself rather than with the system inspector:
/// on macOS 27 the system inspector, inside a split view's detail column, collapses the sidebar for a moment each time
/// it opens.
struct DetailsPanel<Panel: View>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var isPresented: Bool
    let width: CGFloat
    @ViewBuilder let panel: Panel

    func body(content: Content) -> some View {
        GeometryReader { space in
            let available = space.size.width - WorkspaceLayout.gap
            let panelWidth = min(width, max(InspectorStyle.standard.rawValue, available - 420))
            HStack(spacing: WorkspaceLayout.gap) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: NarrowTablePreference.self, value: proxy.size.width < 620)
                        }
                    }
                if isPresented {
                    panel
                        .environment(\.defaultMinListRowHeight, 34)
                        .frame(width: panelWidth)
                        .frame(maxHeight: .infinity)
                        .workspacePanel()
                        .clipShape(.rect(cornerRadius: WorkspaceLayout.radius))
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: isPresented)
        }
    }
}

extension View {
    func detailsPanel<Panel: View>(
        isPresented: Binding<Bool>, style: InspectorStyle = .standard, @ViewBuilder _ panel: () -> Panel
    ) -> some View {
        modifier(DetailsPanel(isPresented: isPresented, width: style.rawValue, panel: panel))
    }
}

/// Grid results (such as photos) use the same disclosure control as table headers.
struct TableDisclosureStyle: DisclosureGroupStyle {
    let name: Text

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: TableRowLayout.gap) {
            HStack(spacing: TableRowLayout.gap) {
                TableDisclosureButton(name: name, expanded: configuration.$isExpanded)
                configuration.label
            }
            if configuration.isExpanded { configuration.content }
        }
    }
}

/// A row or group backed by the same set used for multi-selection.
struct TableCheck: View {
    let label: Text
    private let checks: [Binding<Bool>]

    init(label: Text, checks: [Binding<Bool>]) {
        self.label = label
        self.checks = checks
    }

    init(label: Text, ids: [String], selected: Binding<Set<String>>) {
        self.label = label
        // SwiftUI needs at most two values for a mixed checkbox. Apply the
        // whole group in one write, including when a search narrows it.
        let selectedIDs = selected.wrappedValue
        let states = Set(ids.map { selectedIDs.contains($0) })
        checks = states.map { state in
            Binding(
                get: { state },
                set: { value in
                    guard value != state else { return }
                    let current = selected.wrappedValue
                    selected.wrappedValue = value ? current.union(ids) : current.subtracting(ids)
                })
        }
    }

    var body: some View {
        if !checks.isEmpty {
            Toggle(sources: checks, isOn: \.self) { label }
                .toggleStyle(.checkbox).labelsHidden()
        }
    }
}

/// Select All adds only eligible matches (even inside closed groups). Select None
/// clears every check, including earlier selections hidden by a filter.
struct TableSelectionFooter: View {
    let page: String
    let selected: Set<String>
    let eligible: Set<String>
    let bytes: Int64?
    var busy = false
    var scanned: Date?
    var actionTitle: LocalizedStringResource = "Delete…"
    var symbol = "trash"
    var showsSize = true
    var selectTitle: LocalizedStringResource = "Select All"
    let update: (Set<String>) -> Void
    let review: () -> Void

    private var title: LocalizedStringResource {
        if selected.isEmpty { return "Select None" }
        if !eligible.isEmpty && eligible.isSubset(of: selected) { return "Select All" }
        return "Custom Selection"
    }

    var body: some View {
        SelectionFooter(
            title: title, count: selected.count, bytes: bytes,
            menuID: page + ".presets", deleteID: page + ".deleteSelected",
            actionTitle: actionTitle, symbol: symbol, showsSize: showsSize,
            review: review,
            options: {
                Button {
                    update(selected.union(eligible))
                } label: {
                    Text(selectTitle)
                }
                .disabled(eligible.isEmpty)
                .accessibilityIdentifier(page + ".selectAll")
                Button("Select None") { update([]) }
                    .accessibilityIdentifier(page + ".deselectAll")
            }
        )
        .disabled(busy)
        .help(scanned.map { String(localized: "Scanned \($0.formatted(.relative(presentation: .named)))") } ?? "")
    }
}

struct SelectionFooter<Options: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: LocalizedStringResource
    let count: Int
    let bytes: Int64?
    let menuID: String
    let deleteID: String
    var actionTitle: LocalizedStringResource = "Delete…"
    var symbol = "trash"
    var showsSize = true
    let review: () -> Void
    @ViewBuilder let options: () -> Options

    var body: some View {
        HStack(spacing: TableRowLayout.gap) {
            Menu(content: options) { Text(title) }
                // Recreate the native pop-up so its label follows live appearance changes.
                .id(colorScheme)
                .fixedSize()
                .accessibilityIdentifier(menuID)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                if showsSize, let bytes {
                    SelectionReadout(count: count, bytes: bytes).fixedSize()
                }
                compactSummary.fixedSize()
                Text(count, format: .number)
                    .help(Text("\(count) items selected"))
                    .accessibilityLabel(Text("\(count) items selected"))
            }
            .monospacedDigit()
            Button(action: review) {
                Label {
                    Text(actionTitle)
                } icon: {
                    Image(systemName: symbol)
                }
                .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .fixedSize()
            .disabled(count == 0)
            .accessibilityIdentifier(deleteID)
        }.padding(WorkspaceLayout.inset).statusBarBackground()
    }

    private var compactSummary: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("\(count) selected")
            if showsSize && count > 0 {
                if let bytes {
                    SizeText(bytes: bytes).foregroundStyle(.secondary)
                } else {
                    Text("Size unknown").foregroundStyle(.secondary)
                }
            }
        }.font(.callout)
    }
}

struct SelectionReadout: View {
    let count: Int
    let bytes: Int64

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: count == 0 ? "circle" : "checkmark.circle.fill")
                .foregroundStyle(count == 0 ? Color.secondary : Color.instrument)
                .accessibilityHidden(true)
            Text("\(count) items selected")
                .contentTransition(.numericText())
                .feedbackMotion(value: count)
            if count > 0 {
                Divider().frame(height: 12)
                SizeText(bytes: bytes)
                    .fontWeight(.semibold)
                    .contentTransition(.numericText())
                    .feedbackMotion(value: bytes)
            }
        }
        .monospacedDigit()
    }
}

extension View {
    /// Reserve space for the footer so rows cannot scroll behind its rounded corners.
    func workspaceFooter<Footer: View>(@ViewBuilder _ footer: () -> Footer) -> some View {
        VStack(spacing: 0) {
            self.frame(maxHeight: .infinity).clipped()
            footer().fixedSize(horizontal: false, vertical: true)
        }
    }

    func statusBarBackground() -> some View {
        frame(maxWidth: .infinity, minHeight: WorkspaceLayout.bar)
            .background(
                WorkspaceBarFill(),
                in: RoundedRectangle(cornerRadius: WorkspaceLayout.radius, style: .continuous))
    }
}

/// Resolve the opaque fill in the window's appearance, even if it differs from macOS.
private struct WorkspaceBarFill: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        Color(white: environment.colorScheme == .dark ? 0.13 : 0.98)
    }
}
