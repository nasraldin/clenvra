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
    @State private var activeMode = DeletionMode.moveToTrash

    @State private var expanded: Set<Browser> = []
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
                    fraction: Double(session.completedBrowsers) / Double(Browser.allCases.count),
                    stopTitle: "Cancel",
                    stop: scanTask == nil
                        ? nil
                        : {
                            cancel()
                            feedback.show(.cancelled, "Scan cancelled", String(localized: AppSection.browserData.title))
                        }
                ) { EmptyView() }
            case .cleaning:
                ProgressView(activeMode == .irreversible ? "Deleting permanently…" : "Moving to the Trash…")
            case .ready:
                results
                footer
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            for browser in Browser.allCases {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleIdentifier) {
                    installed[browser] = IconCache.shared.icon(forFile: url.path(percentEncoded: false))
                }
            }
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
        WorkspaceToolbarItem {
            Button(action: start) {
                ToolbarLabel(title: session.phase == .idle ? "Scan Browsers" : "Rescan", symbol: "arrow.clockwise")
            }
            .keyboardShortcut("r")
            .disabled(session.phase == .scanning || session.phase == .cleaning)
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
        let open = expanded.contains(browser)
        let issues = skipped(for: browser)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: TableRowLayout.gap) {
                if !items.isEmpty || !issues.isEmpty {
                    TableDisclosureButton(
                        name: Text(verbatim: browser.displayName),
                        expanded: Binding(
                            get: { expanded.contains(browser) },
                            set: { value in
                                if value { expanded.insert(browser) } else { expanded.remove(browser) }
                            })
                    )
                    .accessibilityIdentifier("browserData.details." + browser.rawValue)
                }
                TableCheck(label: Text(verbatim: browser.displayName), checks: bindings)
                    .accessibilityIdentifier("browserData.select." + browser.rawValue)
                BrowserIcon(image: installed[browser], size: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: browser.displayName).font(.headline)
                    if items.isEmpty {
                        Text(issues.isEmpty ? "Nothing found" : "Access limited").foregroundStyle(Color.supportingText)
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
            if !open && !issues.isEmpty && !items.isEmpty {
                Label("Access limited", systemImage: "lock").foregroundStyle(Color.supportingText).font(.callout)
                    .padding(
                        .leading, 34)
            }
            if !open && available.contains(where: { $0.removesBookmarks }) {
                Label {
                    Text(BrowserDataGroup.bookmarksWarning)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                .font(.callout).padding(.leading, TableRowLayout.indent)
            }
            if open && !items.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(profiles(of: browser)) { profile in
                        if showsProfileNames(of: browser) {
                            Text(verbatim: profile.profile.name).font(.headline).foregroundStyle(Color.supportingText)
                        }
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

    /// Browsers that exist on this Mac: those with data, and those whose data could not be read.
    private var browsers: [Browser] {
        let found = Set(session.groups.map(\.browser)).union(
            session.skipped.compactMap { Browser(skippedPath: $0.path) })
        let query = AppSearch.normalized(searchText)
        return Browser.allCases.filter { browser in
            guard found.contains(browser) || installed[browser] != nil else { return false }
            let names = session.groups.filter { $0.browser == browser }.flatMap {
                [$0.profile.name, String(localized: $0.dataType.title)]
            }
            return query.isEmpty || AppSearch.matches(query, any: [browser.displayName] + names)
        }
    }

    private func profiles(of browser: Browser) -> [ProfileGroups] {
        var result: [ProfileGroups] = []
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
        let profiles = Set(session.groups.filter { $0.browser == browser }.map(\.profile))
        return profiles.count > 1 || profiles.contains { $0.name != browser.displayName }
    }

    private func skipped(for browser: Browser) -> [SkippedPath] {
        session.skipped.filter { Browser(skippedPath: $0.path) == browser }
    }

    /// The engine marks a browser's data as in use while it is open (or when Clenvra cannot tell).
    private func isBlocked(_ browser: Browser) -> Bool {
        session.groups.contains { group in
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
        await session.scan()
        guard !Task.isCancelled else { return }
        feedback.scan(
            .browserData, count: session.items.count,
            bytes: session.items.reduce(0) { $0 + $1.candidate.reclaimableSize }, skipped: session.skipped.count)
        // The engine keeps earlier choices that are still available; this screen never carries a choice over.
        clearSelection()
        await refreshOwnerStates()
    }

    private func clean(_ review: Request, mode: DeletionMode) async {
        guard session.phase == .ready, !review.items.isEmpty, review.items == selectedItems else {
            feedback.show(.failure, "Cleanup failed", String(localized: "The selection changed. Review it again."))
            return
        }
        activeMode = mode
        let summary = await session.clean(mode: mode)
        clearSelection()
        await refreshOwnerStates()
        feedback.cleanup(summary)
    }

    private func clearSelection() {
        session.select(.none)
    }

    private func refreshOwnerStates() async {
        let browsers = Browser.allCases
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
                    if browser == .safari {
                        Text("macOS protects Safari's data. Allow Full Disk Access for Clenvra, then rescan.")
                    } else {
                        Text("macOS did not allow access to some \(browser.displayName) data.")
                    }
                }
                if let url = FullDiskAccess.settingsURL {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Text("Open Privacy & Security")
                    }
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
                    if available.isEmpty && !group.items.contains(where: { $0.status == .inUse }) {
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
