import ClenvraKit
import SwiftUI

extension Volume {
    /// Match the capacity scale, which draws purgeable space separately.
    var actualFreeRatio: Double {
        guard totalCapacity > 0 else { return 0 }
        return Double(availableCapacity) / Double(totalCapacity)
    }

    /// Share of the volume macOS can make available, counting purgeable space as free (as macOS does when it needs room).
    var freeRatio: Double {
        guard totalCapacity > 0 else { return 0 }
        return Double(availableForImportantUsage ?? availableCapacity) / Double(totalCapacity)
    }
}

/// A single review destination with its estimate and explanation.
struct OverviewRecommendationRow: View {
    let recommendation: OverviewRecommendations.Recommendation
    let tool: ToolStorage?
    let navigate: (AppSection) -> Void

    private var destination: AppSection {
        if case .toolCommand = recommendation.kind { return .developerTools }
        return recommendation.destination.section
    }

    var body: some View {
        Button {
            navigate(destination)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: tool?.category.symbol ?? destination.symbol)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.instrument)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    title.font(.body.weight(.medium))
                    if let explanation {
                        explanation
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if let tool {
                    HStack(spacing: 8) {
                        if tool.olderRuntime { Text("Older") }
                        if let date = tool.lastUsed {
                            Text("Last used \(date, format: .relative(presentation: .numeric))")
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                }
                if let bytes = recommendation.bytes {
                    SizeText(bytes: bytes).font(.headline).fixedSize().frame(minWidth: 90, alignment: .trailing)
                }
                Image(systemName: "chevron.forward")
                    .font(.caption.bold()).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 38)
            .contentShape(.rect)
        }
        .buttonStyle(ReviewRowStyle())
        .help(rowHelp)
        .accessibilityHint(Text("Show in \(Text(destination.title))"))
        .accessibilityIdentifier("overview.recommendation.\(recommendation.id)")
    }

    private var rowHelp: Text {
        if case .toolCommand(_, _, let command) = recommendation.kind {
            return Text(verbatim: command)
        }
        return Text("Show in \(Text(destination.title))")
    }

    private var title: Text {
        switch recommendation.kind {
        case .lowDiskSpace: Text("Startup disk is almost full")
        case .cleanupItems: Text("Caches, logs and other junk")
        case .developerItems: Text("Developer build data")
        case .toolCommand(_, let name, _): Text(name)
        case .reviewItem: Text("Large item to review")
        case .startupLeftovers: Text("Startup items left behind")
        case .securityAttention: Text("Security setting needs attention")
        }
    }

    private var explanation: Text? {
        switch recommendation.kind {
        case .lowDiskSpace(let ratio):
            Text(
                "Only \(ratio.formatted(.percent.precision(.fractionLength(0)))) is free. See what uses the most space."
            )
        case .cleanupItems(let count):
            Text("\(count) safe items that apps recreate when needed.")
        case .developerItems(let count):
            Text("\(count) safe items that your tools rebuild when needed.")
        case .toolCommand: nil
        case .reviewItem(let name):
            Text("\u{2068}\(name)\u{2069} is not selected automatically. Check whether you still need it.")
        case .startupLeftovers(let count):
            Text("\(count) startup items belong to apps that were removed.")
        case .securityAttention(let count):
            Text("\(count) security settings are off or need review.")
        }
    }
}

/// Memory pressure, startup-disk free share and battery condition on one line, with a way into System.
struct OverviewHealthLine: View {
    let health: SystemHealth?
    let startupVolume: Volume?
    let navigate: (AppSection) -> Void

    var body: some View {
        HStack(spacing: 18) {
            if let health {
                Label {
                    Text("Memory pressure: \(Text(pressureTitle(health.memoryPressure)))")
                } icon: {
                    Image(systemName: "memorychip")
                }
            }
            if let startupVolume {
                Label {
                    Text(
                        "\(startupVolume.actualFreeRatio.formatted(.percent.precision(.fractionLength(0)))) of disk free"
                    )
                } icon: {
                    Image(systemName: "internaldrive")
                }
            }
            if let condition = health?.battery?.condition, health?.battery?.isPresent == true {
                Label {
                    Text("Battery: \(condition)")
                } icon: {
                    Image(systemName: "battery.75percent")
                }
            }
            Spacer()
            Button {
                navigate(.system)
            } label: {
                Text("Show in \(Text(AppSection.system.title))")
            }
            .buttonStyle(.link)
            .accessibilityIdentifier("overview.health.system")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview.health")
    }

    private func pressureTitle(_ level: MemoryPressureLevel) -> LocalizedStringResource {
        switch level {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }
}

struct ReviewRowStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.11 : hovered ? 0.06 : 0))
                    .padding(.horizontal, -8)
            }
            .onHover { hovered = $0 }
            .feedbackMotion(value: hovered)
    }
}
