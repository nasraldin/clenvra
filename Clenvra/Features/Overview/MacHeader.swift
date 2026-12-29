import AppKit
import ClenvraKit
import SwiftUI

struct MacHeader<Action: View>: View {
    @Environment(\.overviewLayout) private var layout
    let volume: Volume?
    @ViewBuilder let action: () -> Action
    @State private var details = false
    private let mac = MacSnapshot.current

    var body: some View {
        HStack(spacing: layout.spacious ? 20 : 12) {
            Image(nsImage: NSImage(named: NSImage.computerName) ?? NSWorkspace.shared.icon(forFile: "/"))
                .resizable().scaledToFit().frame(
                    width: layout.spacious ? 116 : 84, height: layout.compact ? 60 : layout.spacious ? 108 : 78
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: layout.spacing) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(verbatim: mac.model).font(layout.spacious ? .title.bold() : .title2.bold())
                            Button("Mac Details", systemImage: "info.circle") { details.toggle() }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                                .accessibilityIdentifier("overview.macDetails")
                                .popover(isPresented: $details) { MacDetailsView(mac: mac, volume: volume) }
                        }
                        Text(verbatim: "macOS " + mac.system).foregroundStyle(.primary.opacity(0.82))
                    }
                    Spacer()
                    action()
                }
                if layout.spacious { Divider() }
                HStack(spacing: 12) {
                    spec("Processor", mac.chip, "cpu")
                    Divider()
                    spec(
                        "Memory", Int64(ProcessInfo.processInfo.physicalMemory).formatted(.byteCount(style: .memory)),
                        "memorychip")
                    if let volume {
                        Divider()
                        spec("Storage", volume.totalCapacity.formatted(.byteCount(style: .file)), "internaldrive")
                    }
                    if let graphics = mac.graphics {
                        Divider()
                        spec("Graphics", graphics, "display")
                    }
                }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func spec(_ title: LocalizedStringResource, _ value: String, _ symbol: String) -> some View {
        HStack(spacing: layout.compact ? 4 : 8) {
            Image(systemName: symbol)
                .font(layout.compact ? .body : .title3)
                .foregroundStyle(Color.instrument)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                if !layout.compact { Text(title).font(.callout).foregroundStyle(.primary.opacity(0.82)) }
                Text(verbatim: value).font(.headline)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .ignore).accessibilityLabel(
            Text(title)
        ).accessibilityValue(value).accessibilityAddTraits(.isStaticText)
    }
}
