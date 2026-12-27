import AppKit
import ClenvraKit
import SwiftUI

// The parts every list page shares (docs/superpowers/specs/2026-10-28-ui-redesign-design.md, "The page pattern"),
// so a page that adopts them looks and behaves like System Junk.

/// Which groups of a list are open, remembered per page across launches. Option-click opens or closes every group,
/// as in Finder (F4).
struct ExpandedGroups: DynamicProperty {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SceneStorage private var stored: String
    /// Long lists (such as the activity history) start with every group closed.
    private let opensByDefault: Bool

    init(_ page: String, opensByDefault: Bool = true) {
        _stored = SceneStorage(wrappedValue: "", "groups.\(page)")
        self.opensByDefault = opensByDefault
    }

    /// `all` lists every group of the page, for Option-click.
    func binding(_ id: String, all: @escaping () -> [String]) -> Binding<Bool> {
        Binding(
            get: { isExpanded(id) },
            set: { expanded in setExpanded(NSEvent.modifierFlags.contains(.option) ? all() : [id], expanded) })
    }

    /// Whether every one of `ids` is open; setting it opens or closes them all (Expand All / Collapse All).
    func allBinding(_ ids: [String]) -> Binding<Bool> {
        Binding(
            get: { !ids.isEmpty && ids.allSatisfy(isExpanded) },
            set: { setExpanded(ids, $0) })
    }

    private func isExpanded(_ id: String) -> Bool {
        // The stored set holds the groups that differ from the default.
        GroupExpansion(stored: stored).isExpanded(id) == opensByDefault
    }

    private func setExpanded(_ ids: [String], _ expanded: Bool) {
        var expansion = GroupExpansion(stored: stored)
        expansion.set(ids, expanded: expanded == opensByDefault)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { stored = expansion.stored }
    }
}

/// Scan (⌘R), which becomes Stop (Esc) while the scan runs. One button whose label changes, so the toolbar keeps its
/// layout instead of rebuilding when a scan starts or ends.
struct ScanButton: View {
    let isScanning: Bool
    var title: LocalizedStringResource = "Scan"
    var isDisabled = false
    let scan: () -> Void
    let stop: () -> Void

    var body: some View {
        Button {
            if isScanning { stop() } else { scan() }
        } label: {
            ToolbarLabel(
                title: isScanning ? "Stop Scan" : title, symbol: isScanning ? "stop.circle" : "arrow.clockwise")
        }
        .keyboardShortcut(isScanning ? .cancelAction : KeyboardShortcut("r", modifiers: .command))
        .help(Text(isScanning ? "Stop the scan (Esc)" : "Scan again (⌘R)"))
        .disabled(!isScanning && isDisabled)
    }
}

/// Opens or closes every group of a page at once.
struct ExpandAllButton: View {
    @Binding var allExpanded: Bool

    var body: some View {
        Button {
            allExpanded.toggle()
        } label: {
            ToolbarLabel(
                title: allExpanded ? "Collapse All" : "Expand All",
                symbol: allExpanded ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
        }
        .help(Text(allExpanded ? "Close every group (Option-click a group does the same)" : "Open every group"))
        .accessibilityIdentifier("page.expandAll")
    }
}

/// Keep each empty page's symbol and give wide and tall glyphs the same visual bounds.
struct EmptyPageIcon: View {
    let symbol: String
    let color: Color

    init(_ symbol: String, color: Color = .instrument) {
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        Image(systemName: symbol)
            .resizable().scaledToFit()
            .fontWeight(.light)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(color)
            .frame(width: 112, height: 100)
            .accessibilityHidden(true)
    }
}

struct EmptySearchPage: View {
    let query: String

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("No Results")
            } icon: {
                EmptyPageIcon("magnifyingglass")
            }
        } description: {
            Text(verbatim: query).lineLimit(2).truncationMode(.middle)
        }
    }
}

