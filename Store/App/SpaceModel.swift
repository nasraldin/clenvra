import AppKit
import Observation

struct FolderRow: Identifiable {
    let id: String
    let name: String
    let bytes: Int64
    let files: Int
}

@MainActor @Observable
final class SpaceModel {
    enum Page: String, CaseIterable { case map, largest, duplicates }
    var page = Page.map
    var folder: URL?
    var path = ""
    var snapshot: StorageSnapshot?
    var comparison: DuplicateScanResult?
    var problem: String?
    var work: Task<Void, Never>?
    var busy: Bool { work != nil }
    var progress = 0
    var query = ""
    var rows: [FolderRow] = []
    var saved = UserDefaults.standard.data(forKey: "folderBookmark") {
        didSet { UserDefaults.standard.set(saved, forKey: "folderBookmark") }
    }

    nonisolated static let options = ScanOptions(largeFileThreshold: 1, maxLargeFiles: 1000)

    nonisolated static func children(in snapshot: StorageSnapshot, path: String) -> [FolderRow] {
        guard let parent = snapshot.aggregate(at: path) else { return [] }
        return parent.childDirectoryNames.compactMap { name -> FolderRow? in
            let child = (path == "/" ? "" : path) + "/" + name
            guard let values = snapshot.aggregate(at: child) else { return nil }
            return FolderRow(id: child, name: name, bytes: values.allocated, files: values.fileCount)
        }.sorted { $0.bytes == $1.bytes ? $0.name < $1.name : $0.bytes > $1.bytes }
    }

    nonisolated static func compare(root: String) async -> DuplicateScanResult {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let user = home.components(separatedBy: "/Library/Containers/").first ?? home
        return await DuplicateFinder.scan(roots: [root], policy: ProtectionPolicy(home: user))
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func remember(_ url: URL) {
        do {
            saved = try url.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch { problem = "saveError" }
    }

    func reopen() {
        guard let saved else { return }
        do {
            var stale = false
            let url = try URL(
                resolvingBookmarkData: saved, options: [.withSecurityScope, .withoutUI],
                relativeTo: nil, bookmarkDataIsStale: &stale)
            guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
            defer { url.stopAccessingSecurityScopedResource() }
            open(url)
            if stale { remember(url) }
        } catch { problem = "openError" }
    }

    func stop() {
        work?.cancel()
        work = nil
        progress = 0
    }

    func close() {
        stop()
        folder = nil
        snapshot = nil
        comparison = nil
        rows = []
        page = .map
        path = ""
        query = ""
        problem = nil
    }

    func navigate(_ destination: String) {
        guard let snapshot, snapshot.directories[destination] != nil else { return }
        path = destination
        query = ""
        rows = Self.children(in: snapshot, path: destination)
    }

    func open(_ url: URL) {
        close()
        folder = url
        work = Task {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let stream = AsyncStream.makeStream(of: Int.self, bufferingPolicy: .bufferingNewest(1))
                let updates = Task {
                    for await count in stream.stream {
                        guard !Task.isCancelled else { break }
                        progress = count
                    }
                }
                defer {
                    stream.continuation.finish()
                    updates.cancel()
                }
                let result = try await StorageScanner.scan(root: url.path(percentEncoded: false), options: Self.options)
                {
                    stream.continuation.yield($0.filesScanned)
                }
                guard !Task.isCancelled else { return }
                snapshot = result
                navigate(result.root)
            } catch {
                guard !Task.isCancelled else { return }
                problem = "openError"
            }
            work = nil
        }
    }

    func findDuplicates() {
        guard let folder, !busy else { return }
        comparison = nil
        work = Task {
            let access = folder.startAccessingSecurityScopedResource()
            defer { if access { folder.stopAccessingSecurityScopedResource() } }
            let result = await Self.compare(root: folder.path(percentEncoded: false))
            guard !Task.isCancelled else { return }
            comparison = result
            work = nil
        }
    }
}
