import Darwin
import Foundation

extension RuleScanner {
    /// Shared temp space contains unrelated projects. Only measure owned, recognizable DerivedData caches.
    @concurrent static func temporaryCaches(root: String, cutoff: Date, executor: FSExecutor) async throws -> FoundItems
    {
        let matches = try await executor.run {
            let directory = try OpenDirectory(path: root)
            var matches = FoundItems()
            var budget = 5000
            locate(in: directory, path: root, depth: 0, budget: &budget, matches: &matches)
            return matches.items
        }
        var result = FoundItems()
        for item in matches where item.entry.modificationDate < cutoff {
            if Task.isCancelled { break }
            guard let snapshot = try? await StorageScanner.scan(root: item.path, executor: executor),
                snapshot.skipped.isEmpty, let size = snapshot.aggregate(at: item.path),
                (size.latestModification ?? .distantPast) < cutoff, size.allocated > 0
            else { continue }
            result.items.append(
                FoundItem(
                    path: item.path, name: item.name, entry: item.entry,
                    logical: size.logical, allocated: size.allocated, reclaimable: size.reclaimable))
        }
        return result
    }

    private static func locate(
        in directory: borrowing OpenDirectory, path: String, depth: Int,
        budget: inout Int, matches: inout FoundItems
    ) {
        guard budget > 0, !Task.isCancelled, let entries = try? directory.entries() else { return }
        budget -= 1
        let folders = entries.filter { $0.kind == .directory && !$0.isMountPoint && !$0.name.hasPrefix(".") }
        let names = Set(folders.map(\.name))
        let derived =
            depth > 0 && names.isSuperset(of: ["Build", "CompilationCache.noindex"])
            && entries.contains { $0.name == "info.plist" && $0.kind == .file }
        let allowed = ["CompilationCache.noindex", "ModuleCache.noindex", "Index.noindex", "SDKStatCaches.noindex"]
        for entry in folders {
            guard budget > 0, let child = try? directory.openChild(named: entry.name),
                (try? child.ownerID()) == geteuid()
            else { continue }
            let next = path + "/" + entry.name
            if derived {
                if allowed.contains(entry.name) {
                    matches.items.append(
                        FoundItem(
                            path: next, name: entry.name, entry: entry,
                            logical: 0, allocated: 0, reclaimable: 0))
                } else if entry.name == "Build",
                    let output = try? child.entries().first(where: {
                        $0.name == "Intermediates.noindex" && $0.kind == .directory && !$0.isMountPoint
                    }), let folder = try? child.openChild(named: output.name), (try? folder.ownerID()) == geteuid()
                {
                    matches.items.append(
                        FoundItem(
                            path: next + "/" + output.name, name: output.name,
                            entry: output, logical: 0, allocated: 0, reclaimable: 0))
                }
            } else if depth < 3 && !["node_modules", "SourcePackages", "Products"].contains(entry.name) {
                locate(in: child, path: next, depth: depth + 1, budget: &budget, matches: &matches)
            }
        }
    }
}
