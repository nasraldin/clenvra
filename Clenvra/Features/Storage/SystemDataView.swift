import ClenvraKit
import SwiftUI

/// The Space Map's "What's in System Data" popover: the parts of System Data that can be measured, each with a short
/// explanation and, where Clenvra can help, a link to the page that does. Read-only.
struct SystemDataView: View {
    let rootVolume: Volume?
    let navigate: (AppSection) -> Void

    @State private var breakdown: SystemDataBreakdown?

    var body: some View {
        AppPopover(title: Text("What's in System Data"), identifier: "storage.systemData") {
            Text("macOS counts these as System Data. Some of it frees itself; the rest Clenvra can help with.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let breakdown {
                VStack(spacing: 0) { rows(breakdown) }
                    .popoverGroup(verticalInset: 3)
            } else {
                HStack {
                    Spacer()
                    ProgressView().controlSize(.small)
                    Spacer()
                }
                .padding(.vertical, 24)
            }
        }
        .accessibilityIdentifier("storage.systemData")
        .task {
            breakdown = await SystemDataReader.read(runner: ProcessCommandRunner(), rootVolume: rootVolume)
        }
    }

    @ViewBuilder private func rows(_ breakdown: SystemDataBreakdown) -> some View {
        SystemDataRow(
            title: "Swap", symbol: "memorychip", value: sizeText(breakdown.swapUsed),
            explanation: "Memory macOS moved to disk; it shrinks after a restart.")
        Divider().padding(.leading, PopoverRow.textInset)
        SystemDataRow(
            title: "Local snapshots", symbol: "clock.arrow.circlepath",
            value: snapshotCount(breakdown.localSnapshots.count),
            explanation: "Time Machine and macOS updates keep these copies of your disk for a while.",
            link: ("Open Snapshots", { navigate(.snapshots) }))
        Divider().padding(.leading, PopoverRow.textInset)
        SystemDataRow(
            title: "Simulator runtimes", symbol: "iphone", value: sizeText(breakdown.simulatorRuntimes),
            explanation: "Xcode needs these only to run apps in a simulator.",
            link: ("Open Developer Tools", { navigate(.developerTools) }))
        Divider().padding(.leading, PopoverRow.textInset)
        SystemDataRow(
            title: "Purgeable", symbol: "arrow.3.trianglepath", value: sizeText(breakdown.purgeable),
            explanation: "Space macOS frees by itself when needed.")
    }

    private func snapshotCount(_ count: Int) -> Text {
        switch count {
        case 0: Text("None")
        case 1: Text("1 snapshot")
        default: Text("\(count) snapshots")
        }
    }

    private func sizeText(_ bytes: Int64?) -> Text {
        guard let bytes, bytes > 0 else { return Text("None") }
        return Text(bytes.formatted(.byteCount(style: .file)))
    }
}

private struct SystemDataRow: View {
    let title: LocalizedStringResource
    let symbol: String
    let value: Text
    let explanation: LocalizedStringResource
    var link: (title: LocalizedStringResource, action: () -> Void)?

    var body: some View {
        HStack(spacing: PopoverRow.gap) {
            PopoverRow.icon(symbol)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.headline)
                    Spacer()
                    if let link {
                        Button(action: link.action) { Text(link.title) }
                            .buttonStyle(.link).font(.callout)
                    }
                }
                Text(explanation)
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            value.font(.headline).monospacedDigit().fixedSize().frame(minWidth: 78, alignment: .trailing)
        }
        .padding(.vertical, 6)
        .frame(minHeight: PopoverRow.height)
        .accessibilityElement(children: .contain)
    }
}
