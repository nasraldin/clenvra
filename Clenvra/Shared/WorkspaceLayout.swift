import ClenvraKit
import SwiftUI

extension EnvironmentValues {
    @Entry var headerWidth: CGFloat = .infinity
}

enum WorkspaceLayout {
    static let iconButtonSize: CGFloat = 36
    static let inset: CGFloat = 16
    static let gap: CGFloat = 12
    static let radius: CGFloat = 16
    static let row: CGFloat = 40
    static let bar: CGFloat = 46
    static var surface: some ShapeStyle {
        LinearGradient(
            colors: [fill, Color.instrument.opacity(0.09)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static let fill = Color.primary.opacity(0.045)
}

extension View {
    func workspaceNavigationStyle(hovered: Bool, selected: Bool = false) -> some View {
        foregroundStyle(.primary)
            .background(Color.primary.opacity(selected ? 0.16 : hovered ? 0.09 : 0), in: Capsule())
            .contentShape(Capsule())
    }

    func workspaceCard() -> some View {
        modifier(WorkspaceCard())
    }

    func workspacePanel() -> some View {
        background(WorkspaceLayout.fill, in: .rect(cornerRadius: WorkspaceLayout.radius))
    }

    func workspaceBar() -> some View {
        padding(.horizontal, WorkspaceLayout.inset)
            .padding(.vertical, 8)
            .frame(minHeight: WorkspaceLayout.bar)
            .background(Color.primary.opacity(0.025))
    }
}

/// The single body surface for every destination, including its introduction and results.
struct WorkspacePage<Content: View>: View {
    @Environment(OperationFeedback.self) private var feedback
    @Environment(WorkspaceNavigation.self) private var navigation
    @State private var narrowTable = false
    let section: AppSection
    let environment: AppEnvironment
    let select: @MainActor @Sendable (AppSection) -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: WorkspaceLayout.gap) {
            // Keep introduction content on the same baseline with or without a page switcher.
            if section.siblings.count > 1 {
                WorkspaceSwitcher(section: section, select: select)
            } else if !navigation.isOpen(section) {
                Color.clear.frame(height: WorkspaceSwitcher.height).accessibilityHidden(true)
            }
            if navigation.isOpen(section) {
                WorkspaceSummary(section: section, environment: environment)
                content().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(\.narrowTable, narrowTable)
                    .disabled(feedback.removalTitle != nil)
                    .opacity(feedback.removalTitle == nil ? 1 : 0)
                    .accessibilityHidden(feedback.removalTitle != nil)
                    .overlay {
                        if let title = feedback.removalTitle {
                            ScanProgressPage(title, symbol: "trash")
                                .accessibilityIdentifier("review.removing")
                        }
                    }
                    .onPreferenceChange(NarrowTablePreference.self) { narrowTable = $0 }
            } else {
                WorkspaceIntroduction(section: section, environment: environment)
                    .id(section)
            }
        }
        .workspaceBody()
    }

}

private struct WorkspaceSwitcher: View {
    static let height: CGFloat = 48
    private static let inset: CGFloat = 6
    let section: AppSection
    let select: @MainActor @Sendable (AppSection) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            tabs(limit: section.siblings.count)
            if section.siblings.count > 3 {
                tabs(limit: 3)
                tabs(limit: 2)
            }
        }
        .padding(Self.inset)
        .background(Color.primary.opacity(0.09), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(section.switcherRoot.shortTitle))
        .accessibilityIdentifier("page.switcher")
    }

    // Keep the active tool visible even when it was selected from More.
    private func tabs(limit: Int) -> some View {
        let pages = section.siblings
        let leading = pages.prefix(limit - 1)
        let last = pages.prefix(limit).contains(section) ? pages[limit - 1] : section
        let visible = Array(leading) + [last]
        let overflow = pages.filter { !visible.contains($0) }
        return HStack(spacing: 4) {
            ForEach(visible) { page in
                Button {
                    select(page)
                } label: {
                    HStack(spacing: 8) {
                        NavigationSymbol(name: page.symbol)
                            .foregroundStyle(Color.instrument)
                        Text(page.switcherTitle)
                    }
                }
                .buttonStyle(SwitcherButtonStyle(selected: page == section))
                .accessibilityLabel(Text(page.title))
                .accessibilityAddTraits(page == section ? .isSelected : [])
                .accessibilityIdentifier("switcher.\(page.rawValue)")
                .help(Text(page.title))
            }
            if !overflow.isEmpty {
                Menu {
                    ForEach(overflow) { page in
                        Button {
                            select(page)
                        } label: {
                            Label {
                                Text(page.title)
                            } icon: {
                                Image(systemName: page.symbol)
                            }
                        }.accessibilityIdentifier("switcher.\(page.rawValue)")
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text("More")
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                    }
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(SwitcherButtonStyle(selected: false))
                .accessibilityIdentifier("switcher.more")
            }
        }
        .fixedSize()
    }

    private struct SwitcherButtonStyle: ButtonStyle {
        let selected: Bool
        @State private var hovered = false

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? Color.instrument : Color.primary)
                .padding(.horizontal, 18)
                .frame(height: height - 2 * inset)
                .background(
                    selected ? Color(nsColor: .textBackgroundColor) : Color.primary.opacity(hovered ? 0.08 : 0),
                    in: Capsule()
                )
                .contentShape(Capsule())
                .opacity(configuration.isPressed ? 0.75 : 1)
                .onHover { hovered = $0 }
                .feedbackMotion(value: hovered)
        }
    }
}

