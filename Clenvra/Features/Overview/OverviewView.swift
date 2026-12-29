import AppKit
import ClenvraKit
import SwiftUI

/// Size the dashboard from the detail pane, independent of screen resolution or sidebar width.
struct OverviewLayout {
    let height: CGFloat
    var compact: Bool { height < 636 }
    var spacious: Bool { height >= 830 }
    private var expansion: CGFloat { min(1, max(0, (height - 680) / 235)) }
    var gap: CGFloat { height < 540 ? 4 : compact ? 6 : 8 + (5 * expansion).rounded() }
    var inset: CGFloat { height < 540 ? 4 : compact ? 5 : 7 + (6 * expansion).rounded() }
    var spacing: CGFloat { height < 540 ? 1 : compact ? 2 : 4 + (4 * expansion).rounded() }
    var ring: CGFloat { compact ? 64 : 76 + (16 * expansion).rounded() }
    var chartHeight: CGFloat { compact ? 14 : 18 + (24 * expansion).rounded() }
}

extension View {
    func overviewCard(_ layout: OverviewLayout) -> some View {
        padding(.horizontal, layout.compact ? 12 : 16)
            .padding(.vertical, layout.inset)
            .background {
                RoundedRectangle(cornerRadius: WorkspaceLayout.radius)
                    .fill(WorkspaceLayout.fill)
            }
    }
}

extension EnvironmentValues {
    @Entry var overviewLayout = OverviewLayout(height: 720)
}

/// Mac details, live metrics and read-only scans.
/// Review and removal stay in the destination sections.
struct OverviewView: View {
    @Environment(OperationFeedback.self) private var feedback
    let environment: AppEnvironment
    let navigate: (AppSection) -> Void

    @State private var volumes: [Volume] = []
    @State private var fullDiskAccess = FullDiskAccess.Status.unknown
    @State private var helperUpdateFailed = false
    @State private var showingDisks = false
    @State private var showingRecommendations = false
    @State private var searchText = ""
    @Environment(\.scenePhase) private var phase
    @Environment(SearchRouter.self) private var router: SearchRouter?

    var body: some View {
        let query = AppSearch.normalized(searchText)
        // The results cover the dashboard rather than replace it, so its toolbar and work stay in place.
        dashboard
            .pageState(isShown: !query.isEmpty) {
                OverviewSearchResults(
                    query: query,
                    results: AppSearch.results(
                        for: query, in: OverviewSearchIndex.entries(environment: environment, volumes: volumes)),
                    open: open)
            }
    }

    /// Opens the page a search result belongs to, with the result's text in that page's search field.
    private func open(_ entry: SearchEntry) {
        guard let section = AppSection(rawValue: entry.destination) else { return }
        if section == .overview {
            searchText = ""
        } else if let router {
            router.open(section, query: entry.query)
        } else {
            navigate(section)
        }
    }

