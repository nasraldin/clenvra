import ClenvraKit
import SwiftUI

extension BrowserDataType {
    var title: LocalizedStringResource {
        switch self {
        case .caches: "Caches"
        case .history: "History"
        case .cookies: "Cookies"
        case .sessions: "Open Tabs & Sessions"
        case .siteData: "Site Data"
        }
    }

    /// What the user loses, written in the app (not the engine's English text) so it can be translated.
    var consequence: LocalizedStringResource {
        switch self {
        case .caches: "Sites may load more slowly on your next visit."
        case .history: "Removes the list of pages you visited."
        case .cookies: "Signs you out of websites."
        case .sessions: "Closes the tabs you had open and loses the restore list."
        case .siteData: "Websites forget your settings and offline data."
        }
    }

    var symbol: String {
        switch self {
        case .caches: "externaldrive"
        case .history: "clock"
        case .cookies: "person.crop.circle.badge.xmark"
        case .sessions: "rectangle.on.rectangle"
        case .siteData: "tray.full"
        }
    }

    /// Display order: the least disruptive first.
    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

extension BrowserDataGroup {
    var size: Int64 { items.reduce(0) { $0 + $1.candidate.reclaimableSize } }

    /// Firefox and Zen keep bookmarks in the same file as history.
    static let bookmarksWarning: LocalizedStringResource =
        "Clearing history also removes bookmarks stored in the same database."
}

extension Browser {
    /// Folder names that identify this browser's data in a skipped path, matched as whole path components.
    private var pathMarkers: [String] {
        switch self {
        case .safari: ["/Library/Safari/", "/Containers/com.apple.Safari/", "/Library/Cookies/"]
        case .chrome: ["/Application Support/Google/Chrome/"]
        case .edge: ["/Application Support/Microsoft Edge/"]
        case .brave: ["/Application Support/BraveSoftware/Brave-Browser/"]
        case .arc: ["/Application Support/Arc/"]
        case .vivaldi: ["/Application Support/Vivaldi/"]
        case .opera: ["/Application Support/com.operasoftware.Opera/"]
        case .firefox: ["/Application Support/Firefox/"]
        case .zen: ["/Application Support/zen/"]
        }
    }

    /// The browser whose data folder contains a path the scan could not read.
    init?(skippedPath path: String) {
        let path = path + "/"
        if let browser = Self.allCases.first(where: { browser in
            guard let folder = browser.cacheFolder else { return false }
            return path.contains("/" + folder + "/")
        }) {
            self = browser
            return
        }
        guard let browser = Self.allCases.first(where: { $0.pathMarkers.contains { path.contains($0) } }) else {
            return nil
        }
        self = browser
    }
}

struct BrowserIcon: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "globe").font(.system(size: size * 0.7)).foregroundStyle(Color.instrument)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Both actions operate on the exact files shown, including partially selected groups.
struct ConfirmBrowserDataSheet: View {
    let items: [BrowserDataItem]
    let icons: [Browser: NSImage]
    let confirm: (DeletionMode) -> Void

    var body: some View {
        let byBrowser = Dictionary(grouping: items, by: \.browser)
        let browsers = Browser.allCases.filter { byBrowser[$0] != nil }
        DeleteReviewSheet(
            title: Text("Delete browser data?"), count: items.count,
            bytes: items.reduce(0) { $0 + $1.candidate.reclaimableSize }, identifier: "browserData",
            ownerIDs: Set(browsers.map(\.bundleIdentifier))
        ) {
            ForEach(browsers, id: \.self) { browser in
                if let selected = byBrowser[browser] {
                    if browser != browsers.first { Divider() }
                    DeleteReviewRow(
                        title: Text(verbatim: browser.displayName),
                        count: browsers.count > 1 ? selected.count : nil,
                        bytes: browsers.count > 1 ? selected.reduce(0) { $0 + $1.candidate.reclaimableSize } : nil,
                        identifier: "browserData.review." + browser.rawValue
                    ) {
                        BrowserIcon(image: icons[browser], size: 28)
                    } details: {
                        details(for: selected, browser: browser)
                    }
                }
            }
        } options: {
            if items.contains(where: { $0.removesBookmarks }) {
                Label {
                    Text(BrowserDataGroup.bookmarksWarning)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }.font(.callout.weight(.medium))
            }
        } confirm: {
            confirm($0)
        }
    }

    private func details(for selected: [BrowserDataItem], browser: Browser) -> some View {
        let profiles = Dictionary(grouping: selected, by: \.profile)
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(profiles.keys.sorted { $0.path < $1.path }) { profile in
                if profile != profiles.keys.min(by: { $0.path < $1.path }) { Divider() }
                if profiles.count > 1 || profile.name != browser.displayName {
                    Text(verbatim: profile.name).font(.headline).lineLimit(2)
                }
                let types = Dictionary(grouping: profiles[profile] ?? [], by: \.dataType)
                ForEach(BrowserDataType.allCases, id: \.self) { type in
                    if let files = types[type] {
                        HStack(spacing: 10) {
                            PopoverRow.icon(type.symbol).frame(width: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(type.title).font(.headline)
                                Text(type.consequence).font(.callout).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            SizeText(bytes: files.reduce(0) { $0 + $1.candidate.reclaimableSize })
                                .fixedSize()
                        }.accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}
