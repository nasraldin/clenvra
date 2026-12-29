import ClenvraKit
import SwiftUI

/// A page opens once per window, and keeps its workspace until Back is used.
@Observable @MainActor
final class WorkspaceNavigation {
    private var opened: Set<AppSection> = [.overview]
    private var requestedScan: AppSection?

    func isOpen(_ section: AppSection) -> Bool { opened.contains(section) }

    func enter(_ section: AppSection, scan: Bool = false) {
        switch section {
        case .smartClean, .cleanup, .browserData, .developer, .developerTools, .virtualMachines, .largeFiles,
            .downloads,
            .otherClutter, .storage, .leftovers, .extensions:
            requestedScan = scan ? section : nil
        default: requestedScan = nil
        }
        opened.insert(section)
    }

    func home(_ section: AppSection) {
        requestedScan = nil
        opened.remove(section)
    }

    func isScanRequested(_ section: AppSection) -> Bool { requestedScan == section }

    func takeScan(_ section: AppSection) -> Bool {
        guard requestedScan == section else { return false }
        requestedScan = nil
        return true
    }
}

struct WorkspaceIntroduction: View {
    let section: AppSection
    let environment: AppEnvironment
    @Environment(WorkspaceNavigation.self) private var navigation
    @State private var query = ""

    private var hasResults: Bool {
        switch section {
        case .smartClean: environment.smartCleanSession.lastScanned != nil
        case .cleanup: environment.cleanupSession.lastScanned != nil
        case .developer: environment.developerSession.lastScanned != nil
        case .virtualMachines: environment.virtualMachinesSession.phase != .idle
        case .developerTools: environment.toolSession?.phase == .ready
        case .browserData: environment.browserDataSession.phase == .ready
        case .storage, .largeFiles: environment.storageSession.snapshot != nil
        case .downloads, .otherClutter: environment.storageSession.hasLoadedClutter
        case .extensions: environment.pluginsSession.phase == .ready
        case .leftovers: environment.appsSession.hasScannedLeftovers
        case .duplicates: environment.duplicatesSession.phase == .ready
        case .similarPhotos: environment.similarPhotosSession.phase == .ready
        default: false
        }
    }

    var body: some View {
        introduction.pageSearch(
            text: $query, prompt: section == .browserData ? "Search Browsers" : "Search", section: section)
    }

