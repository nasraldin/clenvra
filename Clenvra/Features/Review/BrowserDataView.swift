import AppKit
import ClenvraKit
import SwiftUI

struct BrowserDataView: View {
    @Environment(OperationFeedback.self) private var feedback
    let session: BrowserDataSession
    /// Whether a browser is open; read once per scan, off the main thread.
    let ownerState: @Sendable (String) -> OwnerState

    @State private var ownerStates: [Browser: OwnerState] = [:]
    private struct Request: Identifiable {
        let id = UUID()
        let items: [BrowserDataItem]
    }
    @State private var request: Request?
    @Environment(AppEnvironment.self) private var environment
    @State private var diskAccess = FullDiskAccess.Status.unknown

    private var expansion = ExpandedGroups("browserData", opensByDefault: false)
    @State private var scanTask: Task<Void, Never>?
    @State private var installed: [Browser: NSImage] = [:]

    @State private var searchText = ""

    private var content: some View {
        VStack(spacing: 0) {
            switch session.phase {
            case .idle:
                ScanPrompt(
                    section: .browserData, description: "Review browsing records and clear temporary files.",
                    buttonTitle: "Scan Browsers", action: start)
            case .scanning:
                ScanProgressPage(
                    title: Text("Scanning your browsers…"),
                    fraction: Double(session.completedBrowsers) / Double(session.browsers.count),
                    stopTitle: "Cancel",
                    stop: scanTask == nil
                        ? nil
                        : {
                            cancel()
                            feedback.show(.cancelled, "Scan cancelled", String(localized: AppSection.browserData.title))
                        }
                ) { EmptyView() }
            case .cleaning:
                ScanProgressPage("Removing selected items…", symbol: "trash")
            case .ready:
                results
                footer
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if session.phase == .ready { Task { await refreshOwnerStates() } }
        }
        .onDisappear {
            cancel()
            clearSelection()
        }
    }

    var body: some View {
        content
            .pageSearch(text: $searchText, prompt: "Search Browsers", section: .browserData)
            .workspaceToolbar { toolbar }
            .workspaceSheet(item: $request) { review in
                ConfirmBrowserDataSheet(items: review.items, icons: installed) { mode in
                    request = nil
                    Task { await clean(review, mode: mode) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("browserData")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        WorkspaceToolbarGroup {
            Button(action: start) {
                ToolbarLabel(title: session.phase == .idle ? "Scan Browsers" : "Rescan", symbol: "arrow.clockwise")
            }
            .keyboardShortcut("r")
            .disabled(session.phase == .scanning || session.phase == .cleaning)

            ExpandAllButton(allExpanded: expansion.allBinding(browsers.map(\.rawValue)))
                .disabled(session.phase != .ready || browsers.isEmpty)
        }
    }

    private func start() {
        guard scanTask == nil else { return }
        scanTask = Task {
            await rescan()
            scanTask = nil
        }
    }

    private func cancel() { scanTask?.cancel() }

    private var results: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text("Review browser data").font(.title.bold())
                Text("Removing cookies or site data signs you out of websites.").foregroundStyle(Color.supportingText)
            }.padding(.bottom, WorkspaceLayout.gap)
            if session.skipped.contains(where: { $0.reason == .permissionDenied }) {
                HStack {
                    Text("If you changed access, quit and reopen Clenvra before scanning again.")
                    if diskAccess == .notGranted, let url = FullDiskAccess.settingsURL {
                        Button("Open Privacy & Security") { NSWorkspace.shared.open(url) }
                    }
                }.font(.callout).padding(.bottom, 8)
            }
            Divider()
            if browsers.isEmpty && !searchText.isEmpty {
                EmptySearchPage(query: searchText)
            } else if browsers.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("No browser data found")
                    } icon: {
                        PageSuccessMark()
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(browsers, id: \.self) { browser in
                            if browser != browsers.first { Divider().padding(.leading, 40) }
                            browserRow(browser)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(Text("Browser Cleanup"))
                }.workspaceScrolling()
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func browserRow(_ browser: Browser) -> some View {
        let items = session.groups.filter { $0.browser == browser }.flatMap(\.items)
        let available = items.filter { $0.status == .available }
        let bindings = available.map { item in
            Binding(
                get: { session.selection.contains(item.path) },
                set: { value in
                    if session.selection.contains(item.path) != value { session.toggle(item.path) }
                })
        }
        let expanded = expansion.binding(browser.rawValue) { browsers.map(\.rawValue) }
        let open = expanded.wrappedValue
        let issues = skipped(for: browser)
        let hasProfiles = session.profiles.contains { $0.browser == browser }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: TableRowLayout.gap) {
                TableDisclosureButton(name: Text(verbatim: browser.displayName), expanded: expanded)
                    .accessibilityIdentifier("browserData.details." + browser.rawValue)
                TableCheck(label: Text(verbatim: browser.displayName), checks: bindings)
                    .accessibilityIdentifier("browserData.select." + browser.rawValue)
                BrowserIcon(image: installed[browser], size: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: browser.displayName).font(.headline)
                    if items.isEmpty {
                        Text(
                            issues.isEmpty
                                ? "Nothing found"
                                : issues.contains { $0.reason == .permissionDenied }
                                    ? "Access limited" : "Some items skipped"
                        ).foregroundStyle(Color.supportingText)
                    } else {
                        HStack(spacing: 6) {
                            Text("\(items.count) items")
                            Text(verbatim: "·")
                            SizeText(bytes: items.reduce(0) { $0 + $1.candidate.reclaimableSize })
                        }.foregroundStyle(Color.supportingText)
                    }
                }
                Spacer()
            }.frame(minHeight: 46)
            BrowserNotes(
                browser: browser, skipped: open ? issues : [], isBlocked: isBlocked(browser),
                ownerState: ownerStates[browser], rescan: start
            )
            .padding(.leading, TableRowLayout.indent)
            if !open && issues.contains(where: { $0.reason == .permissionDenied }) && !items.isEmpty {
                Label("Access limited", systemImage: "lock").foregroundStyle(Color.supportingText).font(.callout)
                    .padding(
                        .leading, 34)
            }
            if open && (!items.isEmpty || hasProfiles) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(profiles(of: browser)) { profile in
                        if showsProfileNames(of: browser) {
                            Text(verbatim: profile.profile.name).font(.headline).foregroundStyle(Color.supportingText)
                        }
                        if profile.groups.isEmpty { Text("Nothing found").foregroundStyle(Color.supportingText) }
                        ForEach(profile.groups) { group in
                            BrowserDataRow(group: group, session: session).frame(minHeight: 42)
                            if group.id != profile.groups.last?.id { Divider() }
                        }
                    }
                }.padding(14).workspacePanel().padding(.leading, TableRowLayout.indent)
            }
        }.padding(.vertical, 10)
    }

    private var footer: some View {
        SelectionFooter(
            title: presetTitle, count: session.selectedCount, bytes: session.selectedBytes,
            menuID: "browserData.presets", deleteID: "browserData.remove",
            review: { request = Request(items: selectedItems) },
            options: {
                Button("Recommended Selection") { apply(.recommended) }.disabled(
                    !session.items.contains { $0.status == .available && $0.dataType == .caches })
                Divider()
                Button("Select All") { apply(.all) }
                Button("Select None") { session.select(.none) }
            })
    }

    private func apply(_ preset: BrowserDataSession.Preset) {
        searchText = ""
        session.select(preset)
    }

    private var presetTitle: LocalizedStringResource {
        let available = session.items.filter { $0.status == .available }
        if session.selection.isEmpty { return "Select None" }
        if session.selection == Set(available.filter { $0.dataType == .caches }.map(\.path)) {
            return "Recommended Selection"
        }
        return session.selectedCount == available.count ? "Select All" : "Custom Selection"
    }

    // MARK: - Data

    /// Show discovered profiles, cleanup data and scan issues. Installation alone is insufficient.
    private var browsers: [Browser] {
        let query = AppSearch.normalized(searchText)
        return session.browsers.filter { browser in
            let profiles = session.profiles.filter { $0.browser == browser }
            let groups = session.groups.filter { $0.browser == browser }
            guard !profiles.isEmpty || !groups.isEmpty || !skipped(for: browser).isEmpty else { return false }
            let names = profiles.map(\.name) + groups.map { String(localized: $0.dataType.title) }
            return query.isEmpty || AppSearch.matches(query, any: [browser.displayName] + names)
        }
    }

    private func profiles(of browser: Browser) -> [ProfileGroups] {
        var result = session.profiles.filter { $0.browser == browser }.map { ProfileGroups(profile: $0, groups: []) }
        for group in session.groups where group.browser == browser {
            if let index = result.firstIndex(where: { $0.profile == group.profile }) {
                result[index].groups.append(group)
            } else {
                result.append(ProfileGroups(profile: group.profile, groups: [group]))
            }
        }
        return result.map { profile in
            var profile = profile
            profile.groups.sort { $0.dataType.order < $1.dataType.order }
            return profile
        }
    }

    private func showsProfileNames(of browser: Browser) -> Bool {
        let profiles = profiles(of: browser).map(\.profile)
        return profiles.count > 1 || profiles.contains { $0.name != browser.displayName }
    }

    private func skipped(for browser: Browser) -> [SkippedPath] {
        session.issues[browser] ?? []
    }

    /// Safari sync can hold individual files after quit. Only mark those rows as in use.
    private func isBlocked(_ browser: Browser) -> Bool {
        if browser == .safari && ownerStates[browser] == .notRunning { return false }
        return session.groups.contains { group in
            group.browser == browser && group.items.contains { $0.status == .inUse }
        }
    }

    private var selectedItems: [BrowserDataItem] {
        session.items.filter { session.selection.contains($0.path) }
    }

    // MARK: - Actions

    private func rescan() async {
        guard session.phase == .idle || session.phase == .ready else { return }
        clearSelection()
        environment.ownership.invalidateProcesses()
        await session.scan()
        guard !Task.isCancelled else { return }
        feedback.scan(
            .browserData, count: session.items.count,
            bytes: session.items.reduce(0) { $0 + $1.candidate.reclaimableSize },
            skipped: session.skipped.map { ScanIssue($0) })
        // The engine keeps earlier choices that are still available; this screen never carries a choice over.
        clearSelection()
        await refreshOwnerStates()
    }

    private func clean(_ review: Request, mode: DeletionMode) async {
        guard session.phase == .ready, !review.items.isEmpty, review.items == selectedItems else {
            feedback.show(.failure, "Cleanup failed", String(localized: "The selection changed. Review it again."))
            return
        }
        let summary = await feedback.removing { await session.clean(mode: mode) }
        clearSelection()
        await refreshOwnerStates()
        feedback.cleanup(summary)
    }

    private func clearSelection() {
        session.select(.none)
    }

    private func refreshOwnerStates() async {
        diskAccess = await FullDiskAccess.currentStatus(home: environment.home)
        let browsers = session.browsers
        installed.removeAll()
        for browser in browsers {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleIdentifier) {
                installed[browser] = IconCache.shared.icon(forFile: url.path(percentEncoded: false))
            }
        }
        let ownerState = ownerState
        ownerStates = await Task.detached {
            Dictionary(uniqueKeysWithValues: browsers.map { ($0, ownerState($0.bundleIdentifier)) })
        }.value
    }
}

