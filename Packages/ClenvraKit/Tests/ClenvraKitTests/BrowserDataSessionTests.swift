import Darwin
import Foundation
import Testing

@testable import ClenvraKit

private struct BrowserScratchTrash: TrashOperations {
    let directory: String

    func moveToTrash(path: String) throws -> String {
        let destination = directory + "/" + UUID().uuidString
        guard rename(path, destination) == 0 else { throw FileSystemError.current("rename", path) }
        return destination
    }
}

@MainActor
@Suite("BrowserDataSession")
struct BrowserDataSessionTests {
    private let scratch: TemporaryDirectory
    private let fixture: FixtureBuilder

    init() throws {
        scratch = try TemporaryDirectory()
        fixture = FixtureBuilder(root: scratch.url)
        try fixture.directory(".Trash")
    }

    private var home: String { scratch.url.path(percentEncoded: false).trimmingTrailingSlash }
    private func path(_ relative: String) -> String { fixture.url(relative).path(percentEncoded: false) }

    private func makeSession(running: Set<String> = []) -> BrowserDataSession {
        let policy = ProtectionPolicy(home: home)
        let ownerState: @Sendable (String) -> OwnerState = { running.contains($0) ? .running : .notRunning }
        return BrowserDataSession(
            home: home, policy: policy, ownerState: ownerState,
            deleter: DeletionExecutor(
                gate: DeletionGate(policy: policy, ownerState: ownerState),
                log: ActivityLog(directory: fixture.url("log")),
                trash: BrowserScratchTrash(directory: path(".Trash"))))
    }

    @Test("Permanent cleanup bypasses Trash only for reviewed files and folders")
    func permanentCleanup() async throws {
        let base = "Library/Application Support/Google/Chrome/Default/"
        try fixture.file(base + "History", bytes: 4096)
        try fixture.file(base + "Cache/data/file", bytes: 4096)
        try fixture.file(base + "Cookies", bytes: 4096)
        let session = makeSession()
        await session.scan()
        session.select(.recommended)
        session.setSelected(true, browser: .chrome, dataType: .history)
        let preview = await session.clean(mode: .irreversible, dryRun: true)
        #expect(preview.wouldRemoveCount == 2)
        #expect(FileManager.default.fileExists(atPath: path(base + "History")))
        let result = await session.clean(mode: .irreversible)
        #expect(result.removedPermanentlyCount == 2)
        #expect(result.movedToTrashCount == 0)
        #expect(result.problems.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: path(base + "History")))
        #expect(!FileManager.default.fileExists(atPath: path(base + "Cache")))
        #expect(FileManager.default.fileExists(atPath: path(base + "Cookies")))
        #expect(try FileManager.default.contentsOfDirectory(atPath: path(".Trash")).isEmpty)
        #expect(session.selection.isEmpty)
    }

    @Test("Permanent cleanup refuses a replaced file and reports the problem")
    func permanentRefusal() async throws {
        let base = "Library/Application Support/Google/Chrome/Default/History"
        try fixture.file(base, bytes: 4096)
        let session = makeSession()
        await session.scan()
        session.select(.all)
        try FileManager.default.moveItem(atPath: path(base), toPath: path(base + ".old"))
        try fixture.file(base, bytes: 4096)
        let result = await session.clean(mode: .irreversible)
        #expect(result.problems.count == 1)
        #expect(result.removedPermanentlyCount == 0)
        #expect(FileManager.default.fileExists(atPath: path(base)))
    }

    @Test("Cancelling the scan never publishes partial results or selects data")
    func cancelScan() async throws {
        try fixture.file("Library/Caches/Google/Chrome/Default/Cache/file", bytes: 512)
        let session = makeSession()
        let task = Task { await session.scan() }
        task.cancel()
        await task.value
        #expect(session.phase == .idle)
        #expect(session.items.isEmpty)
        #expect(session.selection.isEmpty)
        await session.scan()
        #expect(session.items.count == 1)
    }

    @Test("Browser cleanup presets, mixed selection and Trash rescan stay inside the reviewed roots")
    func browserCleanupFlow() async throws {
        let cache = "Library/Caches/Google/Chrome/Default"
        let profile = "Library/Application Support/Google/Chrome/Default"
        try fixture.file(cache + "/Cache/data", bytes: 8192)
        for file in ["History", "Cookies", "Web Data", "Login Data"] {
            try fixture.file(profile + "/" + file, bytes: 400)
        }
        try fixture.file("Library/Caches/com.apple.Safari/Cache.db", bytes: 512)
        let session = makeSession(running: [Browser.safari.bundleIdentifier])
        await session.scan()
        #expect(session.completedBrowsers == Browser.allCases.count)
        #expect(session.selection.isEmpty)
        session.select(.recommended)
        #expect(session.selection == [path(cache)])
        session.select(.none)
        #expect(session.selection.isEmpty)
        session.select(.all)
        #expect(session.selectedCount == 3)
        session.setSelected(false, browser: .chrome, dataType: .history)
        #expect(session.selection == [path(cache), path(profile + "/Cookies")])
        _ = await session.clean()
        #expect(session.selection.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: path(cache)))
        #expect(!FileManager.default.fileExists(atPath: path(profile + "/Cookies")))
        #expect(try FileManager.default.contentsOfDirectory(atPath: path(".Trash")).count == 2)
        for file in ["History", "Web Data", "Login Data"] {
            #expect(FileManager.default.fileExists(atPath: path(profile + "/" + file)))
        }
        #expect(session.items.contains { $0.browser == .safari && $0.status == .inUse })
    }

