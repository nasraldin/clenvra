import ClenvraKit
import SwiftUI

/// Bytes formatted like Finder (decimal units), in the user's locale.
struct SizeText: View {
    let bytes: Int64

    var body: some View {
        Text(bytes, format: .byteCount(style: .file))
            .monospacedDigit()
    }
}

/// A filesystem path: always left-to-right (also inside Arabic UI), truncated in the middle, selectable.
struct PathText: View {
    let path: String

    var body: some View {
        Text(verbatim: path)
            .font(.callout)
            .foregroundStyle(Color.supportingText)
            .lineLimit(1)
            .truncationMode(.middle)
            .environment(\.layoutDirection, .leftToRight)
            .help(Text(verbatim: path))
    }
}

/// Risk or status, always as icon + text + colour (never colour alone).
struct StatusBadge: View {
    let candidate: CleanupCandidate
    /// A system item that only the System Helper can remove, and the helper is not installed.
    var needsHelper = false

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(tint)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
    }

    private var title: LocalizedStringResource {
        if needsHelper { return "Needs System Helper" }
        return switch candidate.status {
        case .available: candidate.risk == .safe ? "Safe" : "Review"
        case .ownerUnknown: "App status unknown"
        case .inUse: "In use"
        case .systemManaged: "Managed by macOS"
        case .protected: "Protected"
        }
    }

    private var symbol: String {
        if needsHelper { return "lock.shield" }
        return switch candidate.status {
        case .available: candidate.risk == .safe ? "checkmark.shield" : "exclamationmark.triangle"
        case .ownerUnknown: "questionmark.circle"
        case .inUse: "app.badge.clock"
        case .systemManaged, .protected: "lock"
        }
    }

    private var tint: Color {
        if needsHelper { return .secondary }
        return switch candidate.status {
        case .available: candidate.risk == .safe ? .green : .orange
        case .inUse, .ownerUnknown, .systemManaged, .protected: .secondary
        }
    }
}

extension CleanupCategory {
    var title: LocalizedStringResource {
        switch self {
        case .appCaches: "App Caches"
        case .logs: "Logs"
        case .crashReports: "Crash Reports"
        case .installers: "Installers & Disk Images"
        case .deviceUpdates: "Device Software Updates"
        case .deviceBackups: "iPhone & iPad Backups"
        case .trash: "Trash"
        case .browserCaches: "Browser Caches"
        case .systemCaches: "System Caches"
        case .systemLogs: "System Logs"
        case .mailAttachments: "Mail Attachments"
        case .temporaryFiles: "Temporary Files"
        case .emptyFolders: "Empty Folders"
        case .custom: "Your Rules"
        case .aiModels: "AI Models"
        case .xcode: "Xcode"
        case .simulators: "Simulator caches"
        case .packageCaches: "Package Caches"
        case .projectArtifacts: "Project Build Folders"
        case .ideCaches: "Editor Caches"
        case .containers: "Containers & Virtual Machines"
        }
    }