private struct ProfileGroups: Identifiable {
    let profile: BrowserDataProfile
    var groups: [BrowserDataGroup]

    var id: String { profile.id }
}

/// Why a browser's rows are unavailable: it is open, or macOS kept some of its data from being read.
private struct BrowserNotes: View {
    let browser: Browser
    let skipped: [SkippedPath]
    let isBlocked: Bool
    let ownerState: OwnerState?
    let rescan: () -> Void

    var body: some View {
        if isBlocked {
            note(symbol: "app.badge.clock") {
                if ownerState == .unknown {
                    Text("Clenvra can't tell whether \(browser.displayName) is open, so its data is left alone.")
                } else if QuitRequest(bundleID: browser.bundleIdentifier) == nil {
                    HStack {
                        Text("In use")
                        Button("Check Again", action: rescan)
                            .accessibilityIdentifier("browserData.recheck." + browser.rawValue)
                    }
                } else {
                    HStack {
                        Text("Quit \(browser.displayName) first")
                        QuitForReview(bundleID: browser.bundleIdentifier) { rescan() }
                    }
                }
            }
        }
        if skipped.contains(where: { $0.reason == .permissionDenied }) {
            VStack(alignment: .leading, spacing: 6) {
                note(symbol: "lock") {
                    Text("macOS did not allow access to some \(browser.displayName) data.")
                }
                if let denied = skipped.first(where: { $0.reason == .permissionDenied }) {
                    PathText(path: denied.path).font(.callout).textSelection(.enabled)
                }
            }
        }
        if skipped.contains(where: { $0.reason == .excluded }) {
            note(symbol: "eye.slash") {
                Text("Some \(browser.displayName) data is in a folder you excluded in Settings.")
            }
        }
        if skipped.contains(where: { $0.reason != .permissionDenied && $0.reason != .excluded }) {
            note(symbol: "questionmark.folder") {
                Text("Some \(browser.displayName) files could not be read, so they are not listed.")
            }
        }
    }

