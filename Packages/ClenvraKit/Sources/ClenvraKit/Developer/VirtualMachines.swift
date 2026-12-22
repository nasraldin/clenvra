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

    /// Only offer a command for a known, stopped local instance. Never run it or force shutdown.
    public var removalCommand: String? {
        guard !incomplete, state == .stopped, ColimaAdapter.isProfileName(name), !name.hasPrefix("-") else {
            return nil
        }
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

    @concurrent public static func scan(
        home: String, locator: ToolLocator, runner: any CommandRunning,
        additionalRoots: [String] = []
    ) async -> [VirtualMachine] {
        let home = home.hasSuffix("/") ? String(home.dropLast()) : home
        var machines = [VirtualMachine]()
        var seen = Set<FileIdentity>()
        var states = [String: (VirtualMachine.State, Date?)]()
        for (tool, args, root) in [
            ("tart", ["list", "--format", "json"], "/.tart/vms"),
            ("limactl", ["list", "--json"], "/.lima"),
        ] {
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
        for root in roots.map({ home + "/" + $0 }) + shared + additionalRoots {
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
                var extraDisk: Int64?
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
                            extraDisk = await ToolProbe.allocatedSize(of: root + "/_disks/" + entry.name)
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
                let size = isFolder ? await ToolProbe.allocatedSize(of: path) : entry.size.allocated
                let state = states[path]
                machines.append(
                    VirtualMachine(
                        name: entry.name, provider: provider, path: path,
                        allocated: size.map { $0 + (extraDisk ?? 0) }, state: state?.0 ?? .unknown,
                        lastUsed: state?.1, modified: entry.modificationDate, incomplete: incomplete))
            }
        }
        return machines.sorted { ($0.allocated ?? 0) > ($1.allocated ?? 0) }
    }
}
