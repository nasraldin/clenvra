import Foundation
import Testing

@testable import ClenvraKit

@MainActor
@Suite("ToolStorageSession")
struct ToolStorageSessionTests {
    private let scratch: TemporaryDirectory
    private let fixture: FixtureBuilder
    private let runner = FakeCommandRunner()

    init() throws {
        scratch = try TemporaryDirectory()
        fixture = FixtureBuilder(root: scratch.url)
        try fixture.file("bin/pnpm", bytes: 1)
        try fixture.setPermissions("bin/pnpm", 0o755)
        try fixture.file("home/store/v10/blob", bytes: 20_000)
        runner.stub(path("bin/pnpm"), ["store", "path"], stdout: path("home/store") + "\n")
    }

    private func path(_ relative: String) -> String { fixture.url(relative).path(percentEncoded: false) }

    private func session() -> ToolStorageSession {
        let pnpm = ToolAdapters.standard.filter { $0.id == "pnpm" }
        return ToolStorageSession(
            adapters: pnpm, locator: ToolLocator(searchPath: [path("bin")]), runner: runner, home: path("home"),
            log: ActivityLog(directory: fixture.url("log")))
    }

    @Test("Smart Clean shares recommendations, preview and execution with tool commands", arguments: [0, 3])
    func combinedCleanup(status: Int32) async throws {
        let home = StorageScanner.normalize(path("home"))
        let policy = ProtectionPolicy(home: home)
        let provider = PolicyProvider(policy)
        try fixture.file("home/Library/Caches/test/blob", bytes: 12_000)
        let files = CleanupSession(
            rules: RuleCatalog.standard.filter { $0.id == "caches.user" },
            section: .cleanup, home: home, policy: policy, ownerState: { _ in .notRunning },
            deleter: DeletionExecutor(
                gate: DeletionGate(policy: policy, ownerState: { _ in .notRunning }),
                log: ActivityLog(directory: fixture.url("log"))), recommendOnlyReclaimable: true)
        // The store is also visible to the app cache rule. It must only run via the manager.
        try fixture.file("home/Library/Caches/pnpm/v10/blob", bytes: 20_000)
        runner.stub(path("bin/pnpm"), ["store", "path"], stdout: path("home/Library/Caches/pnpm") + "\n")
        let smart = session()
        files.configureSmartTools(smart, policy: provider)
        runner.stub(path("bin/pnpm"), ["store", "prune"], status: status)
        await files.scan()
        #expect(files.checkedCommands == ["pnpm.store"])
        #expect(files.selectedCount == 2)
        #expect(files.selectedBytes == files.recommendedBytes)
        files.setCommands([])
        await files.scan()
        #expect(files.checkedCommands.isEmpty)
        files.restoreRecommendations()
        let preview = await files.clean(dryRun: true)
        #expect(preview.previewCommands == ["pnpm store prune"])
        #expect(!runner.commands.contains { $0.arguments == ["store", "prune"] })
        let result = await files.clean(mode: .irreversible)
        #expect(result.removedPermanentlyCount == 1)
        #expect(result.commands.map(\.succeeded) == [status == 0])
        #expect(runner.commands.filter { $0.arguments == ["store", "prune"] }.count == 1)
        #expect(FileManager.default.fileExists(atPath: path("home/Library/Caches/pnpm/v10/blob")))
        #expect(files.selection.isEmpty)
        #expect(files.selectedCount == 1)
        provider.update(ProtectionPolicy(home: home, exclusions: [path("home/Library/Caches/pnpm/v10")]))
        let blocked = await files.clean()
        #expect(blocked.commands.map(\.succeeded) == [false])
        #expect(files.commands.isEmpty)
        #expect(runner.commands.filter { $0.arguments == ["store", "prune"] }.count == 1)
    }

    @Test("inspecting lists each installed tool with its size and cleanup command")
    func inspect() async throws {
        let session = session()

        #expect(session.lastScanned == nil)
        await session.inspect()

        #expect(session.lastScanned != nil)
        #expect(session.phase == .ready)
        let row = try #require(session.rows.first)
        #expect(row.id == "pnpm.store")
        #expect((row.size ?? 0) > 0)
        #expect(row.cleanup?.summary == "pnpm store prune")
    }

    @Test("running a cleanup streams output, logs the command and refreshes the sizes")
    func runCleanup() async throws {
        runner.stub(
            path("bin/pnpm"), ["store", "prune"], stdout: "Removed 12 packages\n",
            lines: [OutputLine(stream: .standardOutput, text: "Removed 12 packages")])
        let session = session()
        await session.inspect()

        let result = try #require(await session.runCleanup(rowID: "pnpm.store"))

        #expect(result.exitStatus == 0)
        #expect(session.lastRun?.output.map(\.text) == ["Removed 12 packages"])
        #expect(session.lastRun?.rowID == "pnpm.store")
        #expect(runner.commands.filter { $0.arguments == ["store", "path"] }.count == 2)
        let records = try await ActivityLog(directory: fixture.url("log")).readAll().records
        #expect(records.map(\.outcome) == [.intent, .removedPermanently])
        #expect(records.allSatisfy { $0.section == .developer && $0.itemPath == path("home/store") })
    }