/// The large success mark for a completed page with nothing left to review.
struct PageSuccessMark: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Circle()
            .strokeBorder(lineWidth: 2)
            .frame(width: 126, height: 126)
            .overlay {
                Image(systemName: "checkmark")
                    .resizable()
                    .fontWeight(.regular)
                    .frame(width: 56, height: 44)
                    .offset(y: 3)
            }
            .foregroundStyle(scheme == .dark ? Color.green : Color(red: 0.18, green: 0.52, blue: 0.2))
            .accessibilityHidden(true)
    }
}

/// One optical size and alignment box for window navigation and commands.
struct NavigationSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .medium))
            .imageScale(.medium)
            .symbolRenderingMode(.monochrome)
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)
    }
}

/// A toolbar button's label: the icon alone, or icon and name when the person turns on
/// Settings › General › Show Names in the Toolbar.
struct ToolbarLabel: View {
    static let showsTitlesKey = "toolbar.showsTitles"

    let title: LocalizedStringResource
    let symbol: String
    var iconOnly = false
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.headerWidth) private var headerWidth
    @AppStorage(ToolbarLabel.showsTitlesKey) private var showsTitles = false

    var body: some View {
        let label = Label {
            Text(title)
        } icon: {
            NavigationSymbol(name: symbol)
                .contentTransition(.symbolEffect(.replace))
                .feedbackMotion(value: symbol)
        }
        Group {
            if showsTitles && !iconOnly && headerWidth >= 1400 {
                label.labelStyle(.titleAndIcon)
            } else {
                label.labelStyle(.iconOnly)
            }
        }
        .padding(.horizontal, 5)
        .frame(minWidth: WorkspaceLayout.iconButtonSize, minHeight: WorkspaceLayout.iconButtonSize)
        .workspaceNavigationStyle(hovered: hovered && enabled)
        .accessibilityLabel(Text(title))
        .onHover { hovered = $0 }
    }
}

/// The page's completing action: the one prominent toolbar button.
struct PrimaryActionButton: View {
    var title: LocalizedStringResource = "Delete…"
    var symbol = "trash"
    var help: LocalizedStringResource = "Review selected items (⌘⌫)"
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ToolbarLabel(title: title, symbol: symbol)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.delete, modifiers: .command)
        .help(Text(help))
        .disabled(isDisabled)
        .accessibilityIdentifier("page.primaryAction")
    }
}

/// See `View.pageState(isShown:_:)`.
struct PageStateOverlay<Placeholder: View>: ViewModifier {
    let isShown: Bool
    let placeholder: Placeholder

    func body(content: Content) -> some View {
        // Transparent rather than hidden from accessibility: hiding a list that owns toolbar items confuses the
        // accessibility tree. A transparent view is skipped by VoiceOver.
        content
            .allowsHitTesting(!isShown)
            .opacity(isShown ? 0 : 1)
            .overlay {
                if isShown {
                    placeholder
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.identity)
                }
            }
            // Never crossfade a covered empty/permission state into an active scan or its results.
            .animation(nil, value: isShown)
    }
}

/// Shows or hides the details panel (⌃⌘I).
struct InspectorToggle: View {
    @Binding var isPresented: Bool

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            ToolbarLabel(title: isPresented ? "Hide Details" : "Show Details", symbol: "sidebar.trailing")
        }
        .keyboardShortcut("i", modifiers: [.control, .command])
        .help(Text("Show or hide the details of the highlighted item (⌃⌘I)"))
    }
}

/// The bar under a list: what is selected and what removing it frees, or the running action.
struct SelectionStatusBar: View {
    let count: Int
    let bytes: Int64
    var working: LocalizedStringResource?
    var scanned: Date?

    var body: some View {
        HStack(spacing: 8) {
            if let working {
                ProgressView().controlSize(.small)
                Text(working)
            } else {
                SelectionReadout(count: count, bytes: bytes)
                if let scanned {
                    Spacer()
                    Text("Scanned \(scanned.formatted(.relative(presentation: .named)))")
                        .foregroundStyle(.secondary)
                }
            }
            if scanned == nil || working != nil { Spacer() }
        }
        .monospacedDigit()
        .font(.callout)
        .padding(.horizontal, WorkspaceLayout.inset)
        .padding(.vertical, 8)
        .statusBarBackground()
    }
}

