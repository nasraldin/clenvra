import ClenvraKit
import SwiftUI

/// The read-only areas "Scan Everything" runs. Their state is read from the long-lived sessions, so it survives
/// leaving the Overview and reflects scans the user started in the sections themselves.
enum OverviewArea: CaseIterable, Identifiable {
    case cleanup, developer, tools, startup, security

    var id: Self { self }

    enum State: Equatable {
        case notRun
        case running
        case done
        /// The developer-tool session appears once the login-shell PATH is known.
        case unavailable
    }

    var title: LocalizedStringResource { section.title }

    var symbol: String { section.symbol }

    var section: AppSection {
        switch self {
        case .cleanup: .cleanup
        case .developer: .developer
        case .tools: .developerTools
        case .startup: .startup
        case .security: .security
        }
    }

    @MainActor
    func state(in environment: AppEnvironment) -> State {
        switch self {
        case .cleanup: Self.state(of: environment.cleanupSession.phase)
        case .developer: Self.state(of: environment.developerSession.phase)
        case .tools:
            switch environment.toolSession?.phase {
            case nil: .unavailable
            case .idle: .notRun
            case .inspecting, .running: .running
            case .ready: .done
            }
        case .startup:
            if environment.startupSession.isLoading {
                .running
            } else {
                environment.startupSession.hasLoaded ? .done : .notRun
            }
        case .security:
            if environment.systemSession.isCheckingSecurity {
                .running
            } else {
                environment.systemSession.securityChecks.isEmpty ? .notRun : .done
            }
        }
    }

    /// Starts this area's read-only scan and waits for it.
    @MainActor
    func run(in environment: AppEnvironment) async {
        switch self {
        case .cleanup: await environment.cleanupSession.scan()
        case .developer: await environment.developerSession.scan()
        case .tools: await environment.toolSession?.inspect()
        case .startup: await environment.startupSession.load(installedApps: environment.installedApps)
        case .security: await environment.systemSession.refreshSecurity()
        }
    }

    private static func state(of phase: CleanupSession.Phase) -> State {
        switch phase {
        case .idle: .notRun
        case .scanning, .cleaning: .running
        case .ready: .done
        }
    }
}

extension OverviewArea {
    /// Runs the given areas concurrently. Every area only reads; nothing is deleted from the Overview.
    @MainActor
    static func run(_ areas: [OverviewArea], in environment: AppEnvironment) async {
        // Each scan suspends while its work runs off the main actor, so these overlap.
        let tasks = areas.map { area in Task { await area.run(in: environment) } }
        for task in tasks { await task.value }
    }
}

/// Each column keeps its place as the scan description changes to progress and then a review link.
struct OverviewScanList<Actions: View>: View {
    @Environment(\.overviewLayout) private var layout
    let environment: AppEnvironment
    let navigate: (AppSection) -> Void
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        let completed = OverviewArea.allCases.count { $0.state(in: environment) == .done }
        VStack(alignment: .leading, spacing: layout.spacing) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                OverviewCardTitle(title: Text("Scan Areas"), symbol: "viewfinder").fixedSize()
                Spacer(minLength: 0)
                if completed > 0 {
                    Text("\(completed) of \(OverviewArea.allCases.count) scanned")
                        .monospacedDigit().foregroundStyle(.secondary)
                } else {
                    Text("Scans are read-only. Review results before removing anything.")
                        .font(.callout).foregroundStyle(.primary.opacity(0.82)).multilineTextAlignment(.trailing)
                }
                actions()
            }
            HStack(alignment: .top, spacing: 0) {
                ForEach(OverviewArea.allCases) { area in
                    let state = area.state(in: environment)
                    if area != OverviewArea.allCases.first { Divider() }
                    Group {
                        if state == .done {
                            Button {
                                navigate(area.section)
                            } label: {
                                column(area, state: state)
                            }
                            .buttonStyle(ReviewRowStyle())
                            .help(Text("Show \(Text(area.title))"))
                            .accessibilityIdentifier("overview.area.\(area)")
                        } else {
                            column(area, state: state)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 9)
                    .feedbackMotion(value: state)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, -9)
        }
    }

    private func column(_ area: OverviewArea, state: OverviewArea.State) -> some View {
        VStack(spacing: layout.compact ? 2 : 4) {
            ZStack {
                if state == .running {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: area.symbol)
                        .font(.system(size: layout.compact ? 15 : 19, weight: .medium))
                        .foregroundStyle(Color.instrument)
                        .accessibilityHidden(true)
                        .overlay(alignment: .bottomTrailing) {
                            if state == .done {
                                Image(systemName: "checkmark.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .green)
                                    .font(.system(size: 12, weight: .bold))
                                    .offset(x: 7, y: 3)
                                    .accessibilityLabel("Done")
                            }
                        }
                }
            }.frame(height: layout.compact ? 18 : 24)
            HStack(spacing: 4) {
                Text(area.title).font(.headline)
                if state == .done {
                    Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            Group {
                switch state {
                case .notRun: description(area)
                case .unavailable: Text("Looking for developer tools…")
                case .running: Text("Scanning…")
                case .done: doneHeadline(area)
                }
            }
            .font(.callout).monospacedDigit().foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical, layout.spacious ? 4 : 1)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func description(_ area: OverviewArea) -> Text {
        switch area {
        case .cleanup: Text("Caches and logs")
        case .developer: Text("Build files")
        case .tools: Text("Tool storage")
        case .startup: Text("Leftover agents")
        case .security: Text("Mac protections")
        }
    }

    @ViewBuilder
    private func doneHeadline(_ area: OverviewArea) -> some View {
        switch area {
        case .cleanup: sessionHeadline(environment.cleanupSession)
        case .developer: sessionHeadline(environment.developerSession)
        case .tools:
            let count = environment.toolSession?.rows.count { ($0.size ?? 0) > 0 } ?? 0
            if count > 0 {
                Text("\(count) tool stores found")
            } else {
                Text("No developer tool data found")
            }
        case .startup:
            let problems = environment.startupSession.problemCount
            if problems > 0 {
                Text("\(problems) items left behind by removed apps")
            } else {
                Text("\(environment.startupSession.items.count) startup items, none left behind")
            }
        case .security:
            let attention = environment.systemSession.securityChecks.count { $0.status == .attention }
            if attention > 0 {
                Text("\(attention) settings need attention")
            } else {
                Text("No issues found")
            }
        }
    }

    @ViewBuilder
    private func sessionHeadline(_ session: CleanupSession) -> some View {
        if session.selectedCount > 0 {
            Text(
                "\(session.selectedCount) safe items, \(Text(session.selectedBytes, format: .byteCount(style: .file)))"
            )
            .monospacedDigit()
        } else {
            Text("Nothing to clean")
        }
    }
}
