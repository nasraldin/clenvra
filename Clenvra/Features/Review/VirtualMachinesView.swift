import AppKit
import ClenvraKit
import SwiftUI

struct VirtualMachinesView: View {
    let home: String
    @State private var machines: [VirtualMachine] = []
    @State private var folders: [String] = []
    @State private var query = ""
    @State private var stoppedOnly = false
    @State private var scanning = false
    @State private var scanned = false
    @State private var review: VirtualMachine?

    var body: some View {
        let visible = machines.filter { machine in
            (!stoppedOnly || machine.state == .stopped)
                && AppSearch.matches(AppSearch.normalized(query), any: [machine.name, machine.provider, machine.path])
        }
        let groups = Dictionary(grouping: visible, by: \.provider)
        List {
            Section {
                HStack {
                    Text("\(visible.count) machines and disks").font(.headline)
                    Spacer()
                    Toggle("Stopped only", isOn: $stoppedOnly).toggleStyle(.checkbox)
                    SizeText(bytes: visible.compactMap(\.allocated).reduce(0, +)).font(.headline)
                }
                Text(
                    "Allocated space includes shared blocks. Stopped machines may still contain important data. Remove them through their manager after checking backups."
                )
                .foregroundStyle(.secondary)
            }
            ForEach(groups.keys.sorted(), id: \.self) { provider in
                Section {
                    ForEach(groups[provider] ?? []) { machine in
                        HStack(spacing: 12) {
                            Image(systemName: "desktopcomputer").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: machine.name).font(.headline)
                                HStack {
                                    switch machine.state {
                                    case .running: Label("Running", systemImage: "play.circle").foregroundStyle(.green)
                                    case .stopped: Label("Stopped", systemImage: "stop.circle")
                                    case .unknown: Label("State unknown", systemImage: "questionmark.circle")
                                    }
                                    if machine.incomplete { Text("Missing files").foregroundStyle(.orange) }
                                    if let date = machine.lastUsed {
                                        Text("Last accessed \(date, format: .relative(presentation: .numeric))")
                                    } else {
                                        Text("Modified \(machine.modified, format: .relative(presentation: .numeric))")
                                    }
                                }.font(.callout).foregroundStyle(.secondary)
                                PathText(path: machine.path)
                            }
                            Spacer()
                            if let bytes = machine.allocated { SizeText(bytes: bytes) }
                            if machine.removalCommand != nil {
                                Button("Review…") { review = machine }
                            }
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: machine.path)])
                            } label: {
                                Label("Reveal in Finder", systemImage: "magnifyingglass").labelStyle(.iconOnly)
                            }
                            .help("Reveal in Finder")
                        }.padding(.vertical, 4)
                    }
                } header: {
                    Text(verbatim: provider)
                }
            }
        }
        .pageState(isShown: !scanned || visible.isEmpty) {
            if scanning {
                ProgressView("Checking virtual machines…")
            } else if scanned && !machines.isEmpty {
                ContentUnavailableView {
                    Label("No matching machines", systemImage: "desktopcomputer")
                } actions: {
                    Button("Clear Filters") {
                        stoppedOnly = false
                        query = ""
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("Virtual Machines", systemImage: "desktopcomputer")
                } description: {
                    Text(
                        scanned
                            ? "No machines found in accessible locations. Choose a folder containing virtual machines."
                            : "Check common locations for Tart, Lima, UTM, Parallels, VMware Fusion, VirtualBox and container disks."
                    )
                } actions: {
                    Button("Scan", action: scan).buttonStyle(.borderedProminent)
                }
            }
        }
        .pageSearch(text: $query, prompt: "Search Machines or Providers", section: .virtualMachines)
        .toolbar {
            ToolbarItem {
                Button("Add Folder…", systemImage: "folder.badge.plus") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.prompt = String(localized: "Scan")
                    if panel.runModal() == .OK, let path = panel.url?.path(percentEncoded: false) {
                        if !folders.contains(path) { folders.append(path) }
                        scan()
                    }
                }.disabled(scanning)
            }
            ToolbarItem {
                Button(action: scan) { ToolbarLabel(title: "Scan", symbol: "arrow.clockwise") }
                    .keyboardShortcut("r", modifiers: .command).disabled(scanning)
            }
        }
        .sheet(item: $review) { machine in
            VStack(alignment: .leading, spacing: 12) {
                Text("Review \(machine.name)").font(.title2.bold())
                PathText(path: machine.path)
                Text(
                    "This command permanently deletes the machine and its local data. Verify the name, current state and backups before running it in Terminal."
                )
                Text(verbatim: machine.removalCommand ?? "").font(.body.monospaced()).textSelection(.enabled)
                HStack {
                    Spacer()
                    Button("Copy Command") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(machine.removalCommand ?? "", forType: .string)
                        review = nil
                    }
                    Button("Done") { review = nil }.keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(width: 460)
        }
    }

    private func scan() {
        scanning = true
        Task {
            let runner = ProcessCommandRunner()
            let paths = await ToolLocator.resolveLoginPath(runner: runner)
            machines = await VirtualMachineInventory.scan(
                home: home,
                locator: ToolLocator(searchPath: paths + ToolLocator.fallbackSearchPath),
                runner: runner, additionalRoots: folders)
            scanned = true
            scanning = false
        }
    }
}
