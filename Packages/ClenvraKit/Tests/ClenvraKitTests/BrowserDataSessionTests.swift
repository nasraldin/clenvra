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

    private func makeSession(running: Set<String> = [], inventory: [Browser] = []) -> BrowserDataSession {
        let policy = ProtectionPolicy(home: home)
        let ownerState: @Sendable (String) -> OwnerState = { running.contains($0) ? .running : .notRunning }
        return BrowserDataSession(
            home: home, policy: policy, ownerState: ownerState,
            deleter: DeletionExecutor(
                gate: DeletionGate(policy: policy, ownerState: ownerState),
                log: ActivityLog(directory: fixture.url("log")),
                trash: BrowserScratchTrash(directory: path(".Trash"))), inventory: { inventory })
    }

    @Test("Safari combines both cache folders under one checkbox while keeping their cleanup roots")
    func safariCacheGroup() async throws {
        let shared = "Library/Caches/com.apple.Safari"
        let container = "Library/Containers/com.apple.Safari/Data/" + shared
        let files = [shared + "/one", shared + "/two", container + "/WebKitCache/entry"]
        for file in files + ["Library/Safari/History.db"] { try fixture.file(file, bytes: 4096) }
        let session = makeSession()
        await session.scan()
        let caches = session.groups.filter { $0.browser == .safari && $0.dataType == .caches }
        #expect(caches.count == 1)
        let group = try #require(caches.first)
        #expect(group.items.count == 3)
        #expect(Set(group.items.map(\.ruleRoot)) == [path(shared), path(container)])
        session.setSelected(true, groupID: group.id)
        #expect(session.selection == [path(shared + "/one"), path(shared + "/two"), path(container + "/WebKitCache")])
        let summary = await session.clean()
        #expect(summary.movedToTrashCount == 3)
        #expect(session.items.map(\.path) == [path("Library/Safari/History.db")])
    }

    @Test("An open Safari tab database blocks its sidecars, not history, including when opened after review")
    func safariOpenFiles() async throws {
        let tabs = "Library/Safari/SafariTabs.db"
        for file in [tabs, tabs + "-shm", tabs + "-wal", "Library/Safari/History.db"] {
            try fixture.file(file, bytes: 4096)
        }
        let session = makeSession()
        await session.scan()
        session.setSelected(true, browser: .safari, dataType: .sessions)
        #expect(session.selection.count == 3)
        // A separate process holds the database just like SafariBookmarksSyncAgent. The test
        // runner itself is concurrently opening and closing many unrelated descriptors.
        let agent = Process()
        agent.executableURL = URL(filePath: "/bin/sleep")
        agent.arguments = ["90"]
        let input = try FileHandle(forReadingFrom: fixture.url(tabs))
        agent.standardInput = input
        try agent.run()
        defer { agent.terminate() }
        try input.close()
        let report = await session.clean()
        #expect(report.movedToTrashCount == 0)
        #expect(report.problems.count == 3)
        #expect(session.items.filter { $0.status == .inUse }.count == 3)
        session.select(.all)
        #expect(session.selection == [path("Library/Safari/History.db")])
    }

    @Test("A new browser must own web schemes and HTML documents, not just handle links")
    func identifyBrowser() {
        let schemes = ["CFBundleURLSchemes": ["http", "https"]]
        var info: [String: Any] = ["CFBundleURLTypes": [schemes]]
        func identify(_ id: String = "org.example.NewBrowser") -> Browser? {
            BrowserInventory.identify(id: id, name: "New Browser", info: info)
        }
        #expect(identify() == nil)
        info["CFBundleDocumentTypes"] = [["LSItemContentTypes": ["public.html"]]]
        #expect(identify()?.bundleIdentifier == "org.example.NewBrowser")
        #expect(identify("../other") == nil)
        #expect(identify("com.google.Chrome") == .chrome)
        info["CFBundleURLTypes"] = [["CFBundleURLSchemes": ["http", "https"], "LSHandlerRank": "Alternate"]]
        #expect(identify() == nil)
    }

    @Test("Discovered browsers clean only reviewed stores and preserve unrelated and shared files")
    func additionalProfiles() async throws {
        let ids = [
            "org.example.NewBrowser", "org.ladybird.Ladybird", "org.torproject.torbrowser", "dev.serafim.fast",
            "com.ardia.browser", "company.thebrowser.dia", "net.imput.helium", "com.officecommun.search",
        ]
        let browsers = ids.map { Browser(rawValue: $0, displayName: $0, bundleIdentifier: $0) }
        let support = "Library/Application Support/"
        let tor = support + "TorBrowser-Data/Browser/"
        let lady = support + "Ladybird/Profiles/default/"
        let web = "Library/WebKit/com.officecommun.search/WebsiteData/"
        let space = "space-00000000-0000-0000-0000-000000000001"
        let folders = [
            "org.example.NewBrowser", "Yab/Chromium", "com.ardia.browser/Chromium", "Dia/User Data", "net.imput.helium",
        ]
        for folder in folders { try fixture.file(support + folder + "/Local State", bytes: 1) }
        try fixture.directory(tor)
        try Data("[Profile0]\nName=Private\nIsRelative=1\nPath=main.default\n[Profile1]\nPath=../../Other\n".utf8)
            .write(to: fixture.url(tor + "profiles.ini"))
        let targets = [
            lady + "History.db", lady + "Sessions.db", tor + "main.default/cookies.sqlite",
            tor + "Caches/main.default/cache2/entry", web + "IndexedDB/item",
            support + "Yab/Chromium/" + space + "/History", support + "Dia/User Data/Profile 1/History",
            support + "Dia/User Data/Default/Cookies", support + "net.imput.helium/Default/Sessions_Encrypted/tab",
            "Library/Caches/com.ardia.browser/Chromium/Default/Cache/item",
            support + "org.example.NewBrowser/Default/Cache/item",
        ]
        try fixture.directory(support + "com.ardia.browser/Chromium/Default")
        let keep = [
            lady + "Ladybird.db", web + "MediaKeys/key", support + "Other/cookies.sqlite",
            support + "Yab/Chromium/space-not-a-uuid/History", support + "Dia/User Data/Default/Login Data",
            support + "org.example.NewBrowser/Default/Bookmarks",
        ]
        for file in targets + keep { try fixture.file(file, bytes: 4096) }
        let session = makeSession(inventory: browsers)
        await session.scan()
        #expect(session.selection.isEmpty)
        #expect(session.profiles.filter { $0.browser.bundleIdentifier == "company.thebrowser.dia" }.count == 2)
        #expect(session.items.count == targets.count)
        #expect(session.items.allSatisfy { $0.ownerBundleID == $0.browser.bundleIdentifier })
        session.select(.all)
        let summary = await session.clean()
        #expect(summary.movedToTrashCount == targets.count)
        for file in targets { #expect(!FileManager.default.fileExists(atPath: path(file))) }
        for file in keep { #expect(FileManager.default.fileExists(atPath: path(file))) }
        #expect(session.items.isEmpty)
    }

    @Test("A running discovered browser and a symlinked profile stay outside cleanup")
    func blockedAdditionalProfile() async throws {
        let id = "org.example.NewBrowser"
        let browser = Browser(rawValue: id, displayName: "Example", bundleIdentifier: id)
        let base = "Library/Application Support/" + id + "/"
        try fixture.file(base + "Local State", bytes: 1)
        try fixture.file(base + "Default/History", bytes: 1)
        try FileManager.default.createSymbolicLink(
            atPath: path(base + "Profile 1"), withDestinationPath: path(base + "Default"))
        let session = makeSession(running: [id], inventory: [browser])
        await session.scan()
        #expect(session.items.map(\.status) == [.inUse])
        #expect(session.issues[browser]?.contains { $0.path == path(base + "Profile 1") } == true)
        session.select(.all)
        #expect(session.selection.isEmpty)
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