/// A live summary of the inventory, kept separate from filtered rows and the destructive action footer.
private struct WorkspaceSummary: View {
    @Environment(OperationFeedback.self) private var feedback
    let section: AppSection
    let environment: AppEnvironment

    var body: some View {
        switch section {
        case .processes:
            if let health = environment.systemSession.health {
                SummaryStrip {
                    SummaryMetric(
                        "CPU Load", "cpu",
                        (health.cpuLoadPercent / 100).formatted(.percent.precision(.fractionLength(1))))
                    SummaryMetric(
                        "Memory", "memorychip",
                        Int64(health.usedMemory).formatted(.byteCount(style: .memory, spellsOutZero: false)))
                    SummaryMetric(
                        "Swap Used", "internaldrive",
                        Int64(health.swapUsed).formatted(.byteCount(style: .memory, spellsOutZero: false)))
                }
            }
        case .activity:
            let operations = environment.activitySession.operations
            if let last = operations.first {
                SummaryStrip {
                    SummaryMetric("Operations", "clock.arrow.circlepath", operations.count)
                    SummaryMetric(
                        "Last Activity", "calendar", last.date.formatted(date: .abbreviated, time: .shortened))
                }
            }
        case .smartClean, .cleanup, .developer:
            let scan =
                section == .smartClean
                ? environment.smartCleanSession
                : section == .cleanup ? environment.cleanupSession : environment.developerSession
            if case .scanning = scan.phase {
                EmptyView()
            } else if !scan.groups.isEmpty {
                SummaryStrip {
                    if section == .smartClean {
                        SummaryMetric(
                            "Recommended", "wand.and.stars",
                            scan.recommendedBytes.formatted(.byteCount(style: .file, spellsOutZero: false)))
                        SummaryMetric("Selected", "checkmark.circle", scan.selectedCount)
                    } else {
                        SummaryMetric("Categories", "square.grid.2x2", scan.groups.count)
                        SummaryMetric("Items", "doc.on.doc", scan.groups.reduce(0) { $0 + $1.candidates.count })
                    }
                    let count = scan.groups.reduce(0) { $0 + $1.skipped.count }
                    if count > 0 {
                        Button {
                            feedback.openSkipped(section, issues: ScanIssue.rules(scan.groups))
                        } label: {
                            SummaryMetric("Skipped", "chevron.right.circle", count)
                        }
                        .buttonStyle(.plain)
                        .help("Details")
                        .accessibilityIdentifier("scan.skipped")
                    } else {
                        SummaryMetric("Skipped", "minus.circle", 0)
                    }
                }
            }
        case .virtualMachines:
            let scan = environment.virtualMachinesSession
            if scan.phase == .ready && !scan.machines.isEmpty {
                let machines = scan.machines
                let size = machines.compactMap(\.allocated).reduce(0, +)
                SummaryStrip {
                    SummaryMetric("Items", "desktopcomputer", machines.count)
                        .help("Machines and disks")
                        .accessibilityIdentifier("virtualMachines.count")
                    SummaryMetric("Running", "play.circle", machines.filter { $0.state == .running }.count)
                    SummaryMetric("Allocated", "internaldrive", size.formatted(.byteCount(style: .file)))
                        .help("Allocated space may include shared blocks.")
                }
            }
        case .developerTools:
            if let tools = environment.toolSession, tools.phase != .inspecting, !tools.rows.isEmpty {
                SummaryStrip {
                    SummaryMetric("Categories", "square.grid.2x2", Set(tools.rows.map(\.category)).count)
                    SummaryMetric("Tool Stores", "terminal", tools.rows.count)
                    SummaryMetric("Selected", "checkmark.circle", tools.checked.count)
                }
            }
        case .applications:
            let apps = environment.appsSession
            if !apps.apps.isEmpty {
                SummaryStrip {
                    SummaryMetric("Installed", "square.grid.2x2", apps.apps.count)
                    SummaryMetric("Selected", "checkmark.circle", apps.checked.count)
                }
            }
        case .extensions:
            let plugins = environment.pluginsSession
            if plugins.phase != .scanning && !plugins.groups.isEmpty {
                SummaryStrip {
                    SummaryMetric("Categories", "square.grid.2x2", plugins.groups.count)
                    SummaryMetric(
                        "Extensions", "puzzlepiece.extension", plugins.groups.reduce(0) { $0 + $1.items.count })
                    SummaryMetric("Selected", "checkmark.circle", plugins.selectedCount)
                }
            }
        case .startup:
            let startup = environment.startupSession
            if startup.hasLoaded {
                SummaryStrip {
                    SummaryMetric("Startup Items", "power.circle", startup.items.count)
                    SummaryMetric("Missing Programs", "questionmark.folder", startup.problemCount)
                }
            }
        case .permissions:
            let grants = environment.permissionsSession.grants
            if !grants.isEmpty {
                SummaryStrip {
                    SummaryMetric("Permissions", "hand.raised", grants.count)
                    SummaryMetric("Services", "lock.shield", Set(grants.map(\.service)).count)
                }
            }
        case .duplicates:
            let scan = environment.duplicatesSession
            if !scan.groups.isEmpty {
                SummaryStrip {
                    SummaryMetric("Duplicate Groups", "square.on.square", scan.groups.count)
                    SummaryMetric("Folders to Search", "folder", scan.roots.count)
                    SummaryMetric("Unreadable", "exclamationmark.triangle", scan.unreadableCount)
                }
            }
        case .similarPhotos:
            let photos = environment.similarPhotosSession
            if !photos.groups.isEmpty || !photos.lowQualityPhotos.isEmpty {
                SummaryStrip {
                    SummaryMetric("Similar Groups", "photo.on.rectangle", photos.groups.count)
                    SummaryMetric("Blurry or Dark", "camera.aperture", photos.lowQualityPhotos.count)
                }
            }
        case .disks:
            let disks = environment.mountedDisksSession
            if !disks.images.isEmpty || !disks.drives.isEmpty || !disks.network.isEmpty {
                SummaryStrip {
                    SummaryMetric("Disk Images", "opticaldisc", disks.images.count)
                    SummaryMetric("Drives", "externaldrive", disks.drives.count)
                    SummaryMetric("Network", "network", disks.network.count)
                }
            }
        default: EmptyView()
        }
    }
}