    private var dashboard: some View {
        GeometryReader { pane in
            let layout = OverviewLayout(
                height: pane.size.height
                    + (fullDiskAccess == .notGranted ? 0 : 36)
                    - (environment.helperNeedsUpdate ? 90 : 0)
                    - (hasScanned ? 24 : 0))
            // Allow overflow for large accessibility text without clipping controls.
            ScrollView {
                VStack(spacing: layout.gap) {
                    if fullDiskAccess == .notGranted { fullDiskAccessNote(layout) }
                    MacHeader(volume: startupVolume) {
                        Button {
                            navigate(.smartClean)
                        } label: {
                            Label("Smart Clean", systemImage: AppSection.smartClean.symbol)
                        }
                        .controlSize(layout.compact ? .regular : .large)
                        .accessibilityIdentifier("overview.smartClean")
                        if hasUnscannedAreas {
                            Button {
                                startScan(rescan: false)
                            } label: {
                                Label("Scan Everything", systemImage: "viewfinder").padding(.horizontal, 6)
                            }
                            .controlSize(layout.compact ? .regular : .large)
                            .buttonStyle(.borderedProminent)
                            .disabled(isScanning)
                            .accessibilityIdentifier("overview.scanEverything")
                        }
                    }
                    MacDashboard(
                        session: environment.systemSession,
                        volume: startupVolume, navigate: navigate)
                    OverviewScanList(environment: environment, navigate: navigate) {
                        if hasScanned && (!isScanning || !recommendations.isEmpty) {
                            Button("Recommendations", systemImage: "list.bullet") { showingRecommendations = true }
                                .controlSize(.small)
                                .accessibilityIdentifier("overview.showRecommendations")
                                .popover(isPresented: $showingRecommendations) {
                                    recommendationsSection
                                }
                        }
                    }
                    .overviewCard(layout)
                    if environment.helperNeedsUpdate { helperUpdateNote }
                }
                .frame(maxWidth: .infinity, minHeight: pane.size.height)
                .environment(\.overviewLayout, layout)
            }.workspaceScrolling()
                .scrollBounceBehavior(.basedOnSize)
        }
        .pageSearch(text: $searchText, prompt: "Search Clenvra", section: .overview)
        .workspaceToolbar {
            if volumes.contains(where: { ($0.isRealDisk && !$0.isRoot) || $0.kind == .diskImage }) {
                WorkspaceToolbarItem(placement: .primaryAction) {
                    Button {
                        showingDisks = true
                    } label: {
                        ToolbarLabel(title: "Mounted Disks", symbol: "externaldrive")
                    }
                    .popover(isPresented: $showingDisks) {
                        AppPopover(title: Text("Mounted Disks"), identifier: "overview.disks") {
                            disks
                        }
                    }
                }
            }
            WorkspaceToolbarItem(placement: .primaryAction) {
                Button {
                    startScan(rescan: true)
                } label: {
                    ToolbarLabel(title: "Rescan", symbol: "arrow.clockwise")
                }
                .keyboardShortcut("r")
                .disabled(isScanning || !hasScanned)
                .accessibilityIdentifier("overview.rescan")
            }
        }
        .task(id: phase) {
            if volumes.isEmpty || phase == .active { await refreshVolumes() }
        }
        .task(id: phase) {
            guard phase != .background else { return }
            // Recheck immediately on return from Settings, even if the previous check was granted.
            while !Task.isCancelled {
                let status = await FullDiskAccess.currentStatus(home: environment.home)
                guard !Task.isCancelled else { return }
                fullDiskAccess = status
                guard status == .notGranted else { return }
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    // MARK: - Disks

    private var disks: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(volumes.filter { $0.isRealDisk && !$0.isRoot }) { volume in
                VolumeRow(volume: volume)
                    .popoverGroup()
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("overview.volume")
            }
            // Disk images (installers and the like) are not disks you own; they are listed on their own page.
            let images = volumes.filter { $0.kind == .diskImage }.count
            if images > 0 {
                Button {
                    showingDisks = false
                    navigate(.disks)
                } label: {
                    Label {
                        if images == 1 {
                            Text("1 disk image is mounted")
                        } else {
                            Text("\(images) disk images are mounted")
                        }
                    } icon: {
                        Image(systemName: "externaldrive.badge.plus")
                    }
                }
                .buttonStyle(.link)
                .popoverGroup()
                .accessibilityIdentifier("overview.diskImages")
            }
        }
    }

    private var startupVolume: Volume? { volumes.first(where: \.isRoot) }

    private func refreshVolumes() async {
        volumes = await Task.detached { VolumeInventory.mountedVolumes() }.value
    }

    // MARK: - Scan Everything

    private var areaStates: [OverviewArea.State] { OverviewArea.allCases.map { $0.state(in: environment) } }
    private var isScanning: Bool { areaStates.contains(.running) }
    private var hasScanned: Bool { areaStates.contains(.done) }
    private var hasUnscannedAreas: Bool { areaStates.contains(.notRun) }

    /// Runs the areas that have not run yet, or every idle area on Rescan, all at once.
    private func startScan(rescan: Bool) {
        let areas = OverviewArea.allCases.filter { area in
            let state = area.state(in: environment)
            return rescan ? state == .done || state == .notRun : state == .notRun
        }
        guard !areas.isEmpty else { return }
        Task {
            await OverviewArea.run(areas, in: environment)
            let unfinished = areas.filter { $0.state(in: environment) != .done }.map {
                ScanIssue(source: String(localized: $0.title), reason: String(localized: "Scan incomplete"))
            }
            let completed = areas.count - unfinished.count
            let scans = areas.compactMap { area -> CleanupSession? in
                switch area {
                case .cleanup: environment.cleanupSession
                case .developer: environment.developerSession
                default: nil
                }
            }
            let groups = scans.flatMap(\.groups)
            let items = groups.flatMap(\.candidates)
            if groups.isEmpty {
                feedback.show(
                    completed == areas.count ? .success : .partial,
                    completed == areas.count ? "Scan complete" : "Scan incomplete",
                    String(localized: "\(completed) areas scanned"),
                    report: unfinished.isEmpty ? nil : .scan(.overview, unfinished))
            } else {
                feedback.scan(
                    .overview, count: items.count, bytes: items.reduce(0) { $0 + $1.reclaimableSize },
                    skipped: unfinished + ScanIssue.rules(groups))
            }
            await refreshVolumes()
        }
    }

    // MARK: - Recommendations

    private var recommendations: [OverviewRecommendations.Recommendation] {
        OverviewRecommendations.make(OverviewInputs.make(environment: environment, startupVolume: startupVolume))
    }

    private var recommendationsSection: some View {
        let items = recommendations
        return AppPopover(title: Text("Recommendations"), identifier: "overview.recommendations") {
            if items.isEmpty {
                Label("Nothing needs your attention right now.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        if item.id != items.first?.id {
                            Divider().padding(.leading, PopoverRow.textInset)
                        }
                        OverviewRecommendationRow(recommendation: item, tool: tool(for: item)) { section in
                            showingRecommendations = false
                            navigate(section)
                        }
                    }
                }
                .popoverGroup(verticalInset: 3)
                .accessibilityIdentifier("overview.recommendations")
            }
        }
    }

    private func tool(for tile: OverviewRecommendations.Recommendation) -> ToolStorage? {
        guard case .toolCommand(let id, _, _) = tile.kind else { return nil }
        return environment.toolSession?.rows.first { $0.id == id }
    }

    // MARK: - Access and updates

    private var helperUpdateNote: some View {
        notice(symbol: "arrow.triangle.2.circlepath", title: "The system helper needs an update") {
            Text(
                "It is from another version of Clenvra or is not answering, so system cleanup, Uninstall’s system files and changes for all users are off until it is updated. macOS may ask you to approve it again."
            )
            if helperUpdateFailed {
                Text("macOS did not update the helper. Make sure Clenvra is in the Applications folder.")
                    .foregroundStyle(.red)
            }
        } action: {
            Button("Update Helper") {
                Task { helperUpdateFailed = !(await environment.updateHelper()) }
            }
            .accessibilityIdentifier("overview.updateHelper")
        }
    }

    private func fullDiskAccessNote(_ layout: OverviewLayout) -> some View {
        notice(symbol: "exclamationmark.triangle.fill", title: "Full Disk Access is off", tint: .orange) {
            if !layout.compact {
                Text("Scans skip protected folders. Allow access to include Safari and Mail data.")
            }
        } action: {
            if let url = FullDiskAccess.settingsURL {
                Button("Open Privacy Settings…") { NSWorkspace.shared.open(url) }
                    .accessibilityIdentifier("overview.fullDiskAccess")
            }
        }
        .padding(.vertical, layout.spacious ? 10 : 5)
        .background(.orange.opacity(0.10), in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.orange.opacity(0.32)) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview.fullDiskAccessAlert")
    }

    private func notice(
        symbol: String, title: LocalizedStringResource, tint: Color = .secondary,
        @ViewBuilder details: () -> some View, @ViewBuilder action: () -> some View
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                details()
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            action().fixedSize()
        }
        .padding(.horizontal, 16)
    }
}

