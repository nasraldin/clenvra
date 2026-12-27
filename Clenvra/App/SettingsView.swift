import AppKit
import ClenvraKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// Settings uses the same grouped form and window size across all seven topics.
struct SettingsView: View {
    let environment: AppEnvironment

    private enum SettingsTab: String, Hashable {
        case general, schedule, menuBar, applications, exclusions, customRules, helper
    }

    @AppStorage("settings.tab") private var tab = SettingsTab.general
    @State private var selectedExclusion: String?
    @State private var message: Message?
    @State private var fullDiskAccess = FullDiskAccess.Status.unknown
    @State private var isShowingGuide = false
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @AppStorage(ToolbarLabel.showsTitlesKey) private var toolbarShowsTitles = false

    private enum Message {
        case text(LocalizedStringResource)
        case importedSkipping(Int)
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab(value: SettingsTab.general) {
                general
            } label: {
                Label {
                    Text("General")
                } icon: {
                    Image(systemName: "gearshape")
                }
            }
            Tab(value: SettingsTab.schedule) {
                page { ScheduleSettingsSection(environment: environment) }
            } label: {
                Label {
                    Text("Schedule")
                } icon: {
                    Image(systemName: "calendar.badge.clock")
                }
            }
            Tab(value: SettingsTab.menuBar) {
                menuBar
            } label: {
                Label {
                    Text("Menu Bar")
                } icon: {
                    Image(systemName: "menubar.rectangle")
                }
            }
            Tab(value: SettingsTab.applications) {
                applications
            } label: {
                Label {
                    Text("Applications")
                } icon: {
                    Image(systemName: AppSection.applications.symbol)
                }
            }
            Tab(value: SettingsTab.exclusions) {
                page { exclusions }
            } label: {
                Label {
                    Text("Exclusions")
                } icon: {
                    Image(systemName: "nosign")
                }
            }
            Tab(value: SettingsTab.customRules) {
                page { CustomRulesSettingsSection(environment: environment) }
            } label: {
                Label {
                    Text("Custom Rules")
                } icon: {
                    Image(systemName: "list.bullet.rectangle")
                }
            }
            Tab(value: SettingsTab.helper) {
                page { HelperSettingsSection(onChange: { await environment.refreshHelper() }) }
            } label: {
                Label {
                    Text("System Helper")
                } icon: {
                    Image(systemName: "lock.shield")
                }
            }
        }
        .frame(width: 740)
        .workspaceStyle()
        // With Keyboard navigation on, macOS gives the first tab (General) the keyboard focus, and its ring stays there
        // after another tab is clicked, so it looks selected. Start with nothing focused, as System Settings does, and
        // drop the focus after a click; a tab chosen with the keyboard keeps it, so keyboard users keep their place.
        .onAppear { DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) } }
        .onChange(of: tab) {
            guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type) else { return }
            DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        .task { await refreshFullDiskAccess() }
        .workspaceSheet(isPresented: $isShowingGuide) { PermissionsGuideView(home: environment.home) }
        // The user may grant access in System Settings and come back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refreshFullDiskAccess() }
        }
        .workspaceSheet(isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            if let message {
                let detail: Text =
                    switch message {
                    case .text(let text): Text(text)
                    case .importedSkipping(let count): Text("Settings imported. \(count) invalid entries were skipped.")
                    }
                WorkspaceDecision(
                    title: Text("Settings"), message: detail, symbol: "gearshape", informational: true,
                    actionTitle: Text("OK")
                ) {}
            }
        }
    }

    /// Keep the window stable across tabs. Allow extra room for wrapped descriptions and scroll only on overflow.
    private func page<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Form { content() }
            .formStyle(.grouped).workspaceScrolling(.native)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .environment(\.defaultMinListRowHeight, WorkspaceLayout.row)
            .frame(height: 460)
    }

    // MARK: - General

    private var general: some View {
        page {
            LabeledContent {
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text(fullDiskAccessTitle)
                    } icon: {
                        Image(systemName: fullDiskAccess == .granted ? "checkmark.shield" : "lock.shield")
                            .foregroundStyle(fullDiskAccess == .granted ? .green : .orange)
                    }
                    HStack {
                        if let url = FullDiskAccess.settingsURL {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Text("Open Privacy Settings…")
                            }
                            .accessibilityIdentifier("settings.fullDiskAccess")
                        }
                        Button {
                            isShowingGuide = true
                        } label: {
                            Text("About Permission Prompts…")
                        }
                        .accessibilityIdentifier("settings.permissionsGuide")
                    }
                    note(
                        "Lets scans include protected folders such as Safari and Mail data. Clenvra only reads them; nothing is deleted without your review."
                    )
                }
            } label: {
                Text("Full Disk Access:")
            }

            LabeledContent {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(
                        isOn: Binding(
                            get: { environment.settings.checksForAppUpdates },
                            set: { newValue in update { $0.checksForAppUpdates = newValue } }
                        )
                    ) {
                        Text("Check for app updates")
                    }
                    .accessibilityIdentifier("settings.checksForAppUpdates")
                    note(
                        "When you check for updates in Applications, Clenvra contacts the apps' update feeds, Apple's App Store and Homebrew. Nothing is contacted while this is off, and nothing is downloaded or installed."
                    )
                }
            } label: {
                Text("App Updates:")
            }

            LabeledContent {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: $toolbarShowsTitles) {
                        Text("Show names with icons")
                    }
                    .accessibilityIdentifier("settings.toolbarShowsTitles")
                    if !toolbarShowsTitles {
                        note("Toolbar buttons show only their icon. Point to a button to see its name.")
                    }
                }
            } label: {
                Text("Toolbar:")
            }

            LabeledContent {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button {
                            exportSettings()
                        } label: {
                            Text("Export…")
                        }
                        Button {
                            importSettings()
                        } label: {
                            Text("Import…")
                        }
                    }
                    note("Folders in your home folder are saved relative to it, so they work for any user name.")
                }
            } label: {
                Text("Your Settings:")
            }
        }
        .labeledContentStyle(SettingsRowStyle())
    }

    // MARK: - Menu Bar

    private var menuBar: some View {
        page {
            LabeledContent {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: Bindable(environment).showsMenuBarExtra) {
                        Text("Show Clenvra in the menu bar")
                    }
                    note("Free space and the last scan at a glance. Cleaning always happens in the main window.")
                }
            } label: {
                Text("Menu Bar:")
            }

            LabeledContent {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: $opensAtLogin) {
                        Text("Open Clenvra at login")
                    }
                    .onChange(of: opensAtLogin) { _, enabled in setOpensAtLogin(enabled) }
                    note("Useful with scheduled scans, which run only while Clenvra is open.")
                }
            } label: {
                Text("Login:")
            }
        }
        .labeledContentStyle(SettingsRowStyle())
    }

    // MARK: - Applications

    private var applications: some View {
        page {
            LabeledContent {
                VStack(alignment: .leading, spacing: 8) {
                    PathText(path: environment.appBackupFolder.path(percentEncoded: false))
                    HStack {
                        Button {
                            chooseBackupFolder()
                        } label: {
                            Text("Choose…")
                        }
                        .accessibilityIdentifier("settings.appBackupFolder")
                        Button {
                            NSWorkspace.shared.open(environment.appBackupFolder)
                        } label: {
                            Text("Show in Finder")
                        }
                        .disabled(
                            !FileManager.default.fileExists(
                                atPath: environment.appBackupFolder.path(percentEncoded: false)))
                        if environment.settings.appBackupFolder != nil {
                            Button {
                                update { $0.appBackupFolder = nil }
                            } label: {
                                Text("Use Default")
                            }
                        }
                    }
                    note(
                        "When you remove several apps, Clenvra can back them up here first, so you can restore them later. The folder is created when the first backup is made."
                    )
                }
            } label: {
                Text("App Backups:")
            }
        }
        .labeledContentStyle(SettingsRowStyle())
    }

    private func chooseBackupFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = Self.canonical(url.path(percentEncoded: false))
        update { $0.appBackupFolder = path }
    }

    // MARK: - Exclusions

    @ViewBuilder private var exclusions: some View {
        Section {
            List(environment.settings.exclusions, id: \.self, selection: $selectedExclusion) { path in
                Label {
                    PathText(path: path)
                } icon: {
                    Image(nsImage: IconCache.shared.icon(forFile: path))
                        .resizable()
                        .frame(width: 16, height: 16)
                }
            }.workspaceScrolling(.native)
                .frame(minHeight: 200)
                .overlay {
                    if environment.settings.exclusions.isEmpty {
                        Text("No excluded folders").foregroundStyle(.secondary)
                    }
                }
            HStack(spacing: 4) {
                Button {
                    addExclusion()
                } label: {
                    Label {
                        Text("Add Folder…")
                    } icon: {
                        Image(systemName: "plus")
                    }
                    .labelStyle(.iconOnly)
                }
                .help(Text("Add a folder Clenvra never touches"))
                Button {
                    removeSelected()
                } label: {
                    Label {
                        Text("Remove")
                    } icon: {
                        Image(systemName: "minus")
                    }
                    .labelStyle(.iconOnly)
                }
                .help(Text("Remove the selected folder from the list"))
                .disabled(selectedExclusion == nil)
                Spacer()
            }
            .buttonStyle(.borderless)
        } header: {
            Text("Folders Clenvra Never Touches")
        } footer: {
            Text(
                "Clenvra never lists or removes anything inside these folders. Changes apply immediately. You can also exclude an item from any scan result with its right-click menu."
            )
            .font(.callout)
        }
    }

    private func note(_ text: LocalizedStringResource) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = .text(
                "macOS did not allow this change. You can manage it in System Settings › General › Login Items.")
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private var fullDiskAccessTitle: LocalizedStringResource {
        switch fullDiskAccess {
        case .granted: "Full Disk Access is on"
        case .notGranted: "Full Disk Access is off"
        case .unknown: "Full Disk Access status is unknown"
        }
    }

    private func refreshFullDiskAccess() async {
        fullDiskAccess = await FullDiskAccess.currentStatus(home: environment.home)
    }

    private func update(_ change: (inout UserSettings) -> Void) {
        var settings = environment.settings
        change(&settings)
        do {
            try environment.apply(settings)
        } catch {
            message = .text("The settings could not be saved.")
        }
    }

    private func addExclusion() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let paths = panel.urls.map { Self.canonical($0.path(percentEncoded: false)) }
        update { settings in
            for path in paths where !settings.exclusions.contains(path) { settings.exclusions.append(path) }
        }
    }

    private func removeSelected() {
        guard let selectedExclusion else { return }
        update { $0.exclusions.removeAll { $0 == selectedExclusion } }
        self.selectedExclusion = nil
    }

    private func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Clenvra Settings.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try environment.settingsStore.export(environment.settings).write(to: url, options: .atomic)
        } catch {
            message = .text("The settings could not be exported.")
        }
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let result = try environment.settingsStore.importSettings(from: Data(contentsOf: url))
            try environment.apply(result.settings)
            let skipped = result.rejectedEntries.count
            message = skipped == 0 ? .text("Settings imported.") : .importedSkipping(skipped)
        } catch SettingsStore.ImportError.unsupportedVersion {
            message = .text("This file was made by a newer version of Clenvra.")
        } catch {
            message = .text("This file is not a Clenvra settings file.")
        }
    }

    /// Exclusions are compared with canonical scan paths, so symlinked folders are resolved first.
    private static func canonical(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}

/// Keep each label close to its control while letting explanations use the remaining width.
struct SettingsRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            configuration.label
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 136, alignment: .trailing)
            configuration.content
                .toggleStyle(.checkbox)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
