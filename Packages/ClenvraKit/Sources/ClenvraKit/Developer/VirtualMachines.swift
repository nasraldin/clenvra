public import Foundation

public struct VirtualMachine: Identifiable, Sendable {
    public enum State: Sendable { case running, stopped, unknown }
    public var id: String { path }
    public let name: String
    public let provider: String
    public let path: String
    public let allocated: Int64?
    public let state: State
    public let lastUsed: Date?
    public let modified: Date
    public let incomplete: Bool
    let identity: FileIdentity

    private var managed: Bool {
        !incomplete && (provider == "Tart" || provider == "Lima")
            && ColimaAdapter.isProfileName(name) && !name.hasPrefix("-")
    }

    public var canStop: Bool { managed && state == .running }

    public var removalCommand: String? {
        guard managed && state == .stopped else { return nil }
        switch provider {
        case "Tart": return "tart delete " + name
        case "Lima": return "limactl delete " + name
        default: return nil
        }
    }
}

public enum VirtualMachineInventory {
    private static let bundles = [
        "utm": "UTM", "pvm": "Parallels", "vmwarevm": "VMware Fusion",
        "macvm": "Parallels", "vmbundle": "Virtualization.framework",
    ]
    private static let disks = ["qcow", "qcow2", "vdi", "vmdk", "vhd", "vhdx"]

    /// Recheck both the manager's live state and the scanned directory before any command.
    @concurrent private static func verifiedManager(
        _ machine: VirtualMachine, home: String, locator: ToolLocator, runner: any CommandRunning
    ) async -> String? {
        let tart = machine.provider == "Tart"
        let root = home + (tart ? "/.tart/vms" : "/.lima")
        guard machine.path == root + "/" + machine.name,
            let executable = locator.locate(tart ? "tart" : "limactl"),
            let output = await ToolProbe.output(
                runner, executable, tart ? ["list", "--format", "json"] : ["list", "--json"])
        else { return nil }
        let matches = LenientJSON.records(output).filter { record in
            record[tart ? "Name" : "name"] as? String == machine.name
                && (tart ? record["Source"] as? String == "local" : record["dir"] as? String == machine.path)
        }
        guard matches.count == 1,
            (matches.first?[tart ? "State" : "status"] as? String)?.lowercased()
                == (machine.canStop ? "running" : "stopped"),
            let parent = try? OpenDirectory(path: root),
            let child = try? parent.openChild(named: machine.name),
            (try? child.identity()) == machine.identity,
            let entries = try? child.entries(),
            Set(entries.filter { $0.kind == .file }.map(\.name)).isSuperset(
                of: tart ? ["disk.img", "config.json"] : ["lima.yaml"]),
            !Task.isCancelled
        else { return nil }

        return executable
    }

    @concurrent public static func stop(
        _ machine: VirtualMachine, home: String, locator: ToolLocator, runner: any CommandRunning
    ) async -> Bool {
        guard machine.canStop,
            let executable = await verifiedManager(machine, home: home, locator: locator, runner: runner)
        else { return false }
        // Tart otherwise escalates to a forced stop after 30 s. End our request well before its deadline.
        var arguments = ["stop", machine.name]
        if machine.provider == "Tart" { arguments += ["--timeout", "300"] }
        let result = try? await runner.run(Command(executable: executable, arguments: arguments, timeout: .seconds(60)))
        return result?.terminationReason == .exited && result?.exitStatus == 0
    }

    /// Only the owning tool may delete a confirmed instance. Never force shutdown or unlink its files.
    @concurrent public static func remove(
        _ machine: VirtualMachine, home: String, locator: ToolLocator, runner: any CommandRunning, log: ActivityLog
    ) async -> Bool {
        guard machine.removalCommand != nil else { return false }
        guard let executable = await verifiedManager(machine, home: home, locator: locator, runner: runner) else {
            return false
        }

        let operation = UUID()
        func record(_ outcome: ActivityRecord.Outcome) async throws {
            try await log.append(
                ActivityRecord(
                    operationID: operation, date: Date(), section: .developer,
                    itemPath: machine.path, bytes: machine.allocated ?? 0, outcome: outcome))
        }
        do { try await record(.intent) } catch { return false }
        let result = try? await runner.run(Command(executable: executable, arguments: ["delete", machine.name]))
        let success = result?.terminationReason == .exited && result?.exitStatus == 0
        try? await record(success ? .removedPermanently : .failed(errno: result?.exitStatus ?? -1))
        return success
    }

