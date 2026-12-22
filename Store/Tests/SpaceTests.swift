import Foundation
import Testing

@testable import ClenvraSpace

@Suite("Clenvra Space")
struct SpaceTests {
    @Test func folderBreakdownAndDuplicates() async throws {
        let root = FileManager.default.homeDirectoryForCurrentUser.appending(path: UUID().uuidString)
        let child = root.appending(path: "Photos")
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let data = Data(repeating: 73, count: 1_200_000)
        try data.write(to: child.appending(path: "one.jpg"))
        try data.write(to: root.appending(path: "two.jpg"))
        try FileManager.default.createSymbolicLink(at: child.appending(path: "loop"), withDestinationURL: root)
        let snapshot = try await StorageScanner.scan(root: root.path, options: SpaceModel.options)
        let rows = SpaceModel.children(in: snapshot, path: snapshot.root)
        #expect(rows.count == 1)
        #expect(rows.first?.name == "Photos")
        #expect(snapshot.largeFiles.count == 2)
        let duplicates = await SpaceModel.compare(root: root.path)
        #expect(duplicates.isComplete)
        #expect(duplicates.groups.count == 1)
        #expect(duplicates.groups.first?.files.count == 2)
        #expect(try Data(contentsOf: root.appending(path: "two.jpg")) == data)
    }

    @MainActor @Test func cancellationClearsPendingResults() async throws {
        let model = SpaceModel()
        model.open(FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        model.close()
        await Task.yield()
        #expect(model.folder == nil)
        #expect(model.snapshot == nil)
        #expect(!model.busy)
        #expect(model.problem == nil)
    }

    @MainActor @Test func inaccessibleFolder() async throws {
        let model = SpaceModel()
        model.open(FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        await model.work?.value
        #expect(model.problem != nil)
        #expect(model.snapshot == nil)
        #expect(!model.busy)
    }

    @MainActor @Test func deniedRescanClearsPreviouslyVisibleFiles() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appending(path: UUID().uuidString)
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        defer {
            try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? manager.removeItem(at: root)
        }
        let file = root.appending(path: "test.bin")
        let data = Data(repeating: 19, count: 1024)
        try data.write(to: file)
        let model = SpaceModel()
        model.open(root)
        await model.work?.value
        try #require(model.snapshot?.largeFiles.count == 1)
        try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: root.path)
        model.open(root)
        await model.work?.value
        #expect(model.problem == "openError")
        #expect(model.snapshot == nil)
        #expect(model.rows.isEmpty)
        #expect(model.comparison == nil)
        #expect(!model.busy)
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        #expect(try Data(contentsOf: file) == data)
    }

    @Test func translationsMatch() throws {
        let bundle = Bundle.main
        func strings(_ locale: String) throws -> [String: String] {
            let url = try #require(
                bundle.url(
                    forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: locale))
            return try PropertyListDecoder().decode([String: String].self, from: Data(contentsOf: url))
        }
        let en = try strings("en")
        let ar = try strings("ar")
        #expect(en.count > 20)
        #expect(Set(en.keys) == Set(ar.keys))
        #expect(ar.values.allSatisfy { !$0.isEmpty })
    }
}
