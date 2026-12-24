import ClenvraKit
import SwiftUI

/// The System pages: health, heavy processes, security checks and local snapshots. Each is its own sidebar page.
struct SystemView: View {
    let session: SystemSession
    let snapshots: SnapshotsSession
    let page: SystemTab

    enum SystemTab: String, CaseIterable, Identifiable {
        case health
        case processes
        case security
        case snapshots

        var id: String { rawValue }
    }

    private var pageSection: AppSection {
        switch page {
        case .health: .system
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
                case .health:
                    SystemHealthView(session: session, query: query)
                        .pageSearch(text: $searchText, prompt: "Search Health", section: .system)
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

// MARK: - Health View

private struct SystemHealthView: View {
    let session: SystemSession
    /// Shows only the rows whose title matches (already trimmed); a matching section title shows its whole section.
    let query: String

    private static let memoryLegend: [LocalizedStringResource] = [
        "App Memory", "Wired Memory", "Compressed Memory", "Available Memory",
    ]

    var body: some View {
        if let health = session.health {
            let battery = health.battery.flatMap { $0.isPresent && showsBattery($0) ? $0 : nil }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if showsMemory { memorySection(health: health) }
                    HStack(alignment: .top, spacing: 20) {
                        if showsPerformance { performanceSection(health: health) }
                        if let battery { batterySection(battery: battery) }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 20)
                .frame(maxWidth: 1040)
                .frame(maxWidth: .infinity)
            }
            .pageState(isShown: !showsMemory && !showsPerformance && battery == nil) {
                ContentUnavailableView.search(text: query)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var showsMemory: Bool {
        shows(section: "Memory", rows: ["Memory Pressure", "Total RAM", "Swap Used"] + Self.memoryLegend)
    }

    private var showsPerformance: Bool {
        shows(section: "System Performance", rows: ["CPU Usage", "Thermal State", "Uptime"])
    }

    private func showsBattery(_ battery: BatteryHealth) -> Bool {
        shows(section: "Battery", rows: batteryTitles(battery))
    }

    /// The battery rows this Mac reports.
    private func batteryTitles(_ battery: BatteryHealth) -> [LocalizedStringResource] {
        var titles: [LocalizedStringResource] = ["Charge"]
        if battery.maxCapacityPercent != nil { titles.append("Maximum Capacity") }
        if battery.cycleCount != nil { titles.append("Cycle Count") }
        if battery.condition != nil { titles.append("Condition") }
        return titles
    }

    private func matches(_ title: LocalizedStringResource) -> Bool {
        query.isEmpty || String(localized: title).localizedStandardContains(query)
    }

    /// A row is shown when the search is empty, its section's title matches, or its own title matches.
    private func shows(_ row: LocalizedStringResource, in section: LocalizedStringResource) -> Bool {
        matches(section) || matches(row)
    }

    private func shows(section: LocalizedStringResource, rows: [LocalizedStringResource]) -> Bool {
        matches(section) || rows.contains { matches($0) }
    }

    private func heading(_ title: LocalizedStringResource, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.instrument)
                .accessibilityHidden(true)
            Text(title).font(.title2.bold())
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func memorySection(health: SystemHealth) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                heading("Memory", symbol: "memorychip")
                Spacer()
                if shows("Memory Pressure", in: "Memory") {
                    HStack(spacing: 8) {
                        Text("Memory Pressure").foregroundStyle(.secondary)
                        pressureBadge(level: health.memoryPressure)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if matches("Memory") || Self.memoryLegend.contains(where: { matches($0) }) {
                MemoryDistributionBar(health: health)
                    .frame(height: 20)
                    .clipShape(Capsule())
                    .accessibilityHidden(true)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 4)) {
                    legendItem(color: .instrument, title: "App Memory", bytes: health.appMemory)
                    legendItem(color: .purple, title: "Wired Memory", bytes: health.wiredMemory)
                    legendItem(color: .orange, title: "Compressed Memory", bytes: health.compressedMemory)
                    legendItem(color: .green, title: "Available Memory", bytes: health.availableMemory)
                }
            }
            if shows("Total RAM", in: "Memory") || shows("Swap Used", in: "Memory") {
                metricRows {
                    if shows("Total RAM", in: "Memory") {
                        LabeledContent("Total RAM") { SizeText(bytes: Int64(health.totalPhysicalMemory)) }
                    }
                    if shows("Swap Used", in: "Memory") {
                        LabeledContent("Swap Used") { SizeText(bytes: Int64(health.swapUsed)) }
                    }
                }
            }
            Text(
                "macOS manages memory dynamically. High used memory is normal and keeps the system responsive; memory pressure is the true indicator of memory constraint."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func metricRows(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            Group(subviews: content()) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Divider() }
                    row.frame(minHeight: 38)
                }
            }
        }
        .labeledContentStyle(MetricStyle())
        .monospacedDigit()
        .reviewGroup()
    }

    private struct MetricStyle: LabeledContentStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 12) {
                configuration.label
                Spacer(minLength: 0)
                configuration.content
                    .fontWeight(.medium)
                    .multilineTextAlignment(.trailing)
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private func pressureBadge(level: MemoryPressureLevel) -> some View {
        switch level {
        case .normal: statusLabel("Normal", "checkmark.circle.fill", .green)
        case .warning: statusLabel("Warning", "exclamationmark.triangle.fill", .orange)
        case .critical: statusLabel("Critical", "exclamationmark.octagon.fill", .red)
        }
    }

    /// Only the symbol carries the status color: green or yellow text is unreadable on a light background.
    private func statusLabel(_ title: LocalizedStringResource, _ icon: String, _ color: Color) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(color)
        }
    }