    @Test("a failing command is logged as failed with its exit status")
    func failingCleanup() async throws {
        runner.stub(path("bin/pnpm"), ["store", "prune"], stderr: "boom", status: 3)
        let session = session()
        await session.inspect()

        let result = await session.runCleanup(rowID: "pnpm.store")

        #expect(result?.exitStatus == 3)
        let records = try await ActivityLog(directory: fixture.url("log")).readAll().records
        #expect(records.last?.outcome == .failed(errno: 3))
    }

    /// npm, pnpm and Gradle (no cleanup command), in that order.
    private func threeTools() throws -> ToolStorageSession {
        try fixture.file("bin/npm", bytes: 1)
        try fixture.setPermissions("bin/npm", 0o755)
        try fixture.file("home/.npm/_cacache/blob", bytes: 10_000)
        try fixture.file("home/.gradle/caches/blob", bytes: 10_000)
        runner.stub(path("bin/npm"), ["config", "get", "cache"], stdout: path("home/.npm") + "\n")
        let adapters = ToolAdapters.standard.filter { ["npm", "pnpm", "gradle"].contains($0.id) }
        return ToolStorageSession(
            adapters: adapters, locator: ToolLocator(searchPath: [path("bin")]), runner: runner, home: path("home"),
            log: ActivityLog(directory: fixture.url("log")))
    }

    private var cleanupCommands: [[String]] {
        runner.commands.map(\.arguments).filter { $0 == ["cache", "clean", "--force"] || $0 == ["store", "prune"] }
    }

    @Test("checked tools are cleaned in the order shown; a tool without a command cannot be checked")
    func toolsCleanCheckedInOrder() async throws {
        runner.stub(path("bin/npm"), ["cache", "clean", "--force"], stdout: "npm done\n")
        runner.stub(path("bin/pnpm"), ["store", "prune"], stdout: "pnpm done\n")
        let session = try threeTools()
        await session.inspect()
        #expect(session.rows.map(\.id) == ["npm.cache", "pnpm.store", "gradle.caches"])

        session.toggleChecked("gradle.caches")
        #expect(session.checked.isEmpty)
        session.toggleChecked("pnpm.store")
        session.toggleChecked("npm.cache")
        session.setChecked(["npm.cache", "pnpm.store", "gradle.caches", "nope"])
        #expect(session.checked == ["npm.cache", "pnpm.store"])
        #expect(session.checkedRows.map(\.id) == ["npm.cache", "pnpm.store"])

        let runs = await session.runCheckedCleanups()

        #expect(runs.map(\.rowID) == ["npm.cache", "pnpm.store"])
        #expect(runs.allSatisfy { $0.result?.exitStatus == 0 })
        #expect(cleanupCommands == [["cache", "clean", "--force"], ["store", "prune"]])
        #expect(session.lastBatch?.map(\.rowID) == ["npm.cache", "pnpm.store"])
        #expect(session.checked.isEmpty)
        #expect(session.phase == .ready)
        let records = try await ActivityLog(directory: fixture.url("log")).readAll().records
        #expect(records.map(\.outcome) == [.intent, .removedPermanently, .intent, .removedPermanently])
    }

    @Test("a failing tool is reported and the next checked tool still runs")
    func toolFailureDoesNotStopOthers() async throws {
        // npm's cleanup is not scripted, so the runner throws for it; pnpm fails with a status.
        runner.stub(path("bin/pnpm"), ["store", "prune"], stderr: "boom", status: 3)
        let session = try threeTools()
        await session.inspect()
        session.setChecked(["npm.cache", "pnpm.store"])

        let runs = await session.runCheckedCleanups()

        #expect(runs.map(\.rowID) == ["npm.cache", "pnpm.store"])
        #expect(runs[0].result == nil)
        #expect(runs[1].result?.exitStatus == 3)
        #expect(cleanupCommands == [["cache", "clean", "--force"], ["store", "prune"]])
        let records = try await ActivityLog(directory: fixture.url("log")).readAll().records
        #expect(records.map(\.outcome) == [.intent, .failed(errno: -1), .intent, .failed(errno: 3)])
    }

    @Test("rows without a cleanup command, or unknown rows, cannot be run")
    func unknownRow() async {
        let session = session()
        await session.inspect()

        #expect(await session.runCleanup(rowID: "nope") == nil)
        #expect(runner.commands.allSatisfy { $0.arguments != ["store", "prune"] })
    }
}