/// Collects the plain totals the recommendation model ranks.
@MainActor
enum OverviewInputs {
    static func make(environment: AppEnvironment, startupVolume: Volume?) -> OverviewRecommendations.Input {
        var input = OverviewRecommendations.Input()
        var reviewCandidates: [(CleanupCandidate, OverviewRecommendations.Destination)] = []
        for (session, destination) in [
            (environment.cleanupSession, OverviewRecommendations.Destination.cleanup),
            (environment.developerSession, .developer),
        ] where session.phase == .ready {
            let totals = OverviewRecommendations.Input.Totals(
                bytes: session.selectedBytes, count: session.selectedCount)
            if destination == .cleanup { input.cleanup = totals } else { input.developer = totals }
            for candidate in session.groups.flatMap(\.candidates)
            where candidate.status == .available && !candidate.isSelectedByDefault {
                reviewCandidates.append((candidate, destination))
            }
        }
        if let largest = reviewCandidates.max(by: { $0.0.reclaimableSize < $1.0.reclaimableSize }) {
            input.largestReviewItem = .init(
                name: largest.0.name, bytes: largest.0.reclaimableSize, destination: largest.1)
        }
        if let tools = environment.toolSession, tools.phase == .ready {
            input.tools = tools.rows.map {
                .init(id: $0.id, name: $0.tool, bytes: $0.size, command: $0.cleanup?.summary)
            }
        }
        input.startupProblemCount = environment.startupSession.problemCount
        input.securityAttentionCount = environment.systemSession.securityChecks.count { $0.status == .attention }
        if let volume = startupVolume {
            input.freeSpaceRatio = volume.freeRatio
        }
        return input
    }
}

extension OverviewRecommendations.Destination {
    var section: AppSection {
        switch self {
        case .storage: .storage
        case .cleanup: .cleanup
        case .developer: .developer
        case .startup: .startup
        case .system: .security
        }
    }
}
