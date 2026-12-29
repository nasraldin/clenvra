import Darwin
import Foundation
import Observation
import Synchronization
import Testing

@testable import ClenvraKit

/// Moves items into a `.Trash` folder inside the test directory.
private struct ScratchTrash: TrashOperations {
    let directory: String

    func moveToTrash(path: String) throws -> String {
        let destination = directory + "/" + UUID().uuidString
        guard rename(path, destination) == 0 else { throw FileSystemError.current("rename", path) }
        return destination
    }
}

@MainActor
@Suite("CleanupSession")
struct CleanupSessionTests {
    private let scratch: TemporaryDirectory
    private let fixture: FixtureBuilder

    init() throws {
        scratch = try TemporaryDirectory()
        fixture = FixtureBuilder(root: scratch.url)
        try fixture.directory(".Trash")
        try fixture.file("Library/Caches/com.vendor.big/blob", bytes: 300_000)
        try fixture.file("Library/Caches/com.vendor.small/blob", bytes: 1_000)
        try fixture.file("Downloads/Installer.dmg", bytes: 5_000)
    }

    private var home: String { String(scratch.url.path(percentEncoded: false).dropLast()) }
    private func path(_ relative: String) -> String { fixture.url(relative).path(percentEncoded: false) }

    private var rules: [CleanupRule] {
        RuleCatalog.standard.filter { ["caches.user", "installers.downloads"].contains($0.id) }
    }

    private func session(
        running: Set<String> = [], smart: Bool = false, activity: (@Sendable (String) -> OwnerState)? = nil
    ) -> CleanupSession {
        let policy = ProtectionPolicy(home: home)
        let ownerState: @Sendable (String) -> OwnerState = activity ?? { running.contains($0) ? .running : .notRunning }
        return CleanupSession(
            rules: smart ? RuleCatalog.smartClean(temporaryDirectory: path("Temp")) : rules, section: .cleanup,
            home: home, policy: policy, ownerState: ownerState,
            deleter: DeletionExecutor(
                gate: DeletionGate(policy: policy, ownerState: ownerState),
                log: ActivityLog(directory: fixture.url("log")),
                trash: ScratchTrash(directory: path(".Trash"))), recommendOnlyReclaimable: smart,
            extraRules: { smart ? [RuleCatalog.profileCaches(installed: [])] : [] })
    }

    @Test(
        "System Junk and Smart Clean preserve nested protected paths without keeping the whole cache",
        arguments: [true, false])
    func partialCache(smart: Bool) async throws {
        let root = "Library/Caches/com.vendor.big"
        try fixture.file(root + "/credentialsFolder/secret.pem", bytes: 4096)
        try fixture.file(root + "/credentialsFolder/log", bytes: 4096)
        let session = session(smart: smart)
        await session.scan()
        session.toggle(path("Library/Caches/com.vendor.small"))
        let preview = await session.clean(dryRun: true)
        #expect(preview.wouldRemoveCount == 2)
        let result = await session.clean(mode: .irreversible)
        #expect(result.removedPermanentlyCount == 2)
        #expect(result.problems.map(\.path) == [path(root + "/credentialsFolder/secret.pem")])
        #expect(FileManager.default.fileExists(atPath: path(root + "/credentialsFolder/secret.pem")))
        #expect(!FileManager.default.fileExists(atPath: path(root + "/blob")))
        #expect(!FileManager.default.fileExists(atPath: path(root + "/credentialsFolder/log")))
    }

