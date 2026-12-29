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
            HStack(spacing: PopoverRow.gap) {
                PopoverRow.icon(tool?.category.symbol ?? destination.symbol)
                VStack(alignment: .leading, spacing: 3) {
                    title.font(.headline).foregroundStyle(.primary)
                    if let explanation {
                        explanation
                    } else if let tool {
                        HStack(spacing: 8) {
                            Text(
                                tool.category == .simulators
                                    ? LocalizedStringResource("Simulators") : tool.category.title)
                            if tool.olderRuntime || tool.lastUsed != nil {
                                Divider().frame(height: 12)
                            }
                            if tool.olderRuntime { Text("Older") }
                            if let date = tool.lastUsed {
                                Text("Last used \(date, format: .relative(presentation: .numeric))")
                            }
                        }
                    } else {
                        Text(destination.title)
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

                if let bytes = recommendation.bytes {
                    SizeText(bytes: bytes).font(.headline).fixedSize().frame(minWidth: 78, alignment: .trailing)
                }
                Image(systemName: "chevron.forward")
                    .font(.caption.bold()).foregroundStyle(.secondary)
                    .frame(width: 10)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 6)
            .frame(minHeight: PopoverRow.height)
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

/// The symbol is decorative. VoiceOver reads the title once.
struct OverviewCardTitle: View {
    let title: Text
    let symbol: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .foregroundStyle(Color.instrument)
                .accessibilityHidden(true)
            title
        }.font(.title3.bold())
    }
}