extension View {
    /// Shows a page state (Scan prompt, progress, nothing found) over the page's list instead of in its place. The
    /// list stays in the window: replacing it makes macOS rebuild the whole toolbar, which looks like a reload.
    func pageState<Placeholder: View>(isShown: Bool, @ViewBuilder _ placeholder: () -> Placeholder) -> some View {
        modifier(PageStateOverlay(isShown: isShown, placeholder: placeholder()))
    }

}

struct InspectorHeader<Status: View>: View {
    let name: String
    let icon: NSImage?
    @ViewBuilder let status: () -> Status

    var body: some View {
        Section {
            VStack(spacing: TableRowLayout.gap) {
                if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 64, height: 64)
                        .accessibilityHidden(true)
                }
                Text(verbatim: name)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                status()
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// Inspector for one file or folder: icon, name, the page's own details, then the location with Show in Finder.
struct ItemInspector<Details: View>: View {
    let name: String
    let path: String?
    var icon: NSImage?
    @ViewBuilder var details: Details

    var body: some View {
        Form {
            InspectorHeader(name: name, icon: icon ?? path.map { IconCache.shared.icon(forFile: $0) }) {
                EmptyView()
            }
            details
            if let path {
                Section {
                    PathText(path: path)
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
                    } label: {
                        Label("Show in Finder", systemImage: "magnifyingglass")
                    }
                } header: {
                    Text("Location")
                }
            }
        }
        .formStyle(.grouped).workspaceScrolling(.native)
        .accessibilityIdentifier("page.inspector")
    }
}

/// Inspector for several highlighted items: how many, and their size.
struct SelectionTotalsInspector: View {
    let count: Int
    let bytes: Int64?

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Text(count, format: .number)
                } label: {
                    Text("Items")
                }
                if let bytes {
                    LabeledContent {
                        SizeText(bytes: bytes)
                    } label: {
                        Text("Size")
                    }
                }
            }
        }
        .formStyle(.grouped).workspaceScrolling(.native)
        .accessibilityIdentifier("page.inspector")
    }
}

/// Inspector with nothing highlighted.
struct NoSelectionInspector: View {
    var description: LocalizedStringResource = "Select an item to see its details."

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("No Selection")
            } icon: {
                EmptyPageIcon("sidebar.trailing")
            }
        } description: {
            Text(description)
        }
        .accessibilityIdentifier("page.inspector")
    }
}

/// A date in a table cell, or "Unknown" (a word: a lone dash is too thin to read reliably).
struct DateCell: View {
    let date: Date?

    var body: some View {
        if let date, date > .distantPast {
            Text(date, format: .dateTime.year().month(.abbreviated).day())
                .foregroundStyle(Color.supportingText)
        } else {
            Text("Unknown")
                .foregroundStyle(Color.supportingText)
        }
    }
}

/// A name with its Finder icon, for table cells.
struct FileNameCell: View {
    let name: String
    let path: String?
    var icon: NSImage?

    var body: some View {
        // Icon and name side by side rather than one Label: the name's accessibility frame then holds only the text,
        // so a short name is not measured against the colored icon next to it.
        HStack(spacing: TableRowLayout.gap) {
            if let image = icon ?? path.map({ IconCache.shared.icon(forFile: $0) }) {
                Image(nsImage: image)
                    .resizable()
                    .frame(width: TableRowLayout.icon, height: TableRowLayout.icon)
                    .accessibilityHidden(true)
            }
            Text(verbatim: name)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .help(Text(verbatim: path ?? name))
    }
}

/// Show in Finder and Copy Path for a set of files, plus Show Details when the page has an inspector.
struct FileActionsMenu: View {
    let paths: [String]
    var showDetails: (() -> Void)?

    var body: some View {
        if let showDetails {
            Button(action: showDetails) {
                Text("Show Details")
            }
        }
        if !paths.isEmpty {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(filePath: $0) })
            } label: {
                Text("Show in Finder")
            }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
            } label: {
                Text(paths.count == 1 ? "Copy Path" : "Copy Paths")
            }
        }
    }
}
