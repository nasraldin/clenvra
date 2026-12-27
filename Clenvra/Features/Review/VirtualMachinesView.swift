import AppKit
import ClenvraKit
import SwiftUI

@MainActor @Observable
final class VirtualMachinesSession {
    enum Phase { case idle, scanning, stopping, removing, ready }

    private(set) var phase: Phase = .idle
    private(set) var scanFraction = 0.0
    private(set) var lastScanned: Date?
    private(set) var machines: [VirtualMachine] = []
    private(set) var icons: [String: NSImage] = [:]
    var checked: Set<String> = []
    private var locator: ToolLocator?
    private var folders: [String] = []

    func scan(home: String, feedback: OperationFeedback, adding folder: String? = nil) {
        guard phase == .idle || phase == .ready else { return }
        if let folder, !folders.contains(folder) { folders.append(folder) }
        checked.removeAll()
        scanFraction = 0
        phase = .scanning
        Task {
            let runner = ProcessCommandRunner()
            let paths = await ToolLocator.resolveLoginPath(runner: runner)
            let locator = ToolLocator(searchPath: paths + ToolLocator.fallbackSearchPath)
            self.locator = locator
            machines = await VirtualMachineInventory.scan(
                home: home,
                locator: locator,
                runner: runner, additionalRoots: folders
            ) { [weak self] fraction in
                await MainActor.run { self?.scanFraction = fraction }
            }
            icons = [:]
            for provider in Set(machines.map(\.provider)) {
                icons[provider] = Self.applicationIcon(for: provider, locator: locator)
            }
            feedback.scan(.virtualMachines, count: machines.count)
            lastScanned = .now
            phase = .ready
        }
    }

    func stop(_ machine: VirtualMachine, home: String, feedback: OperationFeedback) {
        guard phase == .ready, machine.canStop, let locator else { return }
        phase = .stopping
        Task {
            let runner = ProcessCommandRunner()
            let requested = await VirtualMachineInventory.stop(machine, home: home, locator: locator, runner: runner)
            machines = await VirtualMachineInventory.scan(
                home: home, locator: locator, runner: runner, additionalRoots: folders)
            checked.formIntersection(machines.filter { $0.removalCommand != nil }.map(\.id))
            lastScanned = .now
            phase = .ready
            let stopped = machines.contains { $0.id == machine.id && $0.state == .stopped }
            if requested && stopped {
                feedback.show(.success, "Virtual machine stopped", machine.name)
            } else {
                feedback.show(.failure, "Couldn’t confirm shutdown", machine.name)
            }
        }
    }

    func remove(_ reviewed: [VirtualMachine], home: String, log: ActivityLog, feedback: OperationFeedback) {
        guard phase == .ready, let locator, !reviewed.isEmpty else { return }
        phase = .removing
        checked.removeAll()
        Task {
            let runner = ProcessCommandRunner()
            var failures: [String] = []
            for machine in reviewed {
                let removed = await VirtualMachineInventory.remove(
                    machine, home: home, locator: locator, runner: runner, log: log)
                if !removed { failures.append(machine.name) }
            }
            machines = await VirtualMachineInventory.scan(
                home: home, locator: locator, runner: runner, additionalRoots: folders)
            lastScanned = .now
            phase = .ready
            if failures.isEmpty {
                feedback.show(.success, "Machines removed", String(localized: "\(reviewed.count) items removed"))
            } else {
                feedback.show(
                    failures.count == reviewed.count ? .failure : .partial, "Couldn’t remove some machines",
                    failures.joined(separator: ", "))
            }
        }
    }

    private static func applicationIcon(for provider: String, locator: ToolLocator) -> NSImage? {
        let identifiers: [String] =
            switch provider {
            case "Tart": ["com.github.cirruslabs.tart"]
            case "UTM": ["com.utmapp.UTM", "com.utmapp.UTM-SE"]
            case "Parallels": ["com.parallels.desktop.console", "com.parallels.desktop.appstore"]
            case "VMware Fusion": ["com.vmware.fusion"]
            case "VirtualBox": ["org.virtualbox.app.VirtualBox"]
            case "Android Emulator": ["com.google.android.emulator", "com.google.android.studio"]
            case "Docker Desktop": ["com.docker.docker"]
            case "Rancher Desktop": ["io.rancherdesktop.app"]
            case "OrbStack": ["dev.orbstack.OrbStack"]
            case "Podman": ["io.podman_desktop.PodmanDesktop"]
            case "Multipass": ["com.canonical.multipass.gui"]
            default: []
            }
        for id in identifiers {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                return IconCache.shared.icon(forFile: url.path(percentEncoded: false))
            }
        }
        // Homebrew keeps Tart's app bundle beside the command, outside Applications.
        if provider == "Tart", let executable = locator.locate("tart") {
            let prefix = URL(filePath: executable).resolvingSymlinksInPath()
                .deletingLastPathComponent().deletingLastPathComponent()
            let bundle = prefix.appending(path: "libexec/tart.app")
            if FileManager.default.fileExists(atPath: bundle.path) {
                return IconCache.shared.icon(forFile: bundle.path)
            }
        }
        if ["Lima", "Colima", "Tart", "Podman", "Multipass"].contains(provider) {
            return NSImage(systemSymbolName: "terminal.fill", accessibilityDescription: provider)
        }
        return nil
    }
}

