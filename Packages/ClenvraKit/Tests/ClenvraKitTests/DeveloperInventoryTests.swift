import Foundation
import Testing

@testable import ClenvraKit

@Suite("Developer inventory")
struct DeveloperInventoryTests {
    @Test func olderVersionsWithinPlatform() {
        let rows = SimulatorAdapter.parseRuntimes(
            """
            {"a":{"runtimeIdentifier":"com.apple.CoreSimulator.SimRuntime.iOS-27-2","version":"27.2",
                "sizeBytes":8315434484,"state":"Ready","lastUsedAt":"2026-12-20T16:16:36Z"},
             "b":{"runtimeIdentifier":"com.apple.CoreSimulator.SimRuntime.iOS-27-10","version":"27.10","state":"Ready"},
             "c":{"runtimeIdentifier":"com.apple.CoreSimulator.SimRuntime.watchOS-11-0","version":"11.0","state":"Ready"}}
            """)
        #expect(rows.map(\.olderRuntime) == [true, false, false])
        #expect(rows.first?.size == 8_315_434_484)
        #expect(rows.first?.lastUsed != nil)
    }

    @Test func virtualMachines() async throws {
        let root = try TemporaryDirectory()
        let home = root.url.path
        let files = FileManager.default
        for folder in [
            ".tart/vms/ci", ".tart/vms/broken", ".lima/dev", ".lima/_networks", "Documents/Test.utm",
            "Parallels/Win.pvm", "VirtualBox VMs/Linux", "Virtual Machines/Mac.vmwarevm",
        ] {
            try files.createDirectory(atPath: home + "/" + folder, withIntermediateDirectories: true)
        }
        for file in [
            ".tart/vms/ci/disk.img", ".tart/vms/ci/config.json", ".lima/dev/lima.yaml",
            "VirtualBox VMs/Linux/Linux.vbox", "tart", "limactl",
        ] {
            try Data([1]).write(to: root.url.appending(path: file))
        }
        for tool in ["tart", "limactl"] { #expect(chmod(home + "/" + tool, 0o755) == 0) }
        let runner = FakeCommandRunner()
        runner.stub(
            home + "/tart", ["list", "--format", "json"],
            stdout:
                #"[{"Name":"ci","Source":"local","State":"stopped","Accessed":"2026-12-20T16:16:36Z"}]"#)
        runner.stub(
            home + "/limactl", ["list", "--json"],
            stdout:
                #"{"name":"dev","dir":"\#(home)/.lima/dev","status":"Running"}"#)
        let rows = await VirtualMachineInventory.scan(
            home: home + "/", locator: ToolLocator(searchPath: [home]),
            runner: runner, additionalRoots: [home + "/Documents"])
        #expect(rows.count == 7)
        #expect(rows.compactMap(\.removalCommand) == ["tart delete ci"])
        #expect(rows.first { $0.name == "ci" }?.lastUsed != nil)
        #expect(rows.first { $0.name == "dev" }?.state == .running)
        #expect(rows.first { $0.name == "broken" }?.incomplete == true)
        #expect(runner.commands.allSatisfy { $0.arguments.first == "list" })
    }

    @Test func temporaryCachesRespectAgeAndScope() async throws {
        let root = try TemporaryDirectory()
        let path = root.url.path(percentEncoded: false)
        for folder in [
            "Job/dd/Build/Intermediates.noindex", "Job/dd/Build/Products", "Job/dd/CompilationCache.noindex",
            "Job/dd/Logs", "Unrelated/CompilationCache.noindex",
        ] {
            try FileManager.default.createDirectory(atPath: path + "/" + folder, withIntermediateDirectories: true)
            try Data(repeating: 1, count: 8192).write(to: root.url.appending(path: folder + "/file"))
        }
        try Data([1]).write(to: root.url.appending(path: "Job/dd/info.plist"))
        let recent = try await RuleScanner.temporaryCaches(root: path, cutoff: .distantPast, executor: .shared)
        #expect(recent.items.isEmpty)
        let old = try await RuleScanner.temporaryCaches(root: path, cutoff: .distantFuture, executor: .shared)
        #expect(old.items.map(\.name).sorted() == ["CompilationCache.noindex", "Intermediates.noindex"])
    }
}
