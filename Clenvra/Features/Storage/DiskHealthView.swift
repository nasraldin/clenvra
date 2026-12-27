import ClenvraKit
import SwiftUI
import UniformTypeIdentifiers

struct DiskHealthView: View {
    @State private var drives: [DiskHealth] = []
    @State private var loading = true
    @State private var failed = false
    @State private var query = ""
    @State private var selection: String?
    @State private var revision = 0
    @State private var paneHeight: CGFloat = 560
    @State private var checked: Date?

    private var matches: [DiskHealth] {
        drives.filter { drive in
            query.isEmpty
                || ([drive.model, drive.id, drive.subtitle] + drive.volumes)
                    .contains { $0.localizedStandardContains(query) }
        }
    }

    var body: some View {
        VStack(spacing: WorkspaceLayout.gap) {
            if failed {
                ContentUnavailableView(
                    "Couldn’t read drives", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("Refresh to try again."))
            } else if loading && drives.isEmpty {
                ScanProgressPage("Checking disks…", symbol: "internaldrive")
            } else if drives.isEmpty {
                ContentUnavailableView("No physical drives found", systemImage: "externaldrive")
            } else {
                SummaryStrip {
                    SummaryMetric("Drives", "externaldrive", drives.count)
                    SummaryMetric("Verified", "checkmark.circle", drives.filter { $0.status == .verified }.count)
                    SummaryMetric(
                        "Needs attention", "exclamationmark.triangle", drives.filter { $0.status == .warning }.count)
                }
                if matches.isEmpty {
                    EmptySearchPage(query: query)
                } else {
                    table
                }
                HStack {
                    Text("Select a drive to view its health report.")
                    Spacer()
                    if let checked { Text(checked, style: .time) }
                }.foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: WorkspaceLayout.bar)
                    .statusBarBackground()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            paneHeight = $0
        }
        .pageSearch(text: $query, prompt: "Search Disks", section: .diskHealth)
        .workspaceToolbar {
            WorkspaceToolbarItem {
                Button {
                    revision += 1
                } label: {
                    ToolbarLabel(title: "Refresh", symbol: "arrow.clockwise")
                }
                .disabled(loading).keyboardShortcut("r", modifiers: .command).help("Refresh")
            }
        }
        .task { await DiskChanges.observe { revision += 1 } }

        .task(id: revision) {
            // Coalesce initial enumeration and bursts of device and volume notifications.
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            loading = true
            do {
                let snapshot = try await DiskHealthInventory.read()
                try Task.checkCancellation()
                drives = snapshot
                checked = Date()
                failed = false
                if !snapshot.contains(where: { $0.id == selection }) { selection = nil }
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                selection = nil
            }
            loading = false
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            revision += 1
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            revision += 1
        }
        .workspaceSheet(isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } })) {
            if let disk = drives.first(where: { $0.id == selection }) {
                HealthReport(disk: disk, checked: checked, loading: loading, height: min(700, paneHeight + 8)) {
                    revision += 1
                }
                .id(disk.serial ?? disk.model)
            }
        }
    }

    private var table: some View {
        WorkspaceTable(WorkspaceRows(matches), selection: $selection) {
            TableColumn("Drive") { disk in
                HStack(spacing: 10) {
                    DriveIcon(disk: disk, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: disk.model).fontWeight(.medium)
                        Text(verbatim: disk.shortDescription).font(.caption).foregroundStyle(Color.supportingText)
                    }.lineLimit(1)
                }.accessibilityIdentifier("drive." + disk.id)
            }
            TableColumn("Capacity") { disk in Text(verbatim: disk.size) }.width(88)
            TableColumn("Temperature") { disk in Text(verbatim: disk.degrees) }.width(105)
            TableColumn("SSD life left") { disk in Text(verbatim: disk.life) }.width(94)
            TableColumn("Health") { disk in
                HStack {
                    DriveStatus(disk: disk)
                    Spacer()
                    Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.secondary)
                }
            }.width(152)
        }
        .accessibilityIdentifier("diskHealth.drives")
        .accessibilityLabel(Text("Disk Health"))
    }
}

struct DiskHealthIcon: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.2)
                .fill(LinearGradient(colors: [.blue, .indigo], startPoint: .top, endPoint: .bottom))
            Circle().fill(.white.opacity(0.36))
                .overlay { Circle().fill(.blue).frame(width: size * 0.15) }
                .frame(width: size * 0.56).offset(y: -size * 0.12)
            Capsule().fill(.white.opacity(0.35))
                .frame(width: size * 0.62, height: size * 0.15).offset(y: size * 0.29)
            Capsule().fill(.white).frame(width: size * 0.09, height: size * 0.44)
                .rotationEffect(.degrees(39)).offset(y: size * 0.14)
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

private struct DriveIcon: View {
    let disk: DiskHealth
    let size: CGFloat
    var body: some View {
        Image(systemName: disk.isInternal == true ? "internaldrive.fill" : "externaldrive.fill")
            .font(.system(size: size * 0.56))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: [.blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: .rect(cornerRadius: size * 0.23)
            )
            .accessibilityHidden(true)
    }
}