    @Test("Smart Clean offers Trash and temporary files for explicit review")
    func smartScope() {
        let rules = RuleCatalog.smartClean(temporaryDirectory: path("Temp"))
        #expect(
            Set(rules.map(\.category)) == [
                .appCaches, .browserCaches, .logs, .crashReports, .temporaryFiles, .ideCaches, .xcode, .simulators,
                .deviceUpdates, .projectArtifacts, .trash,
            ])
        #expect(
            rules.allSatisfy {
                $0.action == ($0.category == .trash ? .removePermanently : .moveToTrash) && $0.elevation == .none
            })
        #expect(Set(rules.filter { $0.risk == .review }.map(\.id)) == ["temporaryFiles.user", "trash.user"])
    }

    @Test("Smart Clean empties only reviewed Trash items, including empty folders, and leaves newly trashed caches")
    func smartTrash() async throws {
        try fixture.file(".Trash/old", bytes: 8_000)
        try fixture.directory(".Trash/empty")
        try fixture.file(".Trash/.DS_Store", bytes: 8_000)
        let session = session(smart: true)
        await session.scan()
        #expect(session.selectionIncludesPermanentRemoval)
        #expect(session.selection == session.recommendedPaths)
        #expect(session.selectedBytes == session.recommendedBytes)
        let trash = try #require(session.reviewGroups.first { $0.category == .trash })
        #expect(Set(trash.candidates.map(\.name)) == ["old", "empty"])
        #expect(trash.candidates.allSatisfy { session.selection.contains($0.path) })
        session.setSelected(false, category: .trash)
        await session.scan()
        #expect(!session.selectionIncludesPermanentRemoval)
        session.restoreRecommendations()
        #expect(session.selectionIncludesPermanentRemoval)
        let preview = await session.clean(dryRun: true)
        #expect(preview.wouldRemoveCount == 4)
        try fixture.file(".Trash/later", bytes: 4_000)
        let result = await session.clean()
        #expect(result.removedPermanentlyCount == 2)
        #expect(result.movedToTrashCount == 2)
        #expect(result.problems.isEmpty)
        let remaining = try FileManager.default.contentsOfDirectory(atPath: path(".Trash"))
        #expect(remaining.count == 4)
        #expect(remaining.contains(".DS_Store"))
        #expect(remaining.contains("later"))
        #expect(!remaining.contains("old") && !remaining.contains("empty"))
        #expect(session.selection == Set(remaining.filter { $0 != ".DS_Store" }.map { path(".Trash/" + $0) }))
    }

    @Test("Permanent Smart Clean removes recommended Trash and caches together after review")
    func smartPermanentTrash() async throws {
        try fixture.file(".Trash/old", bytes: 8_000)
        let session = session(smart: true)
        await session.scan()
        #expect(session.selectedCount == 3)
        #expect(session.selectionIncludesPermanentRemoval && session.selectionIncludesTrashableItems)
        let preview = await session.clean(dryRun: true)
        #expect(preview.wouldRemoveCount == 3)
        #expect(FileManager.default.fileExists(atPath: path(".Trash/old")))
        let summary = await session.clean(mode: .irreversible)
        #expect(summary.removedPermanentlyCount == 3)
        #expect(summary.movedToTrashCount == 0)
        #expect(summary.problems.isEmpty)
        #expect(session.reviewGroups.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: path(".Trash")).isEmpty)
    }

    @Test("Smart Clean permanent mode removes profile caches, old build output and firmware but keeps user data")
    func smartPermanent() async throws {
        let chrome = "Library/Application Support/Google/Chrome/Default/"
        let firmware = "Library/iTunes/iPhone Software Updates/Test.ipsw"
        let build = "Projects/old/.next"
        let keep = [
            chrome + "History", chrome + "Cookies", chrome + "Local Storage/data",
            "Library/Application Support/MobileSync/Backup/phone/blob",
            "Projects/old/node_modules/lib/file", "Projects/current/.next/file",
            "Projects/old/next.config.js", "Projects/current/next.config.js", "Downloads/Installer.dmg",
        ]
        for file in keep.dropLast() + [firmware, chrome + "Cache/blob", build + "/file"] {
            try fixture.file(file, bytes: 8_000)
        }
        for file in ["Projects/old/next.config.js", "Projects/old/node_modules", build, build + "/file"] {
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -86400 * 40)], ofItemAtPath: path(file))
        }
        let session = session(smart: true)
        await session.scan()
        session.setSelected(false, category: .appCaches)
        let targets = Set([path(firmware), path(chrome + "Cache"), path(build)])
        #expect(session.selection == targets)
        #expect(session.canDeletePermanently)
        let result = await session.clean(mode: .irreversible)
        #expect(result.removedPermanentlyCount == targets.count)
        #expect(result.movedToTrashCount == 0)
        #expect(result.problems.isEmpty)
        for target in targets { #expect(!FileManager.default.fileExists(atPath: target)) }
        for file in keep { #expect(FileManager.default.fileExists(atPath: path(file))) }
    }

    @Test("Xcode output is removable separately from protected files inside a package checkout")
    func derivedDataCheckout() async throws {
        let root = "Library/Developer/Xcode/DerivedData/Example-abc/"
        let key = root + "SourcePackages/checkouts/GRDB.swift/Tests/TemporaryKey.pfx"
        for file in [key, root + "Build/file", root + "Index.noindex/file", root + "custom/file"] {
            try fixture.file(file, bytes: 8_000)
        }
        let session = session(smart: true)
        await session.scan()
        session.setSelected(false, category: .appCaches)
        #expect(session.selection == [path(root + "Build"), path(root + "Index.noindex")])
        let preview = await session.clean(dryRun: true)
        #expect(preview.wouldRemoveCount == 2)
        let result = await session.clean(mode: .irreversible)
        #expect(result.removedPermanentlyCount == 2)
        #expect(result.problems.isEmpty)
        #expect(FileManager.default.fileExists(atPath: path(key)))
        #expect(FileManager.default.fileExists(atPath: path(root + "custom/file")))
        #expect(session.selection.isEmpty)
        #expect(!session.groups.flatMap(\.candidates).contains { $0.path.hasPrefix(path(root)) })
    }

    @Test("Smart Clean separates unavailable caches and offers newly closed apps once")
    func availableCaches() async throws {
        let open = Mutex(true)
        let session = session(smart: true) { id in
            if id == "com.vendor.small" { return .unknown }
            return open.withLock { $0 } ? .running : .notRunning
        }
        await session.scan()
        #expect(session.reviewGroups.isEmpty)
        #expect(session.recommendedBytes == 0)
        let blocked = session.unavailableGroups.flatMap(\.candidates)
        #expect(blocked.map(\.status) == [.inUse, .ownerUnknown])
        open.withLock { $0 = false }
        await session.scan()
        let cache = path("Library/Caches/com.vendor.big")
        #expect(session.selection == [cache])
        #expect(session.reviewGroups.flatMap(\.candidates).map(\.path) == [cache])
        session.toggle(cache)
        await session.scan()
        #expect(session.selection.isEmpty)
        session.restoreRecommendations()
        let result = await session.clean()
        #expect(result.movedToTrashCount == 1)
        #expect(session.reviewGroups.map(\.category) == [.trash])
        #expect(session.selection == session.recommendedPaths)
        #expect(session.selectionIncludesPermanentRemoval)
        #expect(session.unavailableGroups.flatMap(\.candidates).map(\.status) == [.ownerUnknown])
        #expect(FileManager.default.fileExists(atPath: path("Library/Caches/com.vendor.small/blob")))
    }

    @Test("Smart Clean restores recommendations and trashes only the reviewed files")
    func smartReview() async throws {
        try fixture.file("Library/Caches/Google/Chrome/Default/blob", bytes: 20_000)
        try fixture.file("Library/Application Support/Google/Chrome/Default/History", bytes: 8_000)
        try fixture.file("Library/Developer/Xcode/Archives/Keep.xcarchive/data", bytes: 10_000)
        try fixture.file("Temp/old", bytes: 9_000)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -86400 * 5)], ofItemAtPath: path("Temp/old"))
        let session = session(running: ["com.vendor.small"], smart: true)
        await session.scan()
        let cache = path("Library/Caches/com.vendor.big")
        let browser = path("Library/Caches/Google/Chrome/Default")
        #expect(session.selection == [cache, browser])
        #expect(session.selectedBytes == session.recommendedBytes)
        session.toggle(cache)
        session.toggle(path("Temp/old"))
        #expect(session.selection == [browser, path("Temp/old")])
        session.restoreRecommendations()
        #expect(session.selection == [cache, browser])
        session.toggle(browser)
        let result = await session.clean()
        #expect(result.movedToTrashCount == 1)
        #expect(result.removedPermanentlyCount == 0)
        #expect(!FileManager.default.fileExists(atPath: cache))
        #expect(session.selection.count == 1)
        #expect(session.selectionIncludesPermanentRemoval)
        #expect(!session.selectionIncludesTrashableItems)
        for file in [
            "Temp/old", "Downloads/Installer.dmg", "Library/Caches/com.vendor.small/blob",
            "Library/Caches/Google/Chrome/Default/blob", "Library/Application Support/Google/Chrome/Default/History",
            "Library/Developer/Xcode/Archives/Keep.xcarchive/data",
        ] {
            #expect(FileManager.default.fileExists(atPath: path(file)))
        }
    }

    @Test("scanning groups candidates by category and pre-selects only safe, available items")
    func scan() async {
        let session = session()

        await session.scan()

        #expect(session.phase == .ready)
        #expect(session.groups.map(\.category) == [.appCaches, .installers])
        #expect(session.selection == [path("Library/Caches/com.vendor.big"), path("Library/Caches/com.vendor.small")])
        #expect(session.selectedCount == 2)
        #expect(session.selectedBytes >= 301_000)
    }

    @Test("the session records when its last scan finished, and has none before the first scan")
    func recordsScanTime() async throws {
        let session = session()
        #expect(session.lastScanned == nil)

        let before = Date()
        await session.scan()

        let scanned = try #require(session.lastScanned)
        #expect(scanned >= before && scanned <= Date())
    }

    @Test("rules whose folders do not exist on this Mac are hidden")
    func hidesAbsentRules() async throws {
        try FileManager.default.removeItem(atPath: path("Downloads"))
        let session = session()

        await session.scan()

        #expect(session.groups.map(\.category) == [.appCaches])
    }

    @Test("selection can be toggled per item and per category; unavailable items cannot be selected")
    func selection() async {
        let session = session(running: ["com.vendor.small"])
        await session.scan()

        #expect(!session.selection.contains(path("Library/Caches/com.vendor.small")))
        session.toggle(path("Library/Caches/com.vendor.small"))
        #expect(!session.selection.contains(path("Library/Caches/com.vendor.small")))

        session.setSelected(true, category: .installers)
        #expect(session.selection.contains(path("Downloads/Installer.dmg")))
        session.toggle(path("Downloads/Installer.dmg"))
        #expect(!session.selection.contains(path("Downloads/Installer.dmg")))
    }

    @Test("an item the user deselected stays deselected after a rescan; new items get their default")
    func selectionSurvivesRescan() async throws {
        let session = session()
        await session.scan()
        session.toggle(path("Library/Caches/com.vendor.big"))
        try fixture.file("Library/Caches/com.vendor.new/blob", bytes: 10)

        await session.scan()

        #expect(!session.selection.contains(path("Library/Caches/com.vendor.big")))
        #expect(session.selection.contains(path("Library/Caches/com.vendor.new")))
    }

    @Test("a rescan retains explicit selections across rules regardless of completion order")
    func multipleSelectedGroups() async {
        let session = session()
        await session.scan()
        session.setSelected(true, category: .installers)
        let reviewed = session.selection
        #expect(reviewed.count == 3)
        await session.scan()
        #expect(session.selection == reviewed)
    }

    @Test("results appear group by group while the scan is still running")
    func progressiveResults() async {
        let session = session()
        let phaseAtFirstResults = Mutex<CleanupSession.Phase?>(nil)
        // Observation calls this synchronously, on the main actor, just before the first change to `groups`; the
        // scan is still running if fewer rules than the total have finished at that moment.
        withObservationTracking {
            _ = session.groups
        } onChange: {
            MainActor.assumeIsolated { phaseAtFirstResults.withLock { $0 = session.phase } }
        }

        await session.scan()

        let phase = phaseAtFirstResults.withLock { $0 }
        guard case .scanning(let completed, let total)? = phase else {
            Issue.record("groups changed outside a scan: \(String(describing: phase))")
            return
        }
        #expect(completed < total)
        #expect(!session.groups.isEmpty)
    }

    @Test("a dry run reports what would be removed and changes nothing")
    func preview() async throws {
        let session = session()
        await session.scan()

        let summary = await session.clean(dryRun: true)

        #expect(summary.wouldRemoveCount == 2)
        #expect(summary.movedToTrashCount == 0)
        #expect(FileManager.default.fileExists(atPath: path("Library/Caches/com.vendor.big")))
    }

    @Test("clean honors both removal modes", arguments: [false, true])
    func clean(permanent: Bool) async throws {
        let session = session()
        await session.scan()

        let summary = await session.clean(mode: permanent ? .irreversible : .moveToTrash)

        #expect((permanent ? summary.removedPermanentlyCount : summary.movedToTrashCount) == 2)
        #expect(summary.freedBytes >= 301_000)
        #expect(summary.problems.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: path("Library/Caches/com.vendor.big")))
        #expect(session.phase == .ready)
        #expect(session.groups.first { $0.category == .appCaches }?.candidates.isEmpty ?? true)
        #expect(session.selection.isEmpty)
    }

    @Test("items that changed after review are skipped and explained, the rest are cleaned")
    func partialFailure() async throws {
        let session = session()
        await session.scan()
        try FileManager.default.removeItem(atPath: path("Library/Caches/com.vendor.small"))

        let summary = await session.clean()

        #expect(summary.movedToTrashCount == 1)
        #expect(summary.problems.map(\.path) == [path("Library/Caches/com.vendor.small")])
        #expect(summary.problems.first?.reason == .skipped(.notFound))
    }

    @Test("rules can be replaced, and the next scan uses the new ones")
    func replacesRules() async throws {
        let session = session()
        await session.scan()
        #expect(session.groups.map(\.category) == [.appCaches, .installers])

        session.setRules(RuleCatalog.standard.filter { $0.id == "installers.downloads" })
        await session.scan()

        #expect(session.groups.map(\.category) == [.installers])
    }

    private func session(extraRules: @escaping @Sendable () -> [CleanupRule]) -> CleanupSession {
        let policy = ProtectionPolicy(home: home)
        let ownerState: @Sendable (String) -> OwnerState = { _ in .notRunning }
        return CleanupSession(
            rules: rules, section: .cleanup, home: home, policy: policy, ownerState: ownerState,
            deleter: DeletionExecutor(
                gate: DeletionGate(policy: policy, ownerState: ownerState),
                log: ActivityLog(directory: fixture.url("log")),
                trash: ScratchTrash(directory: path(".Trash"))),
            extraRules: extraRules)
    }

    @Test("extra rules are read at every scan: a drive's Trash is listed under Trash, and removed when it goes")
    func scanUsesExtraRules() async throws {
        try fixture.file("Drive/.Trashes/501/Old Project/file", bytes: 2_000)
        try fixture.directory("Other/.Trashes/501")
        let roots = Mutex([path("Drive")])
        let session = session(extraRules: { RuleCatalog.volumeTrash(volumeRoots: roots.withLock { $0 }, uid: 501) })

        await session.scan()

        let trash = try #require(session.groups.first { $0.category == .trash })
        #expect(trash.candidates.map(\.path) == [path("Drive/.Trashes/501/Old Project")])
        #expect(!session.selection.contains(path("Drive/.Trashes/501/Old Project")))
        session.toggle(path("Drive/.Trashes/501/Old Project"))
        #expect(session.selectionIncludesPermanentRemoval)

        roots.withLock { $0 = [path("Other")] }
        await session.scan()

        let after = session.groups.first { $0.category == .trash }
        #expect(after?.candidates.isEmpty ?? true)
        #expect(session.selection == [path("Library/Caches/com.vendor.big"), path("Library/Caches/com.vendor.small")])
    }

    @Test("Mixed cleanup preserves the Trash option for ordinary files")
    func mixedActions() async throws {
        try fixture.file("Drive/.Trashes/501/Old/file", bytes: 10)
        let drive = path("Drive")
        let session = session(extraRules: { RuleCatalog.volumeTrash(volumeRoots: [drive], uid: 501) })
        await session.scan()
        session.setSelected(true, category: .appCaches)
        session.toggle(path("Drive/.Trashes/501/Old"))
        #expect(session.selectionIncludesTrashableItems && session.selectionIncludesPermanentRemoval)
        session.setRules([])
        let summary = await session.clean()
        #expect(summary.movedToTrashCount == 2)
        #expect(summary.removedPermanentlyCount == 1)
        #expect(summary.trashedBytes >= 301_000)
        #expect(summary.permanentlyRemovedBytes > 0)
        #expect(summary.problems.isEmpty)
    }

    @Test("a drive ejected before the scan leaves no rows and no error")
    func vanishedVolumeIsHarmless() async {
        let session = session(extraRules: {
            RuleCatalog.volumeTrash(volumeRoots: ["/Volumes/Clenvra-Missing-\(UUID().uuidString)"], uid: 501)
        })

        await session.scan()

        #expect(session.phase == .ready)
        #expect(session.groups.map(\.category) == [.appCaches, .installers])
    }

    @Test("a drive ejected between scan and clean fails safely as not found")
    func ejectedBeforeCleanIsNotFound() async throws {
        try fixture.file("Drive/.Trashes/501/Old/file", bytes: 10)
        let drive = path("Drive")
        let session = session(extraRules: { RuleCatalog.volumeTrash(volumeRoots: [drive], uid: 501) })
        await session.scan()
        session.toggle(path("Drive/.Trashes/501/Old"))
        try FileManager.default.removeItem(atPath: drive)

        let summary = await session.clean()

        #expect(summary.removedPermanentlyCount == 0)
        #expect(
            summary.problems.contains { $0.path == path("Drive/.Trashes/501/Old") && $0.reason == .skipped(.notFound) })
    }
}
