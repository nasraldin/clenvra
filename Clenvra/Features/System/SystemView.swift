import ClenvraKit
import SwiftUI

/// The System pages: heavy processes, security checks and local snapshots. Each is its own sidebar page.
struct SystemView: View {
    let session: SystemSession
    let snapshots: SnapshotsSession
    let page: SystemTab

    enum SystemTab: String, CaseIterable, Identifiable {
        case processes
        case security
        case snapshots

        var id: String { rawValue }
    }

    private var pageSection: AppSection {
        switch page {
        case .processes: .processes
        case .security: .security
        case .snapshots: .snapshots
        }
    }

    @State private var searchText = ""

    var body: some View {
        let query = AppSearch.normalized(searchText)
        VStack(spacing: 0) {
            Group {
                switch page {
                case .processes:
                    SystemProcessesView(session: session, query: query, searchText: $searchText)
                case .security:
                    SystemSecurityView(session: session, query: query, searchText: $searchText)
                case .snapshots:
                    SnapshotsView(session: snapshots, query: query, searchText: $searchText)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("review.results")
            .accessibilityLabel(Text(pageSection.title))
        }
        .onAppear {
            session.start()
            if session.securityChecks.isEmpty {
                Task { await session.refreshSecurity() }
            }
        }
        .onDisappear {
            session.stop()
        }
    }
}

// MARK: - Security View

private struct SystemSecurityView: View {
    @Environment(OperationFeedback.self) private var feedback
    let session: SystemSession
    /// Shows only the checks whose title matches (already trimmed); empty shows them all.
    let query: String
    let searchText: Binding<String>

    private var checks: [SecurityCheck] {
        guard !query.isEmpty else { return session.securityChecks }
        return session.securityChecks.filter {
            AppSearch.matches(query, any: [String(localized: SecurityCheckCard.title(for: $0.id)), $0.detail])
        }
    }

    var body: some View {
        GeometryReader { pane in
            let columns = pane.size.width >= 690 ? 3 : 2
            let gap = WorkspaceLayout.gap
            let rows = CGFloat((session.securityChecks.count + columns - 1) / columns)
            let height = max(180, (pane.size.height - 24) / max(1, rows) - gap)
            ScrollView {
                VStack(alignment: .leading, spacing: gap) {
                    Text("Security Protections").font(.title2.bold())
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns), spacing: gap
                    ) {
                        ForEach(checks) { check in
                            SecurityCheckCard(check: check, height: height)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(Text("Security Protections"))
                }
                .frame(maxWidth: .infinity)
            }.workspaceScrolling()
                .scrollBounceBehavior(.basedOnSize)
        }
        .pageState(isShown: session.isCheckingSecurity || checks.isEmpty) {
            if session.isCheckingSecurity || session.securityChecks.isEmpty {
                ScanProgressPage("Checking security…", symbol: "lock.shield")
            } else {
                EmptySearchPage(query: query)
            }
        }
        .pageSearch(text: searchText, prompt: "Search Security Checks", section: .security)
        .workspaceToolbar {
            WorkspaceToolbarItem {
                Button {
                    Task {
                        await session.refreshSecurity()
                        feedback.scan(.security, count: session.securityChecks.count)
                    }
                } label: {
                    ToolbarLabel(title: "Check Again", symbol: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
                .help(Text("Read the security settings again (⌘R)"))
                .disabled(session.isCheckingSecurity)
            }
        }
    }
}

private struct SecurityCheckCard: View {
    let check: SecurityCheck

    let height: CGFloat
    @State private var showingDetails = false

    private var symbol: String {
        switch check.id {
        case "sip": "lock.shield.fill"
        case "fileVault": "lock.rectangle.stack.fill"
        case "gatekeeper": "checkmark.seal.fill"
        case "firewall": "firewall.fill"
        case "xprotect": "shield.lefthalf.filled"
        case "securityUpdates": "arrow.triangle.2.circlepath.circle.fill"
        default: "shield.fill"
        }
    }

    var body: some View {
        let side = min(112, height * 0.34)
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .resizable().scaledToFit()
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.instrument)
                .frame(width: side, height: side)
                .padding(.bottom, 6)
                .accessibilityHidden(true)
            Text(Self.title(for: check.id))
                .font(height > 300 ? .title2.bold() : .title3.bold()).multilineTextAlignment(.center)
                .minimumScaleFactor(0.88)
            status
        }
        .padding(.horizontal, WorkspaceLayout.gap)
        .frame(maxWidth: .infinity, minHeight: height)
        .workspacePanel()
        .overlay(alignment: .topTrailing) {
            Button {
                showingDetails.toggle()
            } label: {
                ToolbarLabel(title: "Details", symbol: "info.circle", iconOnly: true)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(Text("Details"))
            .accessibilityLabel(
                Text(verbatim: "\(String(localized: Self.title(for: check.id))) – \(String(localized: "Details"))")
            )
            .accessibilityIdentifier("security.\(check.id).info")
            .popover(isPresented: $showingDetails) { details }
            .padding(6)
        }
    }

    private var status: some View {
        HStack(spacing: 6) {
            statusIcon.accessibilityHidden(true)
            statusLabel.font(.callout.weight(.medium))
        }
    }

    private var details: some View {
        AppPopover(title: Text(Self.title(for: check.id)), identifier: "security.\(check.id)") {
            Text(explanation(for: check.id)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                status
                Text(verbatim: check.detail)
                    .environment(\.layoutDirection, .leftToRight)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }.popoverGroup()
            if let url = check.settingsURL {
                HStack {
                    if check.id == "firewall" {
                        Link("Open Network Settings…", destination: url)
                        Text("Then choose Firewall.").foregroundStyle(.secondary)
                    } else {
                        Link("Open System Settings", destination: url)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch check.status {
        case .good:
            Image(systemName: "checkmark.shield.fill")
                .foregroundStyle(.green)
                .imageScale(.large)
        case .attention:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .imageScale(.large)
        case .unknown:
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
                .imageScale(.large)
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch check.status {
        case .good:
            Text("Normal")
        case .attention:
            Text("Attention")
        case .unknown:
            Text("Unknown")
        }
    }

    static func title(for id: String) -> LocalizedStringResource {
        switch id {
        case "sip": "System Integrity Protection"
        case "fileVault": "FileVault"
        case "gatekeeper": "Gatekeeper"
        case "firewall": "Firewall"
        case "xprotect": "XProtect"
        case "securityUpdates": "Security Updates"
        default: "Security Check"
        }
    }

    private func explanation(for id: String) -> LocalizedStringResource {
        switch id {
        case "sip": "Protects system-owned files and directories against unauthorized modification."
        case "fileVault": "Encrypts the system volume to prevent unauthorized access to your data."
        case "gatekeeper": "Enforces signature and notarization checks before opening downloaded apps."
        case "firewall": "Blocks unwanted incoming network connections and services."
        case "xprotect": "Apple built-in signature engine that detects and blocks known malware."
        case "securityUpdates": "Ensures critical security updates and system definitions install automatically."
        default: "Verifies macOS security configuration."
        }
    }
}

// MARK: - Local Time Machine snapshots

/// Local snapshots Time Machine keeps on the startup disk. macOS deletes them by itself when space runs low; deleting
/// one by hand frees space now but loses that restore point.
private struct SnapshotsView: View {
    @State private var preparing = true
    @Environment(OperationFeedback.self) private var feedback
    let session: SnapshotsSession
    /// Shows only the snapshots whose name or date matches (already trimmed); empty shows them all.
    let query: String
    let searchText: Binding<String>
    @State private var confirming: String?

    private var snapshots: [String] {
        guard !query.isEmpty else { return session.snapshots }
        return session.snapshots.filter { snapshot in
            snapshot.localizedStandardContains(query)
                || LocalSnapshots.date(of: snapshot).map {
                    $0.formatted(.dateTime.year().month().day().hour().minute()).localizedStandardContains(query)
                } == true
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: WorkspaceLayout.gap) {
                Text("Local Time Machine Snapshots").font(.title2.bold())
                Text(
                    session.canDelete
                        ? "macOS removes these by itself when space runs low. Deleting one frees space now, but you can no longer restore from it. This cannot be undone."
                        : "macOS removes these by itself when space runs low. To delete one now, install the System Helper in Settings."
                )
                .foregroundStyle(Color.supportingText)
                if session.snapshots.isEmpty {
                    Label(
                        "No local snapshots on this Mac.",
                        systemImage: "clock.arrow.circlepath"
                    )
                    .frame(maxWidth: .infinity, minHeight: 100)
                    .workspacePanel()
                } else if snapshots.isEmpty {
                    EmptySearchPage(query: query)
                }
                ForEach(snapshots, id: \.self) { snapshot in
                    HStack(spacing: WorkspaceLayout.gap) {
                        PopoverRow.icon("clock.arrow.circlepath")
                        VStack(alignment: .leading, spacing: 4) {
                            if let date = LocalSnapshots.date(of: snapshot) {
                                Text(date, format: .dateTime.year().month().day().hour().minute()).font(.headline)
                            }
                            Text(verbatim: snapshot).font(.callout).foregroundStyle(.secondary)
                                .environment(\.layoutDirection, .leftToRight)
                        }
                        Spacer()
                        if session.canDelete {
                            Button(role: .destructive) {
                                confirming = snapshot
                            } label: {
                                Text("Delete…")
                            }
                        }
                    }
                    .padding(WorkspaceLayout.inset)
                    .workspacePanel()
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Local Time Machine Snapshots"))
        }.workspaceScrolling()
            .pageState(isShown: preparing || session.isLoading) {
                ScanProgressPage("Looking for snapshots…", symbol: "clock.arrow.circlepath")
            }
            .task {
                await session.load()
                preparing = false
            }
            .pageSearch(text: searchText, prompt: "Search Snapshots", section: .snapshots)
            .workspaceToolbar {
                WorkspaceToolbarItem {
                    Button {
                        Task {
                            await session.load()
                            feedback.scan(.snapshots, count: session.snapshots.count)
                        }
                    } label: {
                        ToolbarLabel(title: "Refresh", symbol: "arrow.clockwise")
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    .help(Text("List the snapshots again (⌘R)"))
                    .disabled(session.isLoading)
                }
            }
            .workspaceSheet(isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } })) {
                if let snapshot = confirming {
                    DeleteReviewSheet(title: Text("Delete this snapshot?"), count: 1, allowsTrash: false) {
                        DeleteReviewRow(
                            title: Text(verbatim: LocalSnapshots.date(of: snapshot)?.formatted() ?? snapshot)
                        ) {
                            PopoverRow.icon("clock.arrow.circlepath")
                        } details: {
                            Text(verbatim: snapshot).textSelection(.enabled)
                        }
                    } options: {
                        Text("You can no longer restore your Mac to this point. This cannot be undone.").font(.callout)
                    } confirm: { _ in
                        confirming = nil
                        Task {
                            let outcome = await feedback.removing { await session.delete(snapshot) }
                            if outcome == .deleted {
                                feedback.show(.success, "Snapshot deleted", snapshot)
                            } else {
                                feedback.show(
                                    .failure, "Cleanup failed", String(localized: "The snapshot could not be deleted."))
                            }
                        }
                    }
                }
            }
    }
}