private struct DriveStatus: View {
    let disk: DiskHealth
    var body: some View {
        switch disk.status {
        case .verified: Label("Verified", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .warning: Label("Needs attention", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .unavailable: Label("Unavailable", systemImage: "minus.circle").foregroundStyle(.secondary)
        }
    }
}

private struct Reading {
    let name: LocalizedStringResource
    var value: String
    var threshold: String = "—"
    var alert = false
}

extension DiskHealth {
    fileprivate var kind: String {
        if nvme { return "NVMe SSD" }
        if let solidState { return solidState ? "SSD" : "HDD" }
        return String(localized: "Drive")
    }
    fileprivate var shortDescription: String {
        let place = isInternal.map { $0 ? String(localized: "Internal") : String(localized: "External") }
        return [place, kind].compactMap { $0 }.joined(separator: " · ")
    }
    fileprivate var subtitle: String { [shortDescription, connection].compactMap { $0 }.joined(separator: " · ") }
    fileprivate var size: String { capacity?.formatted(.byteCount(style: .decimal)) ?? "—" }
    fileprivate var degrees: String { temperature.map { "\($0) °C" } ?? "—" }
    fileprivate var life: String { remainingLife.map { "\($0)%" } ?? "—" }

    fileprivate func identity(reveal: Bool) -> [Reading] {
        var fields = [
            Reading(name: "Device", value: "/dev/" + id), Reading(name: "Connection", value: connection ?? kind),
        ]
        if let vendor, !vendor.isEmpty { fields.append(Reading(name: "Vendor", value: vendor)) }
        if let firmware { fields.append(Reading(name: "Firmware", value: firmware)) }
        if let serial {
            fields.append(Reading(name: "Serial number", value: reveal ? serial : "•••• " + serial.suffix(4)))
        }
        if let capacity {
            fields.append(
                Reading(name: "Capacity", value: capacity.formatted(.byteCount(style: .decimal, allowedUnits: .bytes))))
        }
        if let blockSize {
            fields.append(
                Reading(
                    name: "Sector size",
                    value: Int64(blockSize).formatted(.byteCount(style: .file, allowedUnits: .bytes))))
        }
        if let scheme {
            fields.append(Reading(name: "Partition map", value: scheme.replacingOccurrences(of: "_", with: " ")))
        }
        if let rotationRate, rotationRate > 1 {
            fields.append(Reading(name: "Rotation rate", value: "\(rotationRate) RPM"))
        }
        if let hours = counters["POWER_ON_HOURS"] {
            fields.append(Reading(name: "Power-on hours", value: hours.formatted()))
        }
        if let cycles = counters["POWER_CYCLES"] {
            fields.append(Reading(name: "Power cycles", value: cycles.formatted()))
        }
        for written in [false, true] {
            if let bytes = transferBytes(written: written) {
                fields.append(
                    Reading(
                        name: written ? "Total written" : "Total read",
                        value: bytes.formatted(.byteCount(style: .decimal))))
            }
        }
        fields.append(Reading(name: "Volumes", value: volumes.isEmpty ? "—" : volumes.joined(separator: ", ")))
        return fields
    }

    fileprivate var readings: [Reading] {
        let attributes: [(String, LocalizedStringResource)] = [
            ("CRITICAL_WARNING", "Critical warning"), ("TEMPERATURE", "Temperature"),
            ("AVAILABLE_SPARE", "Available spare"),
            ("PERCENTAGE_USED", "SSD life used"), ("DATA_UNITS_READ", "Data units read"),
            ("DATA_UNITS_WRITTEN", "Data units written"),
            ("HOST_READ_COMMANDS", "Host read commands"), ("HOST_WRITE_COMMANDS", "Host write commands"),
            ("CONTROLLER_BUSY_TIME", "Controller busy time"), ("POWER_CYCLES", "Power cycles"),
            ("POWER_ON_HOURS", "Power-on hours"),
            ("UNSAFE_SHUTDOWNS", "Unsafe shutdowns"), ("MEDIA_ERRORS", "Media errors"),
            ("NUM_ERROR_INFO_LOG_ENTRIES", "Error log entries"),
        ]
        return attributes.compactMap { key, name in
            guard let raw = counters[key] else { return nil }
            var row = Reading(name: name, value: raw.formatted())
            switch key {
            case "TEMPERATURE": row.value = degrees
            case "AVAILABLE_SPARE":
                row.value += "%"
                if let threshold = counters["AVAILABLE_SPARE_THRESHOLD"] {
                    row.threshold = "\(threshold)%"
                    row.alert = raw < threshold
                }
            case "PERCENTAGE_USED":
                row.value += "%"
                row.alert = raw >= 100
            case "MEDIA_ERRORS", "CRITICAL_WARNING": row.alert = raw > 0
            case "CONTROLLER_BUSY_TIME": row.value += " min"
            default: break
            }
            return row
        }
    }
}

private struct HealthReport: View {
    let disk: DiskHealth
    let checked: Date?
    let loading: Bool
    let height: CGFloat
    let refresh: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var reveal = false
    @State private var saveFailed = false

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                DiskHealthIcon(size: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: disk.model).font(.title2.bold())
                    Text(verbatim: disk.subtitle).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: refresh) {
                    ToolbarLabel(title: "Refresh", symbol: "arrow.clockwise", iconOnly: true)
                }.buttonStyle(.plain).disabled(loading).help("Refresh")
                Button {
                    dismiss()
                } label: {
                    ToolbarLabel(title: "Close", symbol: "xmark", iconOnly: true)
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityIdentifier("diskHealth.close")
            }
            HStack(spacing: 12) {
                metric("Health", "waveform.path.ecg") { DriveStatus(disk: disk) }
                metric("Temperature", "thermometer.medium") { Text(verbatim: disk.degrees) }
                metric("SSD life left", "gauge.with.dots.needle.67percent") {
                    HStack {
                        Text(verbatim: disk.life)
                        if let life = disk.remainingLife {
                            ProgressView(value: Double(life), total: 100).tint(
                                life == 0 ? Color.orange : Color.instrument
                            )
                            .accessibilityHidden(true)
                        }
                    }
                }
                metric("Capacity", "internaldrive") { Text(verbatim: disk.size) }
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 10) {
                    HStack {
                        Text("Drive information").font(.headline)
                        Spacer()
                        if disk.serial != nil {
                            Button {
                                reveal.toggle()
                            } label: {
                                Image(systemName: reveal ? "eye.slash" : "eye")
                            }.buttonStyle(.plain).help(reveal ? "Hide serial number" : "Show serial number")
                        }
                    }
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(Array(disk.identity(reveal: reveal).enumerated()), id: \.offset) { _, row in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(row.name).foregroundStyle(.secondary).fixedSize()
                                    Spacer(minLength: 0)
                                    Text(verbatim: row.value).multilineTextAlignment(.trailing).textSelection(.enabled)
                                }
                            }
                        }
                    }.workspaceScrolling(clearance: 10)
                }.padding(16).frame(width: 330).workspacePanel()
                VStack(spacing: 10) {
                    HStack {
                        Text("SMART").font(.headline)
                        Spacer()
                        Text(verbatim: disk.smartStatus ?? "—").foregroundStyle(.secondary)
                    }
                    if disk.readings.isEmpty {
                        Spacer()
                        Image(systemName: "externaldrive.badge.questionmark").font(.system(size: 40)).foregroundStyle(
                            Color.instrument)
                        Text(
                            disk.readFailed
                                ? "Couldn’t read this drive. Refresh to try again."
                                : "macOS doesn’t report detailed SMART data for this drive or enclosure."
                        )
                        .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal)
                        Spacer()
                    } else {
                        HStack {
                            Text("Attribute")
                            Spacer()
                            Text("Value")
                            Text("Threshold").frame(width: 84, alignment: .trailing)
                        }.foregroundStyle(.secondary).font(.callout).padding(.trailing, 10)
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(Array(disk.readings.enumerated()), id: \.offset) { index, row in
                                    HStack {
                                        Text(row.name)
                                        Spacer()
                                        Text(verbatim: row.value).textSelection(.enabled)
                                        Text(verbatim: row.threshold).frame(width: 84, alignment: .trailing)
                                    }.foregroundStyle(row.alert ? Color.orange : Color.primary)
                                        .padding(.vertical, 6)
                                    if index + 1 < disk.readings.count { Divider() }
                                }
                            }
                        }.workspaceScrolling(clearance: 10)
                    }
                }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity).workspacePanel()
            }.monospacedDigit()
            HStack {
                if let checked {
                    Text(checked, format: .dateTime.day().month().year().hour().minute().second()).foregroundStyle(
                        .secondary)
                }
                Spacer()
                Button("Save Report…", action: save).disabled(loading).accessibilityIdentifier("diskHealth.save")
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .frame(width: 860, height: height)
        .workspaceStyle()
        .accessibilityElement(children: .contain).accessibilityIdentifier("diskHealth.report")
        .workspaceSheet(isPresented: $saveFailed) {
            WorkspaceDecision(
                title: Text("Couldn’t save the report"), message: Text("Choose a writable folder and try again."),
                symbol: "exclamationmark.triangle", informational: true, actionTitle: Text("OK")
            ) {}
        }
    }

    private func metric<Content: View>(
        _ name: LocalizedStringResource, _ symbol: String, @ViewBuilder value: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label {
                Text(name)
            } icon: {
                Image(systemName: symbol).foregroundStyle(Color.instrument)
            }
            .foregroundStyle(.secondary)
            value().font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.8)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).workspacePanel()
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "Clenvra-\(disk.id).txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var lines = [
            "Clenvra · " + disk.model, checked?.formatted() ?? "", "SMART: " + (disk.smartStatus ?? "—"),
            disk.subtitle, String(localized: "SSD life left") + ": " + disk.life,
        ]
        for row in disk.identity(reveal: false) + disk.readings {
            var line = String(localized: row.name) + ": " + row.value
            if row.threshold != "—" { line += " (" + String(localized: "Threshold") + ": " + row.threshold + ")" }
            lines.append(line)
        }
        do { try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8) } catch {
            saveFailed = true
        }
    }
}