    /// What regenerates and what the user loses.
    var explanation: LocalizedStringResource {
        switch self {
        case .appCaches: "Temporary files apps create to load faster. Apps rebuild them when needed."
        case .logs: "Diagnostic logs older than a week. Apps keep writing new ones."
        case .crashReports: "Reports from past app crashes, older than a week."
        case .installers: "Disk images and installer packages in Downloads. Check you no longer need them."
        case .deviceUpdates: "Downloaded iPhone and iPad updates. Device backups are kept."
        case .deviceBackups: "Local backups of iPhone and iPad. Removing one deletes that backup."
        case .trash: "Items already in the Trash. Emptying it cannot be undone."
        case .browserCaches: "Cached web content. History, passwords and sign-ins are kept."
        case .systemCaches:
            "Caches shared by all users, outside your home folder. Removed through the System Helper, into your Trash."
        case .systemLogs:
            "System-wide logs older than a week. Removed through the System Helper; old compressed logs are deleted for good."
        case .mailAttachments:
            "Copies of attachments Mail downloaded when you opened them. Your mail and the attachments in it are kept."
        case .temporaryFiles: "Your temporary files older than three days. Apps that are open keep theirs."
        case .emptyFolders: "Folders in Downloads, Desktop and Documents with nothing inside."
        case .custom: "Folders you added in Settings. Always check them before removing."
        case .aiModels: "Downloaded AI models. You can download them again, but they are large."
        case .xcode: "Xcode can rebuild generated files. Package checkouts are kept. The next build may take longer."
        case .simulators: "Temporary CoreSimulator files. Review installed platforms separately in Developer Tools."
        case .packageCaches: "Downloaded packages kept by package managers. They are downloaded again when needed."
        case .projectArtifacts:
            "Dependencies and build output inside your projects. Reinstall or rebuild to get them back."
        case .ideCaches: "Editor caches. Settings, extensions and workspaces are kept."
        case .containers: "Space used by container tools and virtual machines."
        }
    }

    var symbol: String {
        switch self {
        case .appCaches: "square.stack.3d.up"
        case .logs: "doc.text"
        case .crashReports: "exclamationmark.bubble"
        case .installers: "shippingbox"
        case .deviceUpdates: "arrow.down.circle"
        case .deviceBackups: "iphone"
        case .trash: "trash"
        case .browserCaches: "globe"
        case .systemCaches: "internaldrive"
        case .systemLogs: "doc.text.magnifyingglass"
        case .mailAttachments: "paperclip"
        case .temporaryFiles: "clock.badge.xmark"
        case .emptyFolders: "folder"
        case .custom: "slider.horizontal.3"
        case .aiModels: "brain"
        case .xcode: "hammer"
        case .simulators: "ipad.and.iphone"
        case .packageCaches: "archivebox"
        case .projectArtifacts: "folder.badge.gearshape"
        case .ideCaches: "chevron.left.forwardslash.chevron.right"
        case .containers: "cube"
        }
    }
}

/// Used, purgeable and free space as one horizontal bar that fills from the leading edge.
struct CapacityBar: View {
    let volume: Volume