    private func legendItem(color: Color, title: LocalizedStringResource, bytes: UInt64) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(title).font(.callout).foregroundStyle(.secondary)
            }
            SizeText(bytes: Int64(bytes)).font(.title3.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
    }

    private func performanceSection(health: SystemHealth) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("System Performance", symbol: "cpu")
            metricRows {
                if shows("CPU Usage", in: "System Performance") {
                    LabeledContent {
                        Text(health.cpuLoadPercent / 100, format: .percent.precision(.fractionLength(1)))
                            .contentTransition(.numericText())
                            .feedbackMotion(value: health.cpuLoadPercent)
                    } label: {
                        Text("CPU Usage")
                    }
                }
                if shows("Thermal State", in: "System Performance") {
                    LabeledContent {
                        thermalBadge(state: health.thermalState)
                    } label: {
                        Text("Thermal State")
                    }
                }
                if shows("Uptime", in: "System Performance") {
                    LabeledContent {
                        Text(formatUptime(seconds: health.uptime))
                    } label: {
                        Text("Uptime")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func thermalBadge(state: ThermalState) -> some View {
        switch state {
        case .nominal: statusLabel("Normal", "thermometer.low", .green)
        case .fair: statusLabel("Fair", "thermometer.medium", .yellow)
        case .serious: statusLabel("Serious", "thermometer.high", .orange)
        case .critical: statusLabel("Critical", "exclamationmark.triangle.fill", .red)
        }
    }

    private func batterySection(battery: BatteryHealth) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("Battery", symbol: "battery.75percent")
            metricRows {
                if shows("Charge", in: "Battery") {
                    LabeledContent {
                        Text(Double(battery.chargePercent) / 100, format: .percent)
                            .monospacedDigit()
                    } label: {
                        Text("Charge")
                    }
                }
                if let maxCap = battery.maxCapacityPercent, shows("Maximum Capacity", in: "Battery") {
                    LabeledContent {
                        Text(Double(maxCap) / 100, format: .percent)
                            .monospacedDigit()
                    } label: {
                        Text("Maximum Capacity")
                    }
                }
                if let cycles = battery.cycleCount, shows("Cycle Count", in: "Battery") {
                    LabeledContent {
                        Text(cycles, format: .number)
                    } label: {
                        Text("Cycle Count")
                    }
                }
                if let condition = battery.condition, shows("Condition", in: "Battery") {
                    LabeledContent {
                        Text(verbatim: condition)
                    } label: {
                        Text("Condition")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Localized by Foundation (e.g. "3 days, 4 hr" / Arabic equivalents), never hand-built English units.
    private func formatUptime(seconds: TimeInterval) -> String {
        Duration.seconds(max(60, seconds)).formatted(
            .units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
    }
}

/// Proportional segmented bar visualizing App, Wired, Compressed, and Available memory.
private struct MemoryDistributionBar: View {
    let health: SystemHealth

    var body: some View {
        GeometryReader { geometry in
            let total = Double(max(1, health.totalPhysicalMemory))
            let appRatio = Double(health.appMemory) / total
            let wiredRatio = Double(health.wiredMemory) / total
            let compRatio = Double(health.compressedMemory) / total
            let availRatio = Double(health.availableMemory) / total

            let ratios = [appRatio, wiredRatio, compRatio, availRatio]
            let gaps = max(0, ratios.count { $0 > 0 } - 1)
            let width =
                max(0, geometry.size.width - CGFloat(gaps)) / max(1, appRatio + wiredRatio + compRatio + availRatio)
            HStack(spacing: 1) {
                if appRatio > 0 { Color.instrument.frame(width: width * appRatio) }
                if wiredRatio > 0 { Color.purple.frame(width: width * wiredRatio) }
                if compRatio > 0 { Color.orange.frame(width: width * compRatio) }
                if availRatio > 0 { Color.green.frame(width: width * availRatio) }
            }
            .feedbackMotion(value: ratios)
        }
    }
}

// MARK: - Security View

private struct SystemSecurityView: View {
    let session: SystemSession
    /// Shows only the checks whose title matches (already trimmed); empty shows them all.
    let query: String
    let searchText: Binding<String>

    private var checks: [SecurityCheck] {
        guard !query.isEmpty else { return session.securityChecks }
        return session.securityChecks.filter {
            AppSearch.matches(query, any: [String(localized: SecurityCheckRow.title(for: $0.id)), $0.detail])
        }
    }

    var body: some View {
        Form {
            Section {
                ForEach(checks) { check in
                    SecurityCheckRow(check: check)
                }
            } header: {
                Text("Security Protections")
            } footer: {
                Text("Clenvra only reads these settings. Change them in System Settings.")
                    .font(.callout)
            }
        }
        .formStyle(.grouped)
        .pageState(isShown: checks.isEmpty && !session.securityChecks.isEmpty) {
            ContentUnavailableView.search(text: query)
        }
        .pageSearch(text: searchText, prompt: "Search Security Checks", section: .security)
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await session.refreshSecurity() }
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

private struct SecurityCheckRow: View {
    let check: SecurityCheck

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            statusIcon
                .accessibilityHidden(true)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Self.title(for: check.id))
                        .fontWeight(.medium)
                    Spacer()
                    statusLabel
                }

                Text(explanation(for: check.id))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Text(verbatim: check.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .environment(\.layoutDirection, .leftToRight)

                if let url = check.settingsURL {
                    if check.id == "firewall" {
                        // macOS has no link to the Firewall page itself; it is a row in Network.
                        Link(destination: url) {
                            Text("Open Network Settings…")
                        }
                        .font(.callout)
                        .padding(.top, 2)
                        Text("Then choose Firewall.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        Link("Open System Settings", destination: url)
                            .font(.callout)
                            .padding(.top, 2)
                    }
                }
            }
        }
        .padding(.vertical, 4)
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
            Text("Good")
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
    let session: SnapshotsSession
    /// Shows only the snapshots whose name or date matches (already trimmed); empty shows them all.
    let query: String
    let searchText: Binding<String>
    @State private var confirming: String?
    @State private var message: LocalizedStringResource?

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
        Form {
            Section {
                if session.snapshots.isEmpty {
                    Text(session.isLoading ? "Looking for snapshots…" : "No local snapshots on this Mac.")
                        .foregroundStyle(.secondary)
                } else if snapshots.isEmpty {
                    Text("No snapshots match “\(query)”.")
                        .foregroundStyle(.secondary)
                }
                ForEach(snapshots, id: \.self) { snapshot in
                    LabeledContent {
                        if session.canDelete {
                            Button(role: .destructive) {
                                confirming = snapshot
                            } label: {
                                Text("Delete…")
                            }
                        }
                    } label: {
                        if let date = LocalSnapshots.date(of: snapshot) {
                            Text(date, format: .dateTime.year().month().day().hour().minute())
                        } else {
                            Text(verbatim: snapshot)
                        }
                    }
                }
            } header: {
                Text("Local Time Machine Snapshots")
            } footer: {
                Text(
                    session.canDelete
                        ? "macOS removes these by itself when space runs low. Deleting one frees space now, but you can no longer restore from it. This cannot be undone."
                        : "macOS removes these by itself when space runs low. To delete one now, install the System Helper in Settings."
                )
                .font(.callout)
            }
        }
        .formStyle(.grouped)
        .task { await session.load() }
        .pageSearch(text: searchText, prompt: "Search Snapshots", section: .snapshots)
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await session.load() }
                } label: {
                    ToolbarLabel(title: "Refresh", symbol: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
                .help(Text("List the snapshots again (⌘R)"))
                .disabled(session.isLoading)
            }
        }
        .confirmationDialog(
            Text("Delete this snapshot?"),
            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } })
        ) {
            Button(role: .destructive) {
                guard let snapshot = confirming else { return }
                Task {
                    let outcome = await session.delete(snapshot)
                    message = outcome == .deleted ? nil : "The snapshot could not be deleted."
                }
            } label: {
                Text("Delete Snapshot")
            }
        } message: {
            Text("You can no longer restore your Mac to this point. This cannot be undone.")
        }
        .alert(
            Text("Snapshots"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
        ) {
        } message: {
            if let message { Text(message) }
        }
    }
}
