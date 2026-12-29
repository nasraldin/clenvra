import AppKit
import Foundation

/// Launch Services covers applications outside /Applications as well, including per-user installations.
/// A URL handler alone isn't a browser (terminals and media players also register web schemes).
public enum BrowserInventory {
    public static func installed() -> [Browser] {
        let workspace = NSWorkspace.shared
        let urls = ["https", "http"].compactMap { URL(string: $0 + "://example.invalid/") }
        var candidates = Set(urls.flatMap { workspace.urlsForApplications(toOpen: $0) })
        for folder in FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask]) {
            let apps = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            candidates.formUnion((apps ?? []).filter { $0.pathExtension == "app" })
        }
        var seen = Set<String>()
        var result: [Browser] = []
        for url in candidates.sorted(by: { $0.path < $1.path }) {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                let info = bundle.infoDictionary,
                let browser = identify(id: id, name: url.deletingPathExtension().lastPathComponent, info: info),
                seen.insert(id.lowercased()).inserted
            else { continue }
            result.append(browser)
        }
        return result
    }

    static func identify(id: String, name: String, info: [String: Any]) -> Browser? {
        guard HelperService.isValidBundleID(id), id.contains("."), !name.isEmpty else { return nil }
        if let known = Browser.allCases.first(where: { $0.bundleIdentifier.caseInsensitiveCompare(id) == .orderedSame })
        {
            return known
        }
        let handlers = info["CFBundleURLTypes"] as? [[String: Any]] ?? []
        let schemes = handlers.filter { ($0["LSHandlerRank"] as? String) != "Alternate" }.flatMap {
            $0["CFBundleURLSchemes"] as? [String] ?? []
        }.map { $0.lowercased() }
        let documents = info["CFBundleDocumentTypes"] as? [[String: Any]] ?? []
        guard schemes.contains("https"), schemes.contains("http"),
            documents.contains(where: {
                let types = $0["LSItemContentTypes"] as? [String] ?? []
                let extensions = $0["CFBundleTypeExtensions"] as? [String] ?? []
                return types.contains("public.html") || extensions.contains("html") || extensions.contains("htm")
            })
        else { return nil }
        return Browser(rawValue: id, displayName: name, bundleIdentifier: id)
    }
}