    @Test("scan never selects browser data and selection is explicit per data type")
    func optInSelection() async throws {
        let root = "Library/Application Support/Google/Chrome/Default"
        try fixture.file(root + "/History", bytes: 100)
        try fixture.file(root + "/Cookies", bytes: 200)
        try fixture.file(root + "/Sessions/Session_1", bytes: 300)
        let session = makeSession()

        await session.scan()

        #expect(session.phase == .ready)
        #expect(session.selection.isEmpty)
        #expect(session.selectedCount == 0)
        #expect(session.groups.count == 3)
        session.setSelected(true, browser: .chrome, dataType: .history)
        #expect(session.selection == [path(root + "/History")])
        session.setSelected(true, browser: .chrome, dataType: .cookies)
        #expect(session.selection == [path(root + "/History"), path(root + "/Cookies")])
        session.setSelected(false, browser: .chrome, dataType: .history)
        #expect(session.selection == [path(root + "/Cookies")])
    }

    @Test("dry run and cleaning use the deletion executor and preserve unselected data")
    func cleanThroughTrash() async throws {
        let root = "Library/Application Support/Google/Chrome/Default"
        try fixture.file(root + "/History", bytes: 100)
        try fixture.file(root + "/Cookies", bytes: 200)
        try fixture.file(root + "/Sessions/Session_1", bytes: 300)
        let session = makeSession()
        await session.scan()
        session.setSelected(true, browser: .chrome, dataType: .history)

        let preview = await session.clean(dryRun: true)

        #expect(preview.wouldRemoveCount == 1)
        #expect(preview.movedToTrashCount == 0)
        #expect(FileManager.default.fileExists(atPath: path(root + "/History")))

        let summary = await session.clean()

        #expect(summary.movedToTrashCount == 1)
        #expect(summary.problems.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: path(root + "/History")))
        #expect(FileManager.default.fileExists(atPath: path(root + "/Cookies")))
        #expect(FileManager.default.fileExists(atPath: path(root + "/Sessions")))
        #expect(session.selection.isEmpty)
    }

    @Test("directory-backed sessions and site data are gated and moved as complete folders")
    func cleanDirectories() async throws {
        let root = "Library/Application Support/Google/Chrome/Default"
        try fixture.file(root + "/Sessions/Session_1", bytes: 100)
        try fixture.file(root + "/Local Storage/leveldb/000003.log", bytes: 200)
        let session = makeSession()
        await session.scan()
        session.setSelected(true, browser: .chrome, dataType: .sessions)
        session.setSelected(true, browser: .chrome, dataType: .siteData)

        let summary = await session.clean()

        #expect(summary.movedToTrashCount == 2)
        #expect(summary.problems.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: path(root + "/Sessions")))
        #expect(!FileManager.default.fileExists(atPath: path(root + "/Local Storage")))
    }

    @Test("a running browser cannot be selected and the gate still blocks a stale selection")
    func runningBrowserCannotClean() async throws {
        let root = "Library/Application Support/Google/Chrome/Default"
        try fixture.file(root + "/History", bytes: 100)
        let session = makeSession(running: ["com.google.Chrome"])
        await session.scan()
        let history = path(root + "/History")

        session.toggle(history)
        #expect(session.selection.isEmpty)
        let summary = await session.clean()
        #expect(summary.movedToTrashCount == 0)
        #expect(FileManager.default.fileExists(atPath: history))
    }

    @Test("Firefox history discloses that places.sqlite also contains bookmarks")
    func firefoxWarningIsVisibleToSession() async throws {
        let root = "Library/Application Support/Firefox/Profiles/default"
        try fixture.file(root + "/places.sqlite", bytes: 100)
        try fixture.directory("Library/Application Support/Firefox")
        // A missing profiles.ini falls back to the profile directory fixture.
        let session = makeSession()
        await session.scan()

        let group = try #require(session.groups.first { $0.browser == .firefox && $0.dataType == .history })
        #expect(group.removesBookmarks)
        #expect(group.warning.contains("bookmarks"))
        #expect(group.items.allSatisfy { !$0.isSelectedByDefault })
    }
}

extension String {
    fileprivate var trimmingTrailingSlash: String {
        count > 1 && hasSuffix("/") ? String(dropLast()) : self
    }
}
