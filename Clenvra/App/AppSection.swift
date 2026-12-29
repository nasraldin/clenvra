import SwiftUI

/// Destination order within each sidebar and Go menu group.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case overview
    case smartClean
    case cleanup
    case browserData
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
    case diskHealth
    case applications
    case leftovers
    case extensions
    case startup
    case processes
    case security
    case permissions
    case snapshots
    case activity

    var id: Self { self }

    /// Activity lives in the Overview toolbar.
    enum Group: String, CaseIterable {
        case summary = "overview"
        case cleanUp, files, storage, applications, system, advanced, about

        var title: LocalizedStringResource {
            switch self {
            case .summary: "Overview"
            case .files: "Files"
            case .cleanUp: "Clean Up"
            case .storage: "Storage"
            case .applications: "Applications"
            case .system: "System"
            case .advanced: "Developer Tools"
            case .about: "About"
            }
        }

        var symbol: String {
            switch self {
            case .summary: "house"
            case .cleanUp: "sparkles"
            case .files: "folder"
            case .storage: "externaldrive"
            case .applications: "square.grid.2x2"
            case .system: "gearshape.2"
            case .advanced: "hammer"
            case .about: "info.circle"
            }
        }

        var pages: [AppSection] { AppSection.allCases.filter { $0.group == self } }
    }

    var group: Group {
        switch self {
        case .overview, .activity: .summary
        case .smartClean, .cleanup, .browserData, .recentItems, .appRecentItems: .cleanUp
        case .largeFiles, .downloads, .duplicates, .similarPhotos, .otherClutter: .files
        case .storage, .disks, .diskHealth, .snapshots: .storage
        case .applications, .leftovers, .extensions, .startup: .applications
        case .processes, .security, .permissions: .system
        case .developer, .developerTools, .virtualMachines: .advanced
        }
    }

    /// Page name for tool tiles and window titles.
    var title: LocalizedStringResource {
        switch self {
        case .overview: "Overview"
        case .smartClean: "Smart Clean"
        case .cleanup: "System Junk"
        case .browserData: "Browser Cleanup"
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
        case .diskHealth: "Disk Health"
        case .applications: "Applications"
        case .leftovers: "Leftovers"
        case .extensions: "Extensions"
        case .startup: "Startup Items"
        case .processes: "Processes"
        case .security: "Security"
        case .permissions: "Permissions"
        case .snapshots: "Snapshots"
        case .activity: "Activity"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "house"
        case .smartClean: "wand.and.stars"
        case .cleanup: "sparkles"
        case .browserData: "globe"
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
        case .diskHealth: "waveform.path.ecg.rectangle"
        case .applications: "square.grid.2x2"
        case .leftovers: "tray.full"
        case .extensions: "puzzlepiece.extension"
        case .startup: "power.circle"
        case .processes: "cpu"
        case .security: "lock.shield"
        case .permissions: "hand.raised"
        case .snapshots: "clock.badge.checkmark"
        case .activity: "clock.arrow.circlepath"
        }
    }

    /// Keep related tools a single click apart inside their workspaces.
    var siblings: [AppSection] {
        switch self {
        case .developer, .developerTools: [.developer, .developerTools]
        case .largeFiles, .downloads, .duplicates, .similarPhotos, .otherClutter:
            [.largeFiles, .downloads, .duplicates, .similarPhotos, .otherClutter]
        case .recentItems, .appRecentItems: [.recentItems, .appRecentItems]
        default: [self]
        }
    }

    /// Stable identity shared by pages in one switcher.
    var switcherRoot: AppSection { siblings[0] }

    /// Short label for switchers and search.
    var shortTitle: LocalizedStringResource {
        switch self {
        case .browserData: "Browser"
        case .developer: "Developer"
        case .largeFiles: "Files"
        case .applications: "Installed"
        default: title
        }
    }

    /// The short name in the page switcher.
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

enum WorkspaceDestination: Equatable {
    case page(AppSection)
    case group(AppSection.Group)

    var section: AppSection? {
        if case .page(let page) = self { return page }
        return nil
    }

    var group: AppSection.Group {
        switch self {
        case .page(let page): page.group
        case .group(let group): group
        }
    }

    var title: LocalizedStringResource { section?.title ?? group.title }
}
