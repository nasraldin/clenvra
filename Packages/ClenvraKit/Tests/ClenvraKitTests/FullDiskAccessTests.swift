import Darwin
import Foundation
import Testing

@testable import ClenvraKit

@Suite("FullDiskAccess")
struct FullDiskAccessTests {
    private let scratch: TemporaryDirectory
    private let fixture: FixtureBuilder

    init() throws {
        scratch = try TemporaryDirectory()
        fixture = FixtureBuilder(root: scratch.url)
    }

    private func path(_ relative: String) -> String {
        scratch.url.appending(path: relative).path(percentEncoded: false)
    }

    @Test("A blocked privacy database cannot establish that the Settings switch is off")
    func blockedGrantDatabase() throws {
        try fixture.file("system.db", bytes: 10)
        let db = path("system.db")
        try #require(chmod(db, 0) == 0)
        defer { chmod(db, 0o600) }
        #expect(FullDiskAccess.status(home: path("absent"), bundleID: "app", database: db) == .unknown)
    }

    @Test("A missing per-user probe still allows checking the app's system grant")
    func systemGrantWithoutUserDatabase() throws {
        let db = path("system.db")
        try TCCFixture.write(
            [.init(service: "kTCCServiceSystemPolicyAllFiles", client: "granted", clientType: 0, authValue: 2)],
            to: db)
        #expect(FullDiskAccess.status(home: path("absent"), bundleID: "granted", database: db) == .granted)
    }

    @Test("a readable protected file means access is granted")
    func readableFile() throws {
        try fixture.file("Safari/Bookmarks.plist", bytes: 10)
        #expect(FullDiskAccess.probe(paths: [path("Safari/Bookmarks.plist")]) == .granted)
    }

    @Test("a listable protected folder means access is granted")
    func listableFolder() throws {
        try fixture.directory("Containers/com.apple.stocks")
        #expect(FullDiskAccess.probe(paths: [path("Containers/com.apple.stocks")]) == .granted)
    }

    @Test("a permission failure means access is not granted")
    func permissionDenied() throws {
        try fixture.file("Safari/Bookmarks.plist", bytes: 10)
        try fixture.directory("Containers/com.apple.stocks")
        chmod(path("Safari/Bookmarks.plist"), 0)
        chmod(path("Containers/com.apple.stocks"), 0)

        let status = FullDiskAccess.probe(paths: [path("Safari/Bookmarks.plist"), path("Containers/com.apple.stocks")])

        #expect(status == .notGranted)
    }

    @Test("a new probe detects access granted after a denial")
    func accessChanges() throws {
        try fixture.file("Safari/Bookmarks.plist", bytes: 10)
        let file = path("Safari/Bookmarks.plist")
        try #require(chmod(file, 0) == 0)
        #expect(FullDiskAccess.probe(paths: [file]) == .notGranted)
        try #require(chmod(file, 0o600) == 0)
        #expect(FullDiskAccess.probe(paths: [file]) == .granted)
    }

    @Test("missing probe paths leave the answer unknown")
    func missing() {
        #expect(FullDiskAccess.probe(paths: [path("nope.plist"), path("nope-dir")]) == .unknown)
        #expect(FullDiskAccess.probe(paths: []) == .unknown)
    }

    @Test("one readable path wins over a missing one")
    func firstReadableWins() throws {
        try fixture.directory("Containers/com.apple.stocks")
        #expect(
            FullDiskAccess.probe(paths: [path("missing.plist"), path("Containers/com.apple.stocks")]) == .granted)
    }

    @Test("a readable database is not itself a Full Disk Access grant")
    func explicitGrant() throws {
        let home = scratch.url.path(percentEncoded: false)
        try fixture.directory("Library/Application Support/com.apple.TCC")
        let db = path("Library/Application Support/com.apple.TCC/TCC.db")
        let service = "kTCCServiceSystemPolicyAllFiles"
        try TCCFixture.write(
            [
                .init(service: service, client: "granted", clientType: 0, authValue: 2),
                .init(service: service, client: "off", clientType: 0, authValue: 0),
                .init(service: service, client: "byPath", clientType: 1, authValue: 2),
            ], to: db)
        #expect(FullDiskAccess.status(home: home, bundleID: "granted", database: db) == .granted)
        for client in ["missing", "off", "byPath"] {
            #expect(FullDiskAccess.status(home: home, bundleID: client, database: db) == .notGranted)
        }
    }

    @Test("the default probe paths live in the user's Library")
    func defaultPaths() {
        let paths = FullDiskAccess.probePaths(home: "/Users/someone")
        #expect(
            paths == [
                "/Users/someone/Library/Application Support/com.apple.TCC/TCC.db"
            ])
    }
}
