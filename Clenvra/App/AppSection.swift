import SwiftUI

/// Destination order within each sidebar and Go menu group.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case overview
    case cleanup
    case developer
    case developerTools
    case virtualMachines
    case largeFiles
    case downloads
    case duplicates
    case similarPhotos
    case otherClutter
    case recentItems
    case appRecentItems
    case storage
    case disks
    case applications
    case leftovers
    case extensions
    case startup
    case system
    case processes
    case security
    case permissions
    case snapshots
    case activity

    var id: Self { self }

    /// Overview and its activity history stay above the task groups.
    enum Group: CaseIterable {
        case summary, cleanUp, storage, applications, system, advanced

        var title: LocalizedStringResource? {
            switch self {
            case .summary: nil
            case .cleanUp: "Clean Up"
            case .storage: "Storage"
            case .applications: "Applications"
            case .system: "System"
            case .advanced: "Developer Tools"
            }
        }
    }

    var group: Group {
        switch self {
        case .overview, .activity: .summary
        case .cleanup, .largeFiles, .downloads, .duplicates,
            .similarPhotos,
            .otherClutter, .recentItems, .appRecentItems:
            .cleanUp
        case .storage, .disks, .snapshots: .storage
        case .applications, .leftovers, .extensions, .startup: .applications
        case .system, .processes, .security, .permissions: .system
        case .developer, .developerTools, .virtualMachines: .advanced
        }
    }

    /// The page name: shown in the sidebar and as the window title.
    var title: LocalizedStringResource {
        switch self {
        case .overview: "Overview"
        case .cleanup: "System Junk"
        case .developer: "Developer Junk"
        case .developerTools: "Developer Tools"
        case .virtualMachines: "Virtual Machines"
        case .largeFiles: "Large & Old Files"
        case .downloads: "Downloads"
        case .duplicates: "Duplicates"
        case .similarPhotos: "Similar Photos"
        case .otherClutter: "Screenshots"
        case .recentItems: "Recent Items"
        case .appRecentItems: "Recent Documents in Apps"
        case .storage: "Space Map"
        case .disks: "Mounted Disks"
        case .applications: "Applications"
        case .leftovers: "Leftovers"
        case .extensions: "Extensions"
        case .startup: "Startup Items"
        case .system: "Health"
        case .processes: "Processes"
        case .security: "Security"
        case .permissions: "Permissions"
        case .snapshots: "Snapshots"
        case .activity: "Activity"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "rectangle.3.group"
        case .cleanup: "sparkles"
        case .developer: "hammer"
        case .developerTools: "terminal"
        case .virtualMachines: "desktopcomputer"
        case .largeFiles: "doc.badge.clock"
        case .downloads: "arrow.down.circle"
        case .duplicates: "square.on.square"
        case .similarPhotos: "photo.on.rectangle.angled"
        case .otherClutter: "camera.viewfinder"
        case .recentItems: "clock"
        case .appRecentItems: "doc.text.magnifyingglass"
        case .storage: "chart.pie"
        case .disks: "externaldrive"
        case .applications: "square.grid.2x2"
        case .leftovers: "tray.full"
        case .extensions: "puzzlepiece.extension"
        case .startup: "power.circle"
        case .system: "waveform.path.ecg"
        case .processes: "cpu"
        case .security: "lock.shield"
        case .permissions: "hand.raised"
        case .snapshots: "clock.badge.checkmark"
        case .activity: "clock.arrow.circlepath"
        }
    }

    /// Related pages use a single sidebar row and a labeled switcher.
    var siblings: [AppSection] {
        switch self {
        case .developer, .developerTools: [.developer, .developerTools]
        case .largeFiles, .downloads, .duplicates, .similarPhotos, .otherClutter:
            [.largeFiles, .downloads, .duplicates, .similarPhotos, .otherClutter]
        case .recentItems, .appRecentItems: [.recentItems, .appRecentItems]
        default: [self]
        }
    }

    /// The page whose row stands for this page in the sidebar.
    var sidebarEntry: AppSection { siblings[0] }

    /// The sidebar row's name: the shared name for pages with siblings, otherwise the page name.
    var sidebarTitle: LocalizedStringResource {
        switch self {
        case .developer: "Developer"
        case .largeFiles: "Files"
        case .applications: "Installed"
        default: title
        }
    }

    var sidebarSymbol: String {
        switch self {
        case .largeFiles: "folder"
        default: symbol
        }
    }

    /// The short name in the page switcher (the sidebar row already names the group).
    var switcherTitle: LocalizedStringResource {
        switch self {
        case .developer: "Junk"
        case .developerTools: "Tools"
        case .largeFiles: "Large & Old"
        case .recentItems: "Mac"
        case .appRecentItems: "Apps"
        default: title
        }
    }

    /// ⌘1…⌘9 for the most used pages; the others are in the Go menu without a number.
    var shortcut: KeyEquivalent? {
        switch self {
        case .overview: "1"
        case .cleanup: "2"
        case .developer: "3"
        case .largeFiles: "4"
        case .duplicates: "5"
        case .storage: "6"
        case .applications: "7"
        case .startup: "8"
        case .activity: "9"
        default: nil
        }
    }
}