    private var introduction: some View {
        let guide = section.guide
        let resume = hasResults
        let scanning =
            section == .virtualMachines
            && [.scanning, .stopping, .removing].contains(environment.virtualMachinesSession.phase)
        return GeometryReader { pane in
            let compact = pane.size.height < 500 || pane.size.width < 720
            let artSize = min(264, max(190, pane.size.width * 0.31))
            ScrollView {
                VStack(spacing: compact ? 16 : 30) {
                    VStack(spacing: 8) {
                        Text(section == .browserData ? "Browser data" : section.title)
                            .font(.system(size: 32, weight: .bold)).accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("page.introduction")
                        Text(guide.subtitle).font(.title3).foregroundStyle(.secondary)
                            .frame(minHeight: 36, alignment: .top)
                    }.multilineTextAlignment(.center)
                    HStack(spacing: 28) {
                        VStack(alignment: .leading, spacing: compact ? 16 : 24) {
                            VStack(alignment: .leading, spacing: 12) {
                                if section != .browserData || query.isEmpty {
                                    PageExplanation(section: section, query: query, introduction: true)
                                } else {
                                    let matches = environment.browserDataSession.browsers.filter {
                                        $0.displayName.localizedStandardContains(query)
                                    }
                                    if matches.isEmpty {
                                        EmptySearchPage(query: query)
                                    } else {
                                        ForEach(matches, id: \.self) { browser in
                                            Label(browser.displayName, systemImage: "globe").font(.headline)
                                        }
                                    }
                                }
                            }
                            Button {
                                navigation.enter(section, scan: !resume)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(scanning ? "View Progress" : resume ? "View Results" : guide.action).font(
                                        .headline)
                                    Spacer(minLength: 0)
                                    Image(systemName: "arrow.forward")
                                }.frame(width: 184).padding(.horizontal, 12).padding(.vertical, 4)
                            }
                            .controlSize(.large).buttonStyle(.borderedProminent)
                            .keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier(section == .browserData ? "browserData.scan" : "review.scan")
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        artwork.frame(width: artSize, height: artSize)
                    }
                }
                .frame(maxWidth: 820)
                .padding(compact ? WorkspaceLayout.inset : 32)
                .frame(maxWidth: .infinity)
            }.workspaceScrolling()
                .defaultScrollAnchor(.center, for: .alignment)
                .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var artwork: some View {
        let browser = section == .browserData
        return ZStack {
            Circle().stroke(Color.instrument.opacity(0.24))
            Circle().stroke(Color.instrument.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [2, 7])).padding(10)
            Circle().fill(
                RadialGradient(
                    colors: [.indigo, .blue, .indigo.opacity(0.85)],
                    center: .topLeading, startRadius: 0, endRadius: 240)
            ).padding(24)
            if section == .diskHealth {
                GeometryReader { proxy in
                    DiskHealthIcon(size: proxy.size.width * 0.47)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                Image(systemName: browser ? "globe.americas.fill" : section.symbol)
                    .resizable().scaledToFit().symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white.opacity(0.92)).padding(browser ? 24 : 67)
            }
        }.aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

struct PageHelp: View {
    let section: AppSection
    @State private var presented = false

    var body: some View {
        Button {
            presented.toggle()
        } label: {
            ToolbarLabel(
                title: section == .browserData ? "About Browser Cleanup" : "Help", symbol: "questionmark.circle"
            )
        }.buttonStyle(.plain).help(Text("Help")).accessibilityIdentifier("page.help")
            .workspaceSheet(isPresented: $presented) {
                AppPopover(
                    title: Text(section == .browserData ? "About Browser Cleanup" : section.title),
                    identifier: section.rawValue + ".help", subtitle: Text(section.guide.subtitle)
                ) {
                    PageExplanation(section: section).popoverGroup()
                    if section == .browserData {
                        Text("Passwords and autofill are kept. Items in the Trash can be restored from Activity.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
    }
}

private struct PageExplanation: View {
    let section: AppSection
    var query = ""
    var introduction = false
    static let iconSize: CGFloat = 40
    static let rowGap: CGFloat = 14
    var body: some View {
        let source = introduction && query.isEmpty ? section.introductionEntries : section.guide.entries
        let entries = source.filter {
            query.isEmpty || String(localized: $0.title).localizedStandardContains(query)
                || String(localized: $0.detail).localizedStandardContains(query)
        }
        if entries.isEmpty { EmptySearchPage(query: query) }
        VStack(alignment: .leading, spacing: Self.rowGap) {
            ForEach(entries.indices, id: \.self) { index in
                let entry = entries[index]
                HStack(spacing: 12) {
                    PopoverRow.icon(entry.symbol).frame(width: Self.iconSize, height: Self.iconSize)
                        .background(WorkspaceLayout.fill, in: .rect(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title).font(.headline)
                        Text(entry.detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(minHeight: introduction ? 52 : nil)
            }
        }
    }
}

private struct Guide {
    let subtitle: LocalizedStringResource
    let action: LocalizedStringResource
    let entries: [Entry]
    struct Entry {
        let symbol: String
        let title: LocalizedStringResource
        let detail: LocalizedStringResource
        init(_ symbol: String, _ title: LocalizedStringResource, _ detail: LocalizedStringResource) {
            self.symbol = symbol
            self.title = title
            self.detail = detail
        }
    }

    init(_ subtitle: LocalizedStringResource, _ action: LocalizedStringResource, _ entries: [Entry]) {
        self.subtitle = subtitle
        self.action = action
        self.entries = entries
    }
}

extension AppSection {
    /// Summarize longer guides in three rows. Help and search keep the complete list.
    fileprivate var introductionEntries: [Guide.Entry] {
        let entries = guide.entries
        switch self {
        case .browserData:
            return [
                .init(
                    "externaldrive", "Caches and history", "Clear temporary files and the list of sites you visited."),
                .init("globe", "Cookies and site data", "Clearing these can sign you out and reset site settings."),
                .init(
                    BrowserDataType.sessions.symbol, BrowserDataType.sessions.title,
                    BrowserDataType.sessions.consequence),
            ]
        case .cleanup:
            return [
                .init("shippingbox", "App caches and logs", "Review temporary files, diagnostics and crash reports.")
            ] + entries.suffix(2)
        case .applications:
            return entries.prefix(2) + [
                .init("archivebox", "Backups and removal", "Back up apps and review their files before uninstalling.")
            ]
        default:
            return entries
        }
    }

    fileprivate var guide: Guide {
        switch self {
        case .browserData:
            Guide(
                "Review browsing records and clear temporary files.", "Scan Browsers",
                BrowserDataType.allCases.map { .init($0.symbol, $0.title, $0.consequence) })
        case .overview:
            Guide(
                "Check your Mac at a glance.", "View Overview",
                [
                    .init("laptopcomputer", "Mac details", "Check hardware and macOS information."),
                    .init("waveform.path.ecg", "Live readings", "Follow CPU, GPU, memory and disk usage."),
                    .init("viewfinder", "Scan areas", "Scan without deleting anything, then review results."),
                ])
        case .smartClean:
            Guide(
                "Review recommendations, then move files to Trash or delete them permanently.", "Scan My Mac",
                [
                    .init("globe", "App and browser caches", "Keep your browsing history, cookies and passwords."),
                    .init("doc.text", "Logs and reports", "Find logs and crash reports over a week old."),
                    .init(
                        "iphone", "Device Software Updates",
                        "Downloaded iPhone and iPad updates. Device backups are kept."),
                    .init("hammer", "Developer Tools", "Review build files, editor caches and tool cleanup commands."),
                    .init("clock", "Temporary Files", "Files over three days old are optional and start unchecked."),
                    .init(
                        "trash", "Trash",
                        "Trash is selected by default. Confirming cleanup permanently deletes selected Trash items."),
                ])
        case .cleanup:
            Guide(
                "Find files your Mac and apps can recreate.", "Scan System Junk",
                [
                    .init("shippingbox", "App caches", "Check temporary files kept by your apps."),
                    .init("doc.text", "Logs and reports", "Review old diagnostics and crash reports."),
                    .init("externaldrive", "Installers and backups", "Check dates and sizes before removing copies."),
                    .init("trash", "Trash", "Items already in Trash can only be deleted permanently."),
                ])
        case .developer:
            Guide(
                "Find build files and caches across your projects.", "Scan Developer Junk",
                [
                    .init("hammer", "Build folders", "Find generated files left by project builds."),
                    .init("iphone", "Simulator caches", "Review temporary files created by Xcode simulators."),
                    .init("shippingbox", "Package caches", "Clearing these may require another download."),
                ])
        case .developerTools:
            Guide(
                "See what your development tools keep on disk.", "Check Tools",
                [
                    .init("terminal", "Installed tools", "Review simulator runtimes, Homebrew, npm and Docker."),
                    .init("internaldrive", "Disk usage", "Compare the space used by each tool."),
                    .init(
                        "chevron.left.forwardslash.chevron.right", "Cleanup commands",
                        "Review each command before it runs outside Trash."),
                ])
        case .virtualMachines:
            Guide(
                "Locate virtual machines and their disk images.", "Scan Machines",
                [
                    .init("folder", "Machine folders", "Scan common locations or add a folder."),
                    .init("power", "Running state", "Check status and shut down running Tart or Lima machines."),
                    .init(
                        "magnifyingglass", "Review machines", "Inspect disks or delete stopped Tart and Lima machines."),
                ])
        case .largeFiles:
            Guide(
                "Find large files you haven’t opened in a while.", "Scan Files",
                [
                    .init("arrow.up.arrow.down", "File size", "Start with the files that take the most space."),
                    .init("calendar", "Last opened", "Compare file ages to spot unused items."),
                    .init("folder", "File location", "Check the original folder before selecting files."),
                ])
        case .downloads:
            Guide(
                "Sort through files saved in Downloads.", "Scan Downloads",
                [
                    .init("doc", "File types", "Group documents, archives and installers."),
                    .init("calendar", "Download dates", "Find old downloads you no longer need."),
                    .init("globe", "Sources", "See where a file came from when available."),
                ])
        case .duplicates:
            Guide(
                "Compare exact copies and choose which to keep.", "Choose Folders",
                [
                    .init("folder.badge.plus", "Search folders", "Choose folders and a minimum file size."),
                    .init("doc.on.doc", "Exact matches", "Find identical files even when names differ."),
                    .init("checkmark.circle", "Keep a copy", "At least one file stays in each group."),
                ])
        case .similarPhotos:
            Guide(
                "Compare similar shots side by side.", "Choose Folders",
                [
                    .init("folder.badge.plus", "Photo folders", "Choose where to look for photos."),
                    .init("photo.on.rectangle", "Similar images", "Review groups of visually similar photos."),
                    .init("star", "Best shot", "Keep the suggested photo or pick another."),
                ])
        case .otherClutter:
            Guide(
                "Review screenshots and screen recordings.", "Scan Screenshots",
                [
                    .init("camera.viewfinder", "Screenshots", "Find captures in your screenshot folder."),
                    .init("video", "Recordings", "Check the sizes of screen recordings."),
                    .init("calendar", "Older captures", "Review dates before clearing old files."),
                ])
        case .recentItems:
            Guide(
                "Clear recent lists without deleting your files.", "View Recent Items",
                [
                    .init("apple.logo", "Apple menu", "Review recently opened apps and documents."),
                    .init("folder", "Finder folders", "Clearing recent folders restarts Finder."),
                    .init("checklist", "Choose lists", "Only the lists you select are cleared."),
                ])
        case .appRecentItems:
            Guide(
                "Review the Open Recent menus in your apps.", "View App Lists",
                [
                    .init("square.grid.2x2", "App lists", "See recent documents grouped by app."),
                    .init("power", "Open apps", "Quit an app before clearing its list."),
                    .init("doc", "Original files", "Your documents stay in their folders."),
                ])
        case .storage:
            Guide(
                "Explore your disk from the largest folders down.", "Scan Disk",
                [
                    .init("chart.pie", "Space map", "Compare folder sizes on an interactive chart."),
                    .init("folder", "Browse folders", "Open a folder to see what’s inside."),
                    .init("info.circle", "System Data", "See which categories contribute to this total."),
                ])
        case .diskHealth:
            Guide(
                "Check the condition of your internal and external drives.", "Check Drives",
                [
                    .init(
                        "internaldrive", "Physical drives",
                        "See each drive once, including drives with multiple volumes."),
                    .init("waveform.path.ecg", "SMART readings", "Review temperature, wear and errors when supported."),
                    .init("doc.text", "Drive report", "Open a drive to inspect its details or save a report."),
                ])
        case .disks:
            Guide(
                "Check connected drives and available space.", "View Disks",
                [
                    .init("externaldrive", "Connected volumes", "See internal, external and network drives."),
                    .init("internaldrive", "Capacity", "Compare used and available space."),
                    .init("eject", "Disk actions", "Open a disk in Finder or eject it when finished."),
                ])
        case .applications:
            Guide(
                "Manage installed apps and the files they own.", "View Applications",
                [
                    .init("square.grid.2x2", "Installed apps", "Compare app sizes, versions and last use."),
                    .init("arrow.triangle.2.circlepath", "Updates", "Check available versions for supported apps."),
                    .init("archivebox", "Backups", "Save an app or its settings before removal."),
                    .init("trash", "Uninstall", "Review associated files before removing an app."),
                ])
        case .leftovers:
            Guide(
                "Find files left by apps you’ve removed.", "Scan Leftovers",
                [
                    .init("gearshape", "Preferences", "Find saved settings for removed apps."),
                    .init("folder", "Support files", "Inspect caches, containers and support folders."),
                    .init("magnifyingglass", "Ownership", "Check why each file was linked to an app."),
                ])
        case .extensions:
            Guide(
                "See the add-ons installed across your Mac.", "Scan Extensions",
                [
                    .init("puzzlepiece.extension", "Extensions", "Review browser and system extensions."),
                    .init("waveform", "Plug-ins", "Find audio, Spotlight and Quick Look plug-ins."),
                    .init("lock", "Managed items", "Identify add-ons that require their own uninstaller."),
                ])
        case .startup:
            Guide(
                "See what starts automatically on your Mac.", "View Startup Items",
                [
                    .init("power", "Login items", "Review apps and agents that start at login."),
                    .init("gearshape", "Background services", "Check what each service runs and who owns it."),
                    .init("pause.circle", "Startup controls", "Disable eligible items or review their removal."),
                ])
        case .processes:
            Guide(
                "See which processes are using your Mac’s resources.", "View Processes",
                [
                    .init("cpu", "CPU load", "Find processes keeping the processor busy."),
                    .init("memorychip", "Memory use", "Compare how much memory each process uses."),
                    .init("stop.circle", "Quit a process", "Save your work before quitting an app."),
                ])
        case .security:
            Guide(
                "Check the protections enabled on your Mac.", "View Protections",
                [
                    .init("lock.shield", "System protections", "Review the status of macOS safeguards."),
                    .init("checkmark.circle", "Check results", "See which protections are active or unavailable."),
                    .init("gearshape", "System Settings", "Open the relevant settings to make changes."),
                ])
        case .permissions:
            Guide(
                "Review which apps can access your data and devices.", "View Permissions",
                [
                    .init("hand.raised", "Access grants", "See the permissions macOS makes available."),
                    .init("square.grid.2x2", "Apps", "Check the permissions granted to each app."),
                    .init("lock", "Revoke access", "Review supported permissions before revoking them."),
                ])
        case .snapshots:
            Guide(
                "Review local restore points on this Mac.", "View Snapshots",
                [
                    .init("clock.arrow.circlepath", "Restore points", "See when each local snapshot was created."),
                    .init("magnifyingglass", "Find a snapshot", "Search the list for a specific restore point."),
                    .init(
                        "exclamationmark.triangle", "Permanent removal",
                        "Deleting a snapshot removes that restore point."),
                ])
        case .activity:
            Guide(
                "Review past actions and restore eligible items.", "View Activity",
                [
                    .init("clock", "History", "Check when an operation ran and what changed."),
                    .init("arrow.uturn.backward", "Restore", "Put eligible items back from Trash."),
                    .init("square.and.arrow.up", "Export", "Save a report of your activity."),
                ])
        }
    }
}
