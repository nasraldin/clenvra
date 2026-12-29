import ClenvraKit
import IOKit.ps
import SwiftUI

struct MacDashboard: View {
    @Environment(\.overviewLayout) private var layout
    let session: SystemSession
    let volume: Volume?
    let navigate: (AppSection) -> Void

    private typealias Traffic = (up: Int64, down: Int64)
    @State private var powerLoads: [Int64] = []
    @State private var traffic: [Traffic] = []
    @Environment(\.colorScheme) private var scheme
    private var uploadColor: Color { scheme == .dark ? Color(red: 0.5, green: 0.84, blue: 1) : .teal }
    private var downloadColor: Color { .blue }
    @State private var connection: String?
    @State private var remaining = kIOPSTimeRemainingUnknown
    @State private var cpuLoads: [Double?] = []
    @State private var gpuLoads: [Double?] = []
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Grid(horizontalSpacing: layout.gap, verticalSpacing: layout.gap) {
            GridRow {
                VStack(spacing: layout.gap) {
                    if let volume { disk(volume) }
                    if let battery = session.health?.battery, battery.isPresent { power(battery) }
                }.frame(maxWidth: .infinity)
                if let health = session.health { memory(health) }
            }
            if let latest = powerLoads.last {
                GridRow {
                    network
                    if let health = session.health { processor(health) }
                }
                GridRow {
                    powerUsage(latest)
                    gpu
                }
            } else {
                GridRow {
                    network
                    VStack(spacing: layout.gap) {
                        if let health = session.health { processor(health) }
                        gpu
                    }.frame(maxWidth: .infinity)
                }
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview.health")
        .task(id: phase) {
            guard phase == .active else { return }
            var previous: NetworkSample?
            traffic = []
            var firstSample = true
            while !Task.isCancelled {
                let (sample, load) = await Task.detached {
                    (NetworkSample.read(), MacSnapshot.systemLoadMilliwatts())
                }.value
                guard !Task.isCancelled else { return }
                if firstSample || load == nil { powerLoads = [] }
                firstSample = false
                if let load { powerLoads = Array(powerLoads.suffix(59)) + [load] }
                if previous?.interface != sample?.interface || previous == nil {
                    connection = sample.map { NetworkSample.label(for: $0.interface) }
                }
                if let rates = sample?.rates(since: previous) {
                    traffic = Array(traffic.suffix(59)) + [rates]
                } else {
                    traffic = []
                }
                previous = sample
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .task(id: phase) {
            guard phase == .active else { return }
            var primed = false
            cpuLoads = []
            gpuLoads = []
            while !Task.isCancelled {
                let gpu = await Task.detached { MacSnapshot.gpuUsage() }.value
                guard !Task.isCancelled else { return }
                gpuLoads = Array(gpuLoads.suffix(39)) + [gpu]
                await session.refreshHealth()
                if primed, let health = session.health {
                    cpuLoads = Array(cpuLoads.suffix(39)) + [health.cpuLoadPercent]
                }
                remaining = IOPSGetTimeRemainingEstimate()
                primed = true
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func disk(_ disk: Volume) -> some View {
        panel {
            HStack {
                OverviewCardTitle(title: Text(verbatim: disk.name), symbol: disk.symbol)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Space Map") { navigate(.storage) }.buttonStyle(.link).font(.callout)
            }.font(.title3.bold())
            CapacityBar(volume: disk).frame(height: layout.spacious ? 14 : 8).accessibilityHidden(true)
            HStack {
                Text("Free \(disk.availableCapacity.formatted(.byteCount(style: .file)))").font(.headline)
                Spacer()
                Text("\(disk.actualFreeRatio.formatted(.percent.precision(.fractionLength(0)))) of disk free")
                    .foregroundStyle(.primary.opacity(0.82))
            }
            HStack {
                diskKey(.instrument, Text("Used \(disk.usedExcludingPurgeable.formatted(.byteCount(style: .file)))"))
                if disk.purgeableEstimate > 0 {
                    Spacer()
                    diskKey(.orange, Text("Purgeable ≈ \(disk.purgeableEstimate.formatted(.byteCount(style: .file)))"))
                }
            }.font(.callout)
        }.accessibilityIdentifier("overview.volume")
    }

    private func diskKey(_ color: Color, _ label: Text) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            label.foregroundStyle(.primary.opacity(0.82))
        }
    }

    private func power(_ battery: BatteryHealth) -> some View {
        panel {
            HStack {
                let level = min(4, max(0, (Int(battery.chargePercent) + 12) / 25)) * 25
                OverviewCardTitle(title: Text("Battery"), symbol: "battery.\(level)percent")
                if let condition = battery.condition {
                    Text(verbatim: condition).font(.callout).foregroundStyle(.primary.opacity(0.82))
                }
                Spacer()
                Text(Double(battery.chargePercent) / 100, format: .percent)
            }.font(.title3.bold())
            ProgressView(value: Double(battery.chargePercent), total: 100)
                .controlSize(layout.spacious ? .regular : .small)
                .tint(battery.chargePercent <= 15 ? .orange : .green).accessibilityLabel("Charge")
            HStack(spacing: 12) {
                if let cycles = battery.cycleCount { metric("Cycles", cycles.formatted()) }
                if let capacity = battery.maxCapacityPercent {
                    metric("Est. Capacity", (Double(capacity) / 100).formatted(.percent))
                }
                if remaining > 0 {
                    metric("Time Remaining", duration(remaining))
                } else if remaining == kIOPSTimeRemainingUnlimited {
                    metric("Power Source", String(localized: "Power Adapter"))
                } else {
                    metric("Time Remaining", "—")
                }
            }
        }
    }

    private var network: some View {
        VStack(alignment: .leading, spacing: layout.spacing) {
            HStack {
                OverviewCardTitle(title: Text("Network"), symbol: "network")
                Spacer()
                Text(connection ?? String(localized: "No connection")).foregroundStyle(.primary.opacity(0.82))
            }
            liveChart([(traffic.map(\.down), downloadColor), (traffic.map(\.up), uploadColor)])
            HStack {
                metric("Upload", rate(traffic.last?.up), symbol: "arrow.up", color: uploadColor)
                Divider()
                metric("Download", rate(traffic.last?.down), symbol: "arrow.down", color: downloadColor)
            }.fixedSize(horizontal: false, vertical: true)
        }
        .overviewCard(layout)
    }

    private var gpu: some View {
        panel { loadChart("GPU Usage", symbol: "display", samples: gpuLoads, color: .teal) }
    }

    private func powerUsage(_ milliwatts: Int64) -> some View {
        VStack(alignment: .leading, spacing: layout.spacing) {
            HStack {
                OverviewCardTitle(title: Text("Power Usage"), symbol: "bolt.fill")
                Spacer()
                let watts = Measurement(value: Double(milliwatts) / 1000, unit: UnitPower.watts)
                Text(
                    watts,
                    format: .measurement(
                        width: .abbreviated, usage: .asProvided,
                        numberFormatStyle: .number.precision(.fractionLength(1))))
            }.font(.title3.bold())
            liveChart([(powerLoads, .green)])
        }
        .overviewCard(layout)
        .accessibilityIdentifier("overview.powerUsage")
    }

    private func liveChart(_ series: [([Int64], Color)]) -> some View {
        let peak = CGFloat(max(1, series.compactMap { $0.0.max() }.max() ?? 0)) * 1.12
        return Canvas { context, size in
            let plot = CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3)
            var grid = Path()
            for row in 0...3 {
                let y = plot.minY + plot.height * CGFloat(row) / 3
                grid.move(to: CGPoint(x: plot.minX, y: y))
                grid.addLine(to: CGPoint(x: plot.maxX, y: y))
            }
            for column in 1..<6 {
                let x = plot.minX + plot.width * CGFloat(column) / 6
                grid.move(to: CGPoint(x: x, y: plot.minY))
                grid.addLine(to: CGPoint(x: x, y: plot.maxY))
            }
            context.stroke(
                grid, with: .color(.secondary.opacity(0.23)), style: StrokeStyle(lineWidth: 0.7, dash: [3, 4]))

            // All lines in a chart share a scale.
            for (values, color) in series {
                let step = plot.width / CGFloat(max(1, values.count - 1))
                var path = Path()
                var last: CGPoint?
                for (index, value) in values.enumerated() {
                    let point = CGPoint(
                        x: plot.maxX - CGFloat(values.count - 1 - index) * step,
                        y: plot.maxY - plot.height * CGFloat(value) / peak)
                    if let last {
                        let mid = (last.x + point.x) / 2
                        path.addCurve(
                            to: point, control1: CGPoint(x: mid, y: last.y), control2: CGPoint(x: mid, y: point.y))
                    } else {
                        path.move(to: point)
                    }
                    last = point
                }
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                if let last {
                    context.fill(
                        Path(ellipseIn: CGRect(x: last.x - 2.5, y: last.y - 2.5, width: 5, height: 5)),
                        with: .color(color))
                }
            }
        }
        .frame(minHeight: layout.chartHeight, idealHeight: layout.chartHeight, maxHeight: .infinity)
        .accessibilityHidden(true)
    }

    private func memory(_ health: SystemHealth) -> some View {
        let total = Double(max(1, health.totalPhysicalMemory))
        let used = min(1, Double(health.usedMemory) / total)
        let app = Double(health.appMemory) / total
        let wired = app + Double(health.wiredMemory) / total
        return panel {
            HStack {
                OverviewCardTitle(title: Text("Memory"), symbol: "memorychip")
                Spacer()
                let usedBytes = bytes(Int64(health.usedMemory))
                let totalBytes = bytes(Int64(health.totalPhysicalMemory))
                Text("\(usedBytes) of \(totalBytes) used")
                    .font(.callout).foregroundStyle(.primary.opacity(0.82))
                    .accessibilityIdentifier("overview.memoryUsage")
            }
            HStack(spacing: 22) {
                ZStack {
                    Circle().stroke(.secondary.opacity(0.2), lineWidth: 9)
                    segment(0, app, .instrument)
                    segment(app, wired, .pink)
                    segment(wired, used, .orange)
                    Text(used, format: .percent.precision(.fractionLength(0))).font(.title.bold())
                }
                .frame(width: layout.ring, height: layout.ring).padding(5)
                .accessibilityLabel("Memory Used")
                .accessibilityValue(used.formatted(.percent.precision(.fractionLength(0))))
                VStack(spacing: layout.spacing) {
                    key(.instrument, "App Memory", Int64(health.appMemory))
                    key(.pink, "Wired", Int64(health.wiredMemory))
                    key(.orange, "Compressed", Int64(health.compressedMemory))
                    key(.secondary.opacity(0.35), "Available", Int64(health.availableMemory))
                }
            }
            if layout.spacious { Divider() }
            HStack {
                metric("Memory Pressure", String(localized: pressure(health.memoryPressure)))
                metric("Swap Used", bytes(Int64(health.swapUsed)))
            }
        }
    }

    private func processor(_ health: SystemHealth) -> some View {
        panel {
            loadChart("CPU Load", symbol: "cpu", samples: cpuLoads, color: .instrument, fractionDigits: 1)
            HStack {
                if layout.compact {
                    Label {
                        Text(thermal(health.thermalState))
                    } icon: {
                        Image(systemName: "thermometer.medium")
                    }.accessibilityLabel("Thermal State").accessibilityValue(Text(thermal(health.thermalState)))
                    Spacer()
                    Text("Uptime").foregroundStyle(.primary.opacity(0.82))
                    Text(duration(health.uptime))
                } else {
                    metric("Thermal State", String(localized: thermal(health.thermalState)))
                    metric("Uptime", duration(health.uptime))
                }
            }
        }
    }

    @ViewBuilder
    private func loadChart(
        _ title: LocalizedStringResource, symbol: String, samples: [Double?], color: Color, fractionDigits: Int = 0
    )
        -> some View
    {
        HStack {
            OverviewCardTitle(title: Text(title), symbol: symbol)
            Spacer()
            if let latest = samples.last ?? nil {
                Text(latest / 100, format: .percent.precision(.fractionLength(fractionDigits)))
            } else {
                Text(verbatim: "—").foregroundStyle(.primary.opacity(0.82))
            }
        }.font(.title3.bold())
        Canvas { context, size in
            let step = size.width / 40
            for i in 0..<40 {
                let index = i - 40 + samples.count
                let value = index >= 0 ? (samples[index] ?? 0) / 100 : 0
                let track = CGRect(x: step * Double(i), y: 0, width: step - 2, height: size.height)
                context.fill(Path(track), with: .color(.secondary.opacity(0.12)))
                context.fill(
                    Path(
                        CGRect(
                            x: track.minX, y: size.height * (1 - value),
                            width: track.width, height: size.height * value)), with: .color(color))
            }
        }.frame(
            minHeight: layout.chartHeight, idealHeight: layout.chartHeight, maxHeight: layout.chartHeight + 16
        ).accessibilityHidden(true)
    }

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        // Keep the outer insets fixed. Extra grid height belongs between rows.
        Group(subviews: content()) { rows in
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Spacer(minLength: layout.spacing) }
                    row
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overviewCard(layout)
    }

    private func segment(_ start: Double, _ end: Double, _ color: Color) -> some View {
        Circle().trim(from: min(start, 1), to: min(end, 1)).stroke(color, lineWidth: 9).rotationEffect(.degrees(-90))
    }

    private func metric(
        _ name: LocalizedStringResource, _ value: String, symbol: String? = nil, color: Color = .instrument
    ) -> some View {
        VStack(alignment: .leading, spacing: layout.compact ? 0 : 2) {
            Text(name).font(.callout).foregroundStyle(.primary.opacity(0.82))
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).foregroundStyle(color) }
                Text(verbatim: value).font(symbol == nil || layout.compact ? .headline : .title3.bold())
            }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func key(_ color: Color, _ title: LocalizedStringResource, _ value: Int64) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(.primary.opacity(0.82))
            Spacer(minLength: 2)
            Text(bytes(value)).fixedSize()
        }.accessibilityElement(children: .combine)
    }

    private func bytes(_ value: Int64) -> String {
        value.formatted(.byteCount(style: .memory, spellsOutZero: false))
    }

    private func rate(_ value: Int64?) -> String {
        guard let value else { return "—" }
        return String(localized: "\(value.formatted(.byteCount(style: .file, spellsOutZero: false)))/s")
    }

    private func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated))
    }

    private func pressure(_ value: MemoryPressureLevel) -> LocalizedStringResource {
        switch value {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }

    private func thermal(_ value: ThermalState) -> LocalizedStringResource {
        switch value {
        case .nominal: "Normal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        }
    }
}