    private func note(symbol: String, @ViewBuilder text: () -> some View) -> some View {
        Label {
            text()
        } icon: {
            Image(systemName: symbol)
        }
        .font(.callout)
        .foregroundStyle(Color.supportingText)
    }
}

/// One data type of one profile: its size, what removing it costs, and an opt-in checkbox.
private struct BrowserDataRow: View {
    let group: BrowserDataGroup
    let session: BrowserDataSession

    var body: some View {
        let available = group.items.filter { $0.status == .available }
        Toggle(
            isOn: Binding(
                get: { !available.isEmpty && available.allSatisfy { session.selection.contains($0.path) } },
                set: { session.setSelected($0, groupID: group.id) })
        ) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: group.dataType.symbol)
                    .foregroundStyle(Color.supportingText)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.dataType.title)
                    Text(group.dataType.consequence)
                        .font(.callout)
                        .foregroundStyle(Color.supportingText)
                    if group.dataType == .history && group.removesBookmarks {
                        Label {
                            Text(BrowserDataGroup.bookmarksWarning)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                        .font(.callout)
                    }
                    if group.browser == .safari && group.items.contains(where: { $0.status == .inUse }) {
                        Text("In use").font(.callout).foregroundStyle(Color.supportingText)
                    } else if available.isEmpty && !group.items.contains(where: { $0.status == .inUse }) {
                        Text("macOS does not allow removing this.")
                            .font(.callout)
                            .foregroundStyle(Color.supportingText)
                    }
                }
                Spacer(minLength: 12)
                Text("\(group.items.count) items").foregroundStyle(Color.supportingText).monospacedDigit()
                SizeText(bytes: group.size)
                    .frame(minWidth: 80, alignment: .trailing)
            }
        }
        .toggleStyle(.checkbox)
        .disabled(available.isEmpty)
        .help(Text(verbatim: group.profile.path))
        .accessibilityIdentifier("browserData.group." + group.browser.rawValue + "." + group.dataType.rawValue)
    }
}
