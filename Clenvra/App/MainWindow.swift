import ClenvraKit
import SwiftUI

struct MainWindow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var destination: WorkspaceDestination
    @Environment(\.openSettings) private var openSettings
    let environment: AppEnvironment

    /// The sidebar shrinks to a strip of icons instead of disappearing (the toolbar button); View › Hide Sidebar
    /// still hides it completely.
    @SceneStorage("sidebar.compact") private var isCompact = false
    @State private var showsSidebar = true
    @Environment(\.layoutDirection) private var direction
    @SceneStorage("sidebar.width") private var sidebarWidth: Double = 206
    @GestureState private var dragOffset: CGFloat = 0
    @State private var windowWidth: CGFloat = 1000
    /// Opens a page from a search result with the query to show there.
    @State private var openBackups = false
    @State private var showBackups = false
    @State private var feedback = OperationFeedback()
    @State private var searchRouter = SearchRouter()
    @State private var navigation = WorkspaceNavigation()

    var body: some View {
        HStack(spacing: WorkspaceLayout.inset) {
            if showsSidebar {
                WorkspaceSidebar(selection: sidebarSelection, compact: isCompact)
                    .frame(width: isCompact ? Self.compactWidth : expandedWidth)
                    .padding(.vertical, 10)
                    .background(WorkspaceLayout.surface, in: .rect(cornerRadius: WorkspaceLayout.radius))
                    .overlay(alignment: .trailing) {
                        if !isCompact { resizeHandle }
                    }
            }
            Group {
                if let selection = destination.section {
                    WorkspacePage(section: selection, environment: environment, select: { destination = .page($0) }) {
                        page(selection)
                    }
                    .id(selection.switcherRoot)
                } else if destination.group == .about {
                    AboutView()
                } else {
                    GroupIntroduction(group: destination.group) { destination = .page($0) }
                        .id(destination.group)
                }
            }
            // The last toolbar slot belongs to the window, even when a nested
            // view contributes actions after Search or there is no search field.
            .overlay {
                Color.clear.allowsHitTesting(false)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            Color.clear.frame(width: WorkspaceLayout.inset + 4, height: 1).accessibilityHidden(true)
                        }.sharedBackgroundVisibility(.hidden)
                    }
            }
            .overlay(alignment: .top) {
                OperationBanner(feedback: feedback)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: feedback.notices.first?.id)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(destination.title))
            .accessibilityIdentifier(
                destination.section.map { "section.\($0.rawValue)" } ?? "intro.\(destination.group.rawValue)"
            )
            .navigationTitle(Text(destination.title))
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            windowWidth = $0
        }
        .focusedSceneValue(\.workspaceSidebar, $showsSidebar)
        .padding(.horizontal, WorkspaceLayout.inset)
        .padding(.bottom, WorkspaceLayout.inset)
        .padding(.top, 2)
        .background(alignment: .top) {
            RoundedRectangle(cornerRadius: WorkspaceLayout.radius)
                .fill(WorkspaceLayout.surface)
                .frame(height: 52)
                .padding(.horizontal, WorkspaceLayout.inset)
                .padding(.top, 38)
                .ignoresSafeArea(.container, edges: .top)
                .allowsHitTesting(false)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 8) {
                    if showsSidebar && !isCompact {
                        Image(nsImage: NSApp.applicationIconImage)
                            .resizable().scaledToFit().frame(width: 34, height: 34)
                            .frame(width: WorkspaceLayout.iconButtonSize)
                            .accessibilityHidden(true)
                        Text(verbatim: "Clenvra").font(.system(size: 17, weight: .bold))
                        Spacer(minLength: 4)
                    }
                    sidebarButton
                        .frame(width: showsSidebar && isCompact ? Self.compactWidth : nil)
                }
                .padding(.leading, showsSidebar && !isCompact ? WorkspaceLayout.inset * 2 - 4 : 0)
                // The native expanded toolbar sizes itself to its tallest item.
                .frame(width: headerSidebarWidth, height: 64, alignment: .trailing)
            }.sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 8) {
                    if destination.section != .overview {
                        Button(action: back) {
                            ToolbarLabel(title: "Back", symbol: "chevron.backward", iconOnly: true)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut("[", modifiers: .command)
                        .accessibilityLabel(Text("Back")).accessibilityIdentifier("page.back")
                        .help("Back")
                        Button {
                            destination = sectionHome
                        } label: {
                            ToolbarLabel(title: "Home", symbol: AppSection.overview.symbol, iconOnly: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Home")).accessibilityIdentifier("page.home")
                        .accessibilityHint(Text(sectionHome.title))
                        .help(Text(sectionHome.title))
                    }
                    Text(destination.title).font(.system(size: 14, weight: .semibold))
                        .lineLimit(1).padding(.trailing, 6)
                }
                .padding(.leading, showsSidebar ? WorkspaceLayout.inset : 8)
                .padding(.trailing, 6)
                .frame(height: 36)
            }.sharedBackgroundVisibility(.hidden)
            ToolbarSpacer(.flexible, placement: .navigation)
            if destination.section == .overview {
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 8) {
                        Button {
                            destination = .page(.activity)
                        } label: {
                            ToolbarLabel(title: "Activity", symbol: AppSection.activity.symbol, iconOnly: true)
                        }.help("Activity").accessibilityLabel(Text("Activity")).accessibilityIdentifier(
                            "overview.activity")
                        Button {
                            openSettings()
                        } label: {
                            ToolbarLabel(title: "Settings", symbol: "gearshape", iconOnly: true)
                        }.help("Settings").accessibilityLabel(Text("Settings")).accessibilityIdentifier(
                            "overview.settings")
                    }.buttonStyle(.plain)
                }.sharedBackgroundVisibility(.hidden)
            } else if let section = destination.section {
                ToolbarItem(placement: .primaryAction) {
                    PageHelp(section: section).id(section)
                }.sharedBackgroundVisibility(.hidden)
            }
        }
        .environment(\.headerWidth, windowWidth - headerSidebarWidth)
        .environment(navigation)
        .environment(feedback)
        .workspaceSheet(
            item: $feedback.details,
            onDismiss: {
                if openBackups {
                    openBackups = false
                    showBackups = true
                }
            }
        ) { notice in
            switch notice.report {
            case .scan(let section, let issues): ScanIssuesSheet(section: section, issues: issues)
            case .cleanup(let summary): CleanupResultSheet(summary: summary, isPreview: false)
            case .tool(let run): ToolRunResultSheet(run: run)
            case .tools(let runs): ToolBatchResultSheet(runs: runs)
            case .homebrew(let result, let output): HomebrewResultSheet(result: result, output: output)
            case .applications(let result, let permanent):
                BatchUninstallResultSheet(result: result, isPermanent: permanent) {
                    openBackups = true
                    feedback.details = nil
                }
            case nil: EmptyView()
            }
        }
        .workspaceSheet(isPresented: $showBackups) {
            AppBackupsSheet(session: environment.appsSession, folder: environment.appBackupFolder)
        }
        .environment(environment)
        .environment(searchRouter)
        .onChange(of: searchRouter.generation) {
            if let section = searchRouter.requestedSection {
                if searchRouter.hasQuery { navigation.enter(section) }
                destination = .page(section)
            }
        }
    }

    private var sectionHome: WorkspaceDestination {
        guard let section = destination.section, section.group != .summary else { return .page(.overview) }
        return .group(section.group)
    }

    private func back() {
        if let section = destination.section, navigation.isOpen(section) {
            navigation.home(section)
        } else {
            destination = sectionHome
        }
    }

    private var expandedWidth: CGFloat { boundedWidth(sidebarWidth + dragOffset) }

    // Navigation items start 4 pt inside the window. Align the toggle's trailing edge
    // with the sidebar and leave the same gutter before Back as between the panels.
    private var headerSidebarWidth: CGFloat {
        guard showsSidebar else { return Self.compactWidth }
        return (isCompact ? Self.compactWidth : expandedWidth) + WorkspaceLayout.inset - 4
    }

    private var sidebarButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) {
                if !showsSidebar {
                    isCompact = false
                    showsSidebar = true
                } else {
                    isCompact.toggle()
                }
            }
        } label: {
            ToolbarLabel(
                title: isCompact || !showsSidebar ? "Expand Sidebar" : "Collapse Sidebar",
                symbol: "sidebar.leading", iconOnly: true)
        }
        .buttonStyle(.plain)
        .help(
            Text(
                isCompact || !showsSidebar
                    ? "Show the sidebar with names" : "Show only icons in the sidebar")
        )
        .accessibilityLabel(
            isCompact || !showsSidebar ? Text("Show the sidebar with names") : Text("Show only icons in the sidebar")
        ).accessibilityIdentifier("sidebar.toggle")
    }

    private static let compactWidth = WorkspaceLayout.iconButtonSize + 2 * WorkspaceLayout.inset
    private func boundedWidth(_ width: CGFloat) -> CGFloat {
        // Keep the same usable table + inspector area as at the minimum window width.
        let reserved: CGFloat = 1000 - 206
        return min(max(206, width), min(320, max(206, windowWidth - reserved)))
    }

    /// Keep the gap draggable without drawing a separator.
    private var resizeHandle: some View {
        let sign: CGFloat = direction == .rightToLeft ? -1 : 1
        return Color.clear
            .frame(width: WorkspaceLayout.inset)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(coordinateSpace: .global)
                    .updating($dragOffset) { value, offset, _ in
                        offset = boundedWidth(sidebarWidth) - sidebarWidth + sign * value.translation.width
                    }
                    .onEnded { value in
                        sidebarWidth = boundedWidth(boundedWidth(sidebarWidth) + sign * value.translation.width)
                    }
            )
            .offset(x: sign * WorkspaceLayout.inset)
            .accessibilityHidden(true)
    }

    /// The sidebar selects a group of sibling pages by its first page; choosing it reopens the page last shown.
    private var sidebarSelection: Binding<AppSection.Group> {
        Binding(
            get: { destination.group },
            set: { destination = $0 == .summary ? .page(.overview) : .group($0) })
    }

    @ViewBuilder private func page(_ section: AppSection) -> some View {
        switch section {
        case .overview:
            OverviewView(environment: environment) { destination in
                if let area = OverviewArea.allCases.first(where: { $0.section == destination }),
                    area.state(in: environment) == .done
                {
                    navigation.enter(destination)
                }
                self.destination = .page(destination)
            }
        case .smartClean:
            RuleReviewView(
                section: .smartClean, session: environment.smartCleanSession,
                introduction: "Review recommendations, then move files to Trash or delete them permanently.",
                exclude: environment.exclude)
        case .cleanup:
            CleanupView(environment: environment) { destination = .page(.browserData) }
        case .browserData:
            BrowserDataView(session: environment.browserDataSession) { [ownership = environment.ownership] in
                ownership.browserState(of: $0)
            }
        case .developer:
            RuleReviewView(
                section: .developer, session: environment.developerSession,
                introduction:
                    "Find Xcode data, simulator caches, package caches and project build folders.",
                exclude: { environment.exclude($0) }
            )
        case .virtualMachines:
            VirtualMachinesView(
                home: environment.home, session: environment.virtualMachinesSession, log: environment.activityLog)
        case .developerTools:
            DeveloperToolsView(session: environment.toolSession)
        case .storage:
            storage(.browser)
        case .diskHealth:
            DiskHealthView()
        case .disks:
            DisksView(session: environment.mountedDisksSession)
        case .largeFiles:
            storage(.largeFiles)
        case .downloads:
            storage(.clutter)
        case .similarPhotos:
            storage(.similarPhotos)
        case .otherClutter:
            storage(.otherClutter)
        case .duplicates:
            DuplicatesView(session: environment.duplicatesSession)
        case .recentItems:
            RecentItemsView(session: environment.recentItemsSession, page: .mac)
                .id(RecentItemsView.Page.mac)
        case .appRecentItems:
            // Its own identity: one table reused for both pages would swap row kinds under SwiftUI and crash it.
            RecentItemsView(session: environment.recentItemsSession, page: .apps)
                .id(RecentItemsView.Page.apps)
        case .applications:
            applications(.installed)
        case .leftovers:
            applications(.leftovers)
        case .extensions:
            applications(.extensions)
        case .startup:
            StartupView(
                session: environment.startupSession, installedApps: environment.installedApps,
                helperNeedsUpdate: environment.helperNeedsUpdate, updateHelper: environment.updateHelper)
        case .processes:
            system(.processes)
        case .security:
            system(.security)
        case .permissions:
            PermissionsView(session: environment.permissionsSession)
        case .snapshots:
            system(.snapshots)
        case .activity:
            ActivityView(session: environment.activitySession)
        }
    }

    private func storage(_ page: StoragePage) -> some View {
        StorageView(
            session: environment.storageSession, similarPhotos: environment.similarPhotosSession, page: page,
            navigate: { destination = .page($0) }
        )
        .id(page)
    }

    private func applications(_ page: ApplicationsPage) -> some View {
        ApplicationsView(
            session: environment.appsSession, plugins: environment.pluginsSession, updates: environment.updateSession,
            checksForUpdates: environment.settings.checksForAppUpdates, backupFolder: environment.appBackupFolder,
            page: page
        )
        .id(page)
    }

    private func system(_ page: SystemView.SystemTab) -> some View {
        SystemView(session: environment.systemSession, snapshots: environment.snapshotsSession, page: page)
            .id(page)
    }
}