    @concurrent public static func scan(
        home: String, locator: ToolLocator, runner: any CommandRunning,
        additionalRoots: [String] = [], progress: @Sendable (Double) async -> Void = { _ in }
    ) async -> [VirtualMachine] {
        let home = home.hasSuffix("/") ? String(home.dropLast()) : home
        var machines = [VirtualMachine]()
        var seen = Set<FileIdentity>()
        var states = [String: (VirtualMachine.State, Date?)]()
        struct Candidate {
            let entry: FileEntry
            let provider: String
            let path: String
            let incomplete: Bool
            let extraDisk: String?
        }
        var candidates = [Candidate]()
        // Discovery is short compared to walking the disks. Count each machine
        // separately so a provider with many machines reports progress throughout.
        let discovery = 0.2
        let managers = [
            ("tart", ["list", "--format", "json"], "/.tart/vms"),
            ("limactl", ["list", "--json"], "/.lima"),
        ]
        for (index, manager) in managers.enumerated() {
            await progress(discovery * 0.5 * Double(index) / Double(managers.count))
            let (tool, args, root) = manager
            guard let executable = locator.locate(tool),
                let output = await ToolProbe.output(runner, executable, args)
            else { continue }
            for record in LenientJSON.records(output) {
                let tart = tool == "tart"
                guard !tart || record["Source"] as? String == "local",
                    let name = record[tart ? "Name" : "name"] as? String, !name.contains("/")
                else { continue }
                let path = home + root + "/" + name
                if !tart && record["dir"] as? String != path { continue }
                let status = (record[tart ? "State" : "status"] as? String)?.lowercased()
                let state: VirtualMachine.State =
                    status == "running" ? .running : status == "stopped" ? .stopped : .unknown
                let date = (record["Accessed"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
                states[path] = (state, date)
            }
        }
        let roots = [
            ".tart/vms", ".lima", ".colima/_lima", ".config/colima/_lima",
            "Library/Containers/com.utmapp.UTM/Data/Documents", "Documents", "Documents/Virtual Machines.localized",
            "Virtual Machines.localized", "Virtual Machines", "Documents/UTM", "Documents/QEMU",
            ".local/share/libvirt/images", "VirtualBox VMs", "Parallels", "Documents/Parallels",
            "Documents/Virtual Machines", ".android/avd", ".local/share/containers/podman/machine/applehv",
            ".local/share/containers/podman/machine/qemu", ".local/share/containers/podman/machine/libkrun",
            "Library/Containers/com.docker.docker/Data/vms", ".rd/lima", ".orbstack/data",
            "Library/Application Support/multipassd/vault/instances",
        ]
        let shared =
            home == NSHomeDirectory()
            ? [
                "/Users/Shared/Parallels",
                "/private/var/root/Library/Application Support/multipassd/vault/instances",
            ] : []
        let locations = roots.map { home + "/" + $0 } + shared + additionalRoots
        for (index, root) in locations.enumerated() {
            await progress(discovery * 0.5 * (1 + Double(index) / Double(locations.count)))
            guard let directory = try? OpenDirectory(path: root), let entries = try? directory.entries() else {
                continue
            }
            for entry in entries where !entry.name.hasPrefix(".") && !entry.isMountPoint {
                if Task.isCancelled { return [] }
                let path = root + "/" + entry.name
                let ext = (entry.name as NSString).pathExtension.lowercased()
                let isFolder = entry.kind == .directory
                guard isFolder || entry.kind == .file, !seen.contains(entry.identity) else { continue }
                var provider: String?
                var incomplete = false
                var extraDisk: String?
                if isFolder {
                    if let bundle = bundles[ext] {
                        provider = bundle
                    } else if root.hasSuffix("/.android/avd") && ext == "avd" {
                        provider = "Android Emulator"
                    } else if let child = try? directory.openChild(named: entry.name), let files = try? child.entries()
                    {
                        let names = Set(files.filter { $0.kind == .file }.map(\.name))
                        if root.hasSuffix("/.tart/vms") {
                            provider = "Tart"
                            incomplete = !names.isSuperset(of: ["disk.img", "config.json"])
                        } else if root.hasSuffix("/_lima") && !entry.name.hasPrefix("_") {
                            provider = "Colima"
                            extraDisk = root + "/_disks/" + entry.name
                        } else if root.hasSuffix("/.lima") || root.hasSuffix("/.rd/lima") {
                            guard !entry.name.hasPrefix("_") else { continue }
                            provider = root.hasSuffix("/.lima") ? "Lima" : "Rancher Desktop"
                            incomplete = !names.contains("lima.yaml")
                        } else if root.hasSuffix("/com.docker.docker/Data/vms") {
                            provider = "Docker Desktop"
                        } else if root.hasSuffix("/vault/instances") {
                            provider = "Multipass"
                        } else if names.contains(where: { $0.hasSuffix(".vbox") }) {
                            provider = "VirtualBox"
                        } else if names.contains(where: { $0.hasSuffix(".vmx") }) {
                            provider = "VMware Fusion"
                        } else if names.contains("config.pvs") {
                            provider = "Parallels"
                        } else if names.contains("lima.yaml") {
                            provider = "Lima"
                        }
                    }
                } else if root.hasSuffix("/.orbstack/data") && entry.name.hasSuffix(".img") {
                    provider = "OrbStack"
                } else if root.contains("/podman/machine/") && (disks.contains(ext) || ext == "raw") {
                    provider = "Podman"
                } else if disks.contains(ext) {
                    provider = ext.hasPrefix("qcow") ? "QEMU disk" : "Virtual disk"
                }
                guard let provider, seen.insert(entry.identity).inserted else { continue }
                candidates.append(
                    Candidate(
                        entry: entry, provider: provider, path: path, incomplete: incomplete, extraDisk: extraDisk))
            }
        }
        for (index, candidate) in candidates.enumerated() {
            if Task.isCancelled { return [] }
            await progress(discovery + (1 - discovery) * Double(index) / Double(candidates.count))
            let entry = candidate.entry
            let size =
                entry.kind == .directory ? await ToolProbe.allocatedSize(of: candidate.path) : entry.size.allocated
            let extraDisk = await ToolProbe.allocatedSize(of: candidate.extraDisk)
            let state = states[candidate.path]
            machines.append(
                VirtualMachine(
                    name: entry.name, provider: candidate.provider, path: candidate.path,
                    allocated: size.map { $0 + (extraDisk ?? 0) }, state: state?.0 ?? .unknown,
                    lastUsed: state?.1, modified: entry.modificationDate, incomplete: candidate.incomplete,
                    identity: entry.identity))
        }
        await progress(1)
        return machines.sorted { ($0.allocated ?? 0) > ($1.allocated ?? 0) }
    }
}
