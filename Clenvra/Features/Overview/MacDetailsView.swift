import AppKit
import ClenvraKit
import SwiftUI

struct MacDetailsView: View {
    let mac: MacSnapshot
    let volume: Volume?

    @State private var showSerial = false
    @State private var serial: String?
    @State private var screens = NSScreen.screens

    var body: some View {
        AppPopover(
            title: Text(verbatim: mac.model), identifier: "overview.macDetails",
            image: NSImage(named: NSImage.computerName) ?? NSWorkspace.shared.icon(forFile: "/"),
            subtitle: Text(verbatim: "macOS " + mac.system)
        ) {
            hardware
        }
        .onAppear { serial = MacSnapshot.serialNumber() }
        .onDisappear { showSerial = false }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) {
            _ in
            screens = NSScreen.screens
        }
    }

    private var hardware: some View {
        VStack(spacing: 10) {
            Grid(horizontalSpacing: 10) {
                GridRow {
                    group {
                        heading("Processor", "cpu", mac.chip)
                        Divider()
                        detail("CPU Cores", mac.cores.formatted())
                        if let count = mac.coreGroups["Performance"] {
                            detail("Performance Cores", count.formatted())
                        }
                        if let count = mac.coreGroups["Efficiency"] {
                            detail("Efficiency Cores", count.formatted())
                        }
                    }
                    group {
                        heading("Graphics", "display", mac.graphics)
                        Divider()
                        if let cores = mac.gpuCores { detail("GPU Cores", cores.formatted()) }
                        if let family = mac.metalFamily { detail("Metal Support", family) }
                        let memory = Int64(ProcessInfo.processInfo.physicalMemory).formatted(.byteCount(style: .memory))
                        detail(mac.unifiedMemory ? "Unified Memory" : "Memory", memory)
                    }
                }
            }
            if volume != nil || !screens.isEmpty {
                group {
                    if let volume {
                        let format = volume.fileSystem?.uppercased()
                        let size = volume.totalCapacity.formatted(.byteCount(style: .file))
                        device("internaldrive", volume.name, [format, size].compactMap { $0 }.joined(separator: " · "))
                    }
                    ForEach(screens, id: \.self) { screen in
                        if volume != nil || screen != screens.first { Divider() }
                        device("display", screen.localizedName, displaySummary(screen))
                    }
                }
            }
            group {
                detail("Model Identifier", mac.identifier)
                if let serial {
                    Divider()
                    HStack(spacing: 10) {
                        Text("Serial Number").foregroundStyle(.secondary)
                        Spacer()
                        if showSerial {
                            Text(verbatim: serial).textSelection(.enabled).privacySensitive()
                        } else {
                            Text(verbatim: "••••••••••").foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                        Button {
                            showSerial.toggle()
                        } label: {
                            if showSerial { Text("Hide") } else { Text("Show") }
                        }
                        .buttonStyle(.link)
                        .accessibilityIdentifier("overview.macDetails.serial")
                    }
                }
            }
        }
        .monospacedDigit()
    }

    private func group<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .popoverGroup()
    }

    private func heading(_ label: LocalizedStringResource, _ icon: String, _ value: String?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(Color.instrument).accessibilityHidden(true)
            Text(label).font(.headline)
            Spacer(minLength: 4)
            if let value { Text(verbatim: value).font(.headline).textSelection(.enabled) }
        }
    }

    private func detail(_ label: LocalizedStringResource, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(verbatim: value).fontWeight(.medium).textSelection(.enabled)
        }.accessibilityElement(children: .combine)
    }

    private func device(_ icon: String, _ name: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(Color.instrument).frame(width: 20).accessibilityHidden(true)
            Text(verbatim: name).font(.headline).lineLimit(1).truncationMode(.middle).help(name)
            Spacer()
            Text(verbatim: value).foregroundStyle(.secondary).textSelection(.enabled).layoutPriority(1)
        }.frame(minHeight: 22).accessibilityElement(children: .combine)
    }

    // The desktop uses logical points, which can differ from the display's physical pixel count.
    private func displaySummary(_ screen: NSScreen) -> String {
        let size = screen.frame.size
        let resolution = "\(Int(size.width)) × \(Int(size.height))"
        let scale = String(localized: "Looks like \(resolution)")
        guard screen.maximumFramesPerSecond > 0 else { return scale }
        let rate = String(localized: "Up to \(screen.maximumFramesPerSecond) Hz")
        return "\(scale) · \(rate)"
    }
}