struct SummaryStrip<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        HStack(spacing: WorkspaceLayout.gap, content: content)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SummaryMetric: View {
    let title: LocalizedStringResource
    let symbol: String
    let value: String

    init(_ title: LocalizedStringResource, _ symbol: String, _ value: String) {
        self.title = title
        self.symbol = symbol
        self.value = value
    }

    init(_ title: LocalizedStringResource, _ symbol: String, _ value: Int) {
        self.init(title, symbol, value.formatted())
    }

    var body: some View {
        HStack(spacing: 10) {
            PopoverRow.icon(symbol)
            Text(title).font(.headline).minimumScaleFactor(0.91)
            Spacer(minLength: 2)
            Text(verbatim: value).font(.title3.weight(.semibold)).monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 52, maxHeight: .infinity)
        .workspacePanel()
        .accessibilityElement(children: .combine)
    }
}

private struct WorkspaceCard: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background(
                Color.white.opacity(scheme == .dark ? 0.065 : 1), in: .rect(cornerRadius: WorkspaceLayout.radius)
            )
            .shadow(color: .black.opacity(0.07), radius: 8, y: 2)
    }
}

extension View {
    /// Keep native commands and overflow behavior without stretching the system glass to the full header height.
    func workspaceToolbar<Actions: ToolbarContent>(@ToolbarContentBuilder actions: () -> Actions) -> some View {
        toolbar { actions().sharedBackgroundVisibility(.hidden) }
    }
}

struct WorkspaceToolbarGroup<Actions: View>: ToolbarContent {
    @ViewBuilder let actions: () -> Actions

    var body: some ToolbarContent {
        ToolbarItemGroup {
            Group(content: actions).workspaceHeaderAction()
        }
    }
}

struct WorkspaceToolbarItem<Action: View>: ToolbarContent {
    var placement: ToolbarItemPlacement = .automatic
    @ViewBuilder let action: () -> Action

    var body: some ToolbarContent {
        ToolbarItem(placement: placement) {
            action().workspaceHeaderAction()
        }
    }
}

extension View {
    fileprivate func workspaceHeaderAction() -> some View {
        buttonStyle(.plain)
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .padding(.leading, 8)
    }
}

extension View {
    func workspaceBody() -> some View {
        self
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.hard, for: .top)
            .workspaceStyle()
            // This is the only outer inset for page content, including scrollable results.
            .padding(WorkspaceLayout.inset)
            .background(WorkspaceLayout.surface)
            .clipShape(.rect(cornerRadius: WorkspaceLayout.radius))
    }

}