private struct WorkspaceSidebar: View {
    @Binding var selection: AppSection.Group
    let compact: Bool
    @State private var hovered: AppSection.Group?
    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(AppSection.Group.allCases.filter { $0 != .about }, id: \.self) { group in
                        if group == .cleanUp {
                            Divider().padding(.horizontal, 12).padding(.vertical, 8)
                        }
                        tile(group).id(group)
                    }
                }
                .padding(.horizontal, 8)
            }.workspaceScrolling()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 6) {
                        Divider().padding(.horizontal, 12)
                        tile(.about)
                    }.padding(.horizontal, 8)
                }
                .onChange(of: selection, initial: true) { _, page in
                    reader.scrollTo(page)
                }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { move(by: -1) }
        .onKeyPress(.downArrow) { move(by: 1) }
    }

    private func tile(_ section: AppSection.Group) -> some View {
        let selected = selection == section
        return Button {
            selection = section
        } label: {
            HStack(spacing: 6) {
                NavigationSymbol(name: section.symbol)
                    .foregroundStyle(selected ? Color.blue : Color.primary)
                    .frame(width: WorkspaceLayout.iconButtonSize, height: WorkspaceLayout.iconButtonSize)
                if !compact {
                    Text(section.title)
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .lineLimit(1).minimumScaleFactor(0.88)
                        .padding(.trailing, 8)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .workspaceNavigationStyle(hovered: hovered == section, selected: selected)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .frame(height: WorkspaceLayout.row)
        .feedbackMotion(value: selected)
        .feedbackMotion(value: hovered == section)
        .onHover { hovered = $0 ? section : (hovered == section ? nil : hovered) }
        .help(Text(section.title))
        .accessibilityLabel(Text(section.title))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("sidebar.\(section.rawValue)")
    }

    private func move(by step: Int) -> KeyPress.Result {
        let all = AppSection.Group.allCases
        guard let current = all.firstIndex(of: selection) else { return .ignored }
        let next = current + step
        guard all.indices.contains(next) else { return .handled }
        selection = all[next]
        return .handled
    }
}

extension FocusedValues {
    @Entry var workspaceSidebar: Binding<Bool>?
}

struct WorkspaceSidebarCommands: Commands {
    @FocusedBinding(\.workspaceSidebar) private var shown

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button {
                shown?.toggle()
            } label: {
                Text(shown == false ? "Show Sidebar" : "Hide Sidebar")
            }
            .keyboardShortcut("s", modifiers: [.control, .command])
            .disabled(shown == nil)
        }
    }
}