nonisolated private struct MachineRow: Identifiable, Sendable {
    let machine: VirtualMachine?
    let name: String
    let members: [VirtualMachine]
    var id: String { machine?.id ?? "provider." + name }
    var size: Int64 { members.compactMap(\.allocated).reduce(nil) { ($0 ?? 0) + $1 } ?? -1 }

    init(_ machine: VirtualMachine) {
        self.machine = machine
        name = machine.name
        members = [machine]
    }

    init(provider: String, members: [VirtualMachine]) {
        machine = nil
        name = provider
        self.members = members
    }
}

struct VirtualMachinesView: View {
    @Environment(\.narrowTable) private var narrowTable
    @State private var highlighted: String?
    @State private var showsInspector = false
    @State private var sortOrder = [KeyPathComparator(\MachineRow.size, order: .reverse)]
    private let expansion = ExpandedGroups("virtualMachines")
    @Environment(OperationFeedback.self) private var feedback
    let home: String
    let session: VirtualMachinesSession
    let log: ActivityLog
    @State private var query = ""
    @State private var stoppedOnly = false
    private struct Review: Identifiable {
        let id = UUID()
        let machines: [VirtualMachine]
    }
    @State private var review: Review?
    @State private var stopping: VirtualMachine?

    var body: some View {
        let scanning = session.phase != .idle && session.phase != .ready
        let machines = session.machines
        let selected = machines.filter { session.checked.contains($0.id) }
        let visible = machines.filter { machine in
            (!stoppedOnly || machine.state == .stopped)
                && AppSearch.matches(AppSearch.normalized(query), any: [machine.name, machine.provider, machine.path])
        }
        let eligible = Set(visible.filter { $0.removalCommand != nil }.map(\.id))
        let groups = Dictionary(grouping: visible, by: \.provider)
            .map { MachineRow(provider: $0.key, members: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        GeometryReader { pane in
            table(groups, compact: pane.size.width < 690)
        }
        .pageState(isShown: session.phase != .ready || visible.isEmpty) {
            if session.phase == .stopping {
                ScanProgressPage("Stopping virtual machine…", symbol: "power")
            } else if session.phase == .removing {
                ScanProgressPage("Removing virtual machines…", symbol: "trash")
            } else if scanning {
                ScanProgressPage(title: Text("Checking virtual machines…"), fraction: session.scanFraction) {
                    EmptyView()
                }
                .accessibilityIdentifier("review.scanning")
            } else if session.phase == .ready && machines.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("No virtual machines found")
                    } icon: {
                        EmptyPageIcon("desktopcomputer")
                    }
                } description: {
                    Text("No machines found in accessible locations. Choose a folder containing virtual machines.")
                }
                .accessibilityIdentifier("virtualMachines.empty")
            } else if session.phase == .ready {
                ContentUnavailableView {
                    Label {
                        Text("No matching machines")
                    } icon: {
                        EmptyPageIcon("desktopcomputer")
                    }
                } actions: {
                    Button("Clear Filters") {
                        stoppedOnly = false
                        query = ""
                    }
                }
            } else {
                ScanPrompt(
                    section: .virtualMachines,
                    description:
                        "Check common locations for Tart, Lima, UTM, Parallels, VMware Fusion, VirtualBox and container disks.",
                    action: scan)
            }
        }
        .workspaceFooter {
            if session.phase == .ready && !machines.isEmpty {
                selectionFooter(selected, eligible: eligible)
            }
        }
        .animation(nil, value: showsInspector)
        .detailsPanel(isPresented: $showsInspector) { inspector(groups) }
        .pageSearch(text: $query, prompt: "Search Machines or Providers", section: .virtualMachines)
        .workspaceToolbar {
            WorkspaceToolbarItem {
                Button {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.prompt = String(localized: "Scan")
                    if panel.runModal() == .OK, let path = panel.url?.path(percentEncoded: false) {
                        session.scan(home: home, feedback: feedback, adding: path)
                    }
                } label: {
                    ToolbarLabel(title: "Add Folder…", symbol: "folder.badge.plus")
                }.disabled(scanning)
            }
            WorkspaceToolbarItem {
                Button(action: scan) { ToolbarLabel(title: "Scan", symbol: "arrow.clockwise") }
                    .keyboardShortcut("r", modifiers: .command).disabled(scanning)
            }
            WorkspaceToolbarItem {
                Toggle(isOn: $stoppedOnly) {
                    ToolbarLabel(
                        title: "Stopped only",
                        symbol: stoppedOnly
                            ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }.toggleStyle(.button).help("Stopped only").disabled(scanning)
            }
            WorkspaceToolbarItem {
                ExpandAllButton(allExpanded: expansion.allBinding(groups.map(\.id))).disabled(
                    groups.isEmpty || scanning)
            }
            WorkspaceToolbarItem { InspectorToggle(isPresented: $showsInspector) }
            ToolbarSpacer(.fixed)
            WorkspaceToolbarItem {
                PrimaryActionButton(
                    title: "Delete Selected…", symbol: "trash", help: "Review selected machines",
                    isDisabled: selected.isEmpty || scanning
                ) { review = Review(machines: selected) }
            }
        }
        .alert(
            "Stop virtual machine?",
            isPresented: Binding(
                get: { stopping != nil }, set: { if !$0 { stopping = nil } }), presenting: stopping
        ) { machine in
            Button("Cancel", role: .cancel) {}
            Button("Stop", role: .destructive) {
                session.stop(machine, home: home, feedback: feedback)
            }
        } message: { machine in
            Text("Save your work in \(machine.name) before asking \(machine.provider) to shut it down.")
        }
        .sheet(item: $review) { batch in
            DeleteReviewSheet(
                title: Text("Delete virtual machines?"), count: batch.machines.count,
                identifier: "virtualMachines", allowsTrash: false
            ) {
                ForEach(batch.machines) { machine in
                    if machine.id != batch.machines.first?.id { Divider() }
                    DeleteReviewRow(
                        title: Text(verbatim: machine.name + " · " + machine.provider), bytes: machine.allocated
                    ) {
                        if let icon = session.icons[machine.provider] {
                            Image(nsImage: icon).resizable().scaledToFit()
                        } else {
                            Image(systemName: "desktopcomputer")
                        }
                    } details: {
                        PathText(path: machine.path)
                        if let command = machine.removalCommand {
                            Text(verbatim: command).font(.body.monospaced()).textSelection(.enabled)
                            Button("Copy Command") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(command, forType: .string)
                            }
                        }
                    }
                }
            } options: {
                Text("The manager permanently deletes each machine and its local data. This can’t be undone.")
                    .foregroundStyle(.secondary)
            } confirm: { _ in
                review = nil
                session.remove(batch.machines, home: home, log: log, feedback: feedback)
            }
        }
    }

    private func table(_ groups: [MachineRow], compact: Bool) -> some View {
        let data = WorkspaceRows(
            groups, header: { $0 }, expanded: { expansion.binding($0.id) { groups.map(\.id) } },
            children: { $0.members.map(MachineRow.init).sorted(using: sortOrder) })
        return WorkspaceTable(data, selection: $highlighted, sortOrder: $sortOrder) {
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
                .fontWeight(row.machine == nil ? .semibold : .regular)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }.width(compact ? 72 : 88)
            TableColumnForEach(narrowTable ? [] : [0], id: \.self) { _ in
                TableColumn(Text("Status")) { row in
                    if let machine = row.machine {
                        status(machine)
                    } else {
                        let running = row.members.filter { $0.state == .running }.count
                        if running > 0 {
                            Text("\(running) running").foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }.width(compact ? 94 : 174)
            }
            TableColumn(Text("Action")) { row in
                if let machine = row.machine {
                    if machine.canStop {
                        TableRowAction(title: "Stop…") { stopping = machine }
                            .accessibilityIdentifier("virtualMachines.stop")
                            .accessibilityValue(Text(verbatim: machine.name))
                    } else if machine.removalCommand != nil {
                        TableRowAction(title: "Delete…") { review = Review(machines: [machine]) }
                            .accessibilityIdentifier("virtualMachines.delete")
                            .accessibilityValue(Text(verbatim: machine.name))
                    } else {
                        TableRowAction(title: "Reveal") { reveal(machine) }.help("Reveal in Finder")
                    }
                }
            }.width(compact ? 74 : 104)
        }
        .onChange(of: data.items.map(\.id)) { _, ids in
            guard let highlighted, !ids.contains(highlighted) else { return }
            self.highlighted = groups.first { $0.members.contains { $0.id == highlighted } }?.id
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first {
                Button("Show Inspector") {
                    highlighted = id
                    showsInspector = true
                }
                if let machine = session.machines.first(where: { $0.id == id }) {
                    Button("Reveal in Finder") { reveal(machine) }
                }
            }
        } primaryAction: { ids in
            highlighted = ids.first
            showsInspector = true
        }
        .accessibilityIdentifier("review.results")
        .accessibilityLabel(Text(AppSection.virtualMachines.title))
    }

    private func reveal(_ machine: VirtualMachine) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: machine.path)])
    }

    private func nameCell(_ row: MachineRow, expanded: Binding<Bool>?) -> some View {
        let ids = row.members.filter { $0.removalCommand != nil }.map(\.id)
        return TableNameCell(
            name: Text(verbatim: row.name), expanded: expanded, disclosureID: "virtualMachines.disclosure." + row.name,
            check: {
                TableCheck(
                    label: Text("Select \(row.name)"), ids: ids,
                    selected: Binding(get: { session.checked }, set: { session.checked = $0 })
                )
                .help(row.machine == nil ? Text("Select eligible machines in \(row.name)") : Text("Select \(row.name)"))
            },
            content: {
                if let machine = row.machine {
                    Image(nsImage: session.icons[machine.provider] ?? IconCache.shared.icon(forFile: machine.path))
                        .resizable().scaledToFit()
                        .frame(width: TableRowLayout.icon, height: TableRowLayout.icon)
                        .accessibilityHidden(true)
                    Text(verbatim: row.name).lineLimit(1).truncationMode(.middle)
                        .help(Text(verbatim: machine.path))
                    if narrowTable { status(machine).labelStyle(.iconOnly).fixedSize() }
                } else {
                    Text(verbatim: row.name).fontWeight(.semibold).lineLimit(1)
                        .help(Text(verbatim: row.name))
                    Text(verbatim: "(\(row.members.count.formatted()))")
                        .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                        .accessibilityLabel(Text("\(row.members.count) items"))
                }
            })
    }

    @ViewBuilder private func status(_ machine: VirtualMachine) -> some View {
        if machine.incomplete {
            Label("Missing files", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        } else {
            switch machine.state {
            case .running: Label("Running", systemImage: "play.circle").foregroundStyle(.green)
            case .stopped: Label("Stopped", systemImage: "stop.circle").foregroundStyle(.secondary)
            case .unknown: Label("Unknown", systemImage: "questionmark.circle").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func inspector(_ groups: [MachineRow]) -> some View {
        if let group = groups.first(where: { $0.members.contains { $0.id == highlighted } }),
            let machine = group.members.first(where: { $0.id == highlighted })
        {
            ItemInspector(name: machine.name, path: machine.path, icon: session.icons[machine.provider]) {
                Section {
                    LabeledContent("Provider", value: machine.provider)
                    LabeledContent {
                        status(machine)
                    } label: {
                        Text("Status")
                    }
                    if let bytes = machine.allocated {
                        LabeledContent {
                            SizeText(bytes: bytes)
                        } label: {
                            Text("Size on Disk")
                        }
                    }
                    if let date = machine.lastUsed {
                        LabeledContent {
                            Text(date, style: .date)
                        } label: {
                            Text("Last used")
                        }
                    }
                    LabeledContent {
                        Text(machine.modified, style: .date)
                    } label: {
                        Text("Modified")
                    }
                }
                if !machine.canStop && machine.removalCommand == nil {
                    Section { Text("Only stopped Tart and Lima machines can be deleted here.") }
                }
            }
        } else if let group = groups.first(where: { $0.id == highlighted }) {
            ItemInspector(name: group.name, path: nil, icon: session.icons[group.name]) {
                Section {
                    LabeledContent("Machines and disks", value: group.members.count.formatted())
                    LabeledContent("Running", value: group.members.filter { $0.state == .running }.count.formatted())
                    if group.size >= 0 {
                        LabeledContent {
                            SizeText(bytes: group.size)
                        } label: {
                            Text("Size on Disk")
                        }
                    }
                }
            }
        } else {
            NoSelectionInspector()
        }
    }

    private func selectionFooter(_ selected: [VirtualMachine], eligible: Set<String>) -> some View {
        let sizes = selected.compactMap(\.allocated)
        return TableSelectionFooter(
            page: "virtualMachines", selected: session.checked, eligible: eligible,
            bytes: sizes.count == selected.count ? sizes.reduce(0, +) : nil, scanned: session.lastScanned,
            update: { session.checked = $0 }, review: { review = Review(machines: selected) })
    }

    private func scan() {
        session.scan(home: home, feedback: feedback)
    }
}