    var graduated = false
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        Canvas { context, size in
            let total = Double(max(volume.totalCapacity, 1))
            let used = Double(volume.usedExcludingPurgeable) / total
            let purgeable = Double(min(volume.purgeableEstimate, volume.usedCapacity)) / total
            let background = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2)
            context.fill(background, with: .color(.secondary.opacity(0.25)))
            context.clip(to: background)
            let segments: [(start: Double, length: Double, color: Color)] = [
                (0, used, .instrument), (used, min(purgeable, 1 - used), .orange),
            ]
            for segment in segments where segment.length > 0 {
                var x = segment.start * size.width
                let width = segment.length * size.width
                if layoutDirection == .rightToLeft { x = size.width - x - width }
                context.fill(
                    Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(segment.color))
            }
            if graduated {
                for step in 1..<100 {
                    let major = step.isMultiple(of: 10)
                    let height = major ? size.height : size.height * 0.25
                    let x = size.width * CGFloat(step) / 100
                    // Preserve narrow purgeable segments, even when they land on a major tick.
                    let position = Double(step) / 100
                    let fraction = layoutDirection == .rightToLeft ? 1 - position : position
                    if purgeable > 0, fraction >= used - 0.5 / size.width,
                        fraction <= used + purgeable + 0.5 / size.width
                    {
                        continue
                    }
                    let tick = CGRect(x: x - 0.5, y: size.height - height, width: 1, height: height)
                    context.fill(
                        Path(tick), with: .color(Color(nsColor: .windowBackgroundColor).opacity(major ? 0.58 : 0.32)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

extension Volume {
    /// Purgeable space is counted as used by macOS; the bar shows it as its own segment.
    var usedExcludingPurgeable: Int64 { max(0, usedCapacity - purgeableEstimate) }

    var symbol: String {
        switch kind {
        case .internal: "internaldrive"
        case .external: "externaldrive"
        case .network: "server.rack"
        case .diskImage: "opticaldiscdrive"
        case .other: "externaldrive.badge.questionmark"
        }
    }
}

extension FullDiskAccess {
    /// Privacy & Security › Full Disk Access in System Settings.
    static let settingsURL: URL? = SystemSettingsPane.fullDiskAccess.url

    /// Probes off the main thread; the probe touches the filesystem.
    static func currentStatus(home: String) async -> Status {
        let id = Bundle.main.bundleIdentifier ?? ""
        return await Task.detached { status(home: home, bundleID: id) }.value
    }
}

/// What a page shows before its first scan: what it looks for, and one Scan button. Pages never scan on their own
/// (field issue F3); the person starts every scan.
struct ScanPrompt: View {
    @Environment(WorkspaceNavigation.self) private var navigation: WorkspaceNavigation?
    @Environment(\.isEnabled) private var enabled
    // Keep the launch screen mounted between consuming the request and the async session starting.
    @State private var submitted = false
    let section: AppSection
    let description: LocalizedStringResource
    var buttonTitle: LocalizedStringResource = "Scan"
    let action: () -> Void

    var body: some View {
        Group {
            if submitted || navigation?.isScanRequested(section) == true {
                ScanProgressPage("Preparing scan…", symbol: section.symbol)
                    .onChange(of: enabled, initial: true) {
                        if enabled, navigation?.takeScan(section) == true {
                            submitted = true
                            action()
                        }
                    }
            } else {
                prompt
            }
        }
    }

    private var prompt: some View {
        WorkspacePrompt(symbol: section.symbol, title: section.title, description: description) {
            Button(action: action) {
                Label {
                    Text(buttonTitle)
                } icon: {
                    Image(systemName: "viewfinder")
                }.padding(.horizontal, 8)
            }
            .accessibilityIdentifier("review.scan")
        }
    }
}

struct WorkspacePrompt<Action: View>: View {
    let symbol: String
    let title: LocalizedStringResource
    let description: LocalizedStringResource
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            Image(systemName: symbol)
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(Color.instrument)
                .frame(width: 48, height: 48)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                Text(description).foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                action()
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, 8)
            }
        }
        .padding(24)
        .frame(maxWidth: 510, alignment: .leading)
        .workspaceCard()
        .padding(16)
    }
}

extension View {
    /// A control with its label drawn at full strength beside it. macOS draws a picker's own label faint, which fails
    /// text contrast; VoiceOver still reads the control's own label.
    func visibleLabel(_ title: LocalizedStringResource) -> some View {
        HStack(spacing: 6) {
            Text(title)
            labelsHidden()
        }
    }
}

extension Color {
    /// Supporting labels over the tinted panel and table backgrounds.
    static let supportingText = Color.primary.opacity(0.82)

    static let instrument = Color(
        nsColor: NSColor(name: nil) { appearance in
            if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                return NSColor(srgbRed: 0.32, green: 0.79, blue: 0.98, alpha: 1)
            }
            return NSColor(srgbRed: 0.02, green: 0.39, blue: 0.61, alpha: 1)
        })
}

private struct WorkspaceStyle: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .tint(Color.instrument)
            .environment(\.defaultMinListRowHeight, WorkspaceLayout.row)
            .tableStyle(.inset(alternatesRowBackgrounds: false))
            .listStyle(.inset)
            .symbolRenderingMode(.hierarchical)
            .transaction { transaction in
                if reduceMotion {
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
            }
    }
}

private struct FeedbackMotion<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: value)
    }
}

extension View {
    func workspaceStyle() -> some View { modifier(WorkspaceStyle()) }

    func feedbackMotion<Value: Equatable>(value: Value) -> some View {
        modifier(FeedbackMotion(value: value))
    }
}

extension View {
    func reviewGroup() -> some View {
        padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))
    }
}
