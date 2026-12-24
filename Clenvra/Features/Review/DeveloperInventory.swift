import ClenvraKit
import SwiftUI

/// Tool-managed items have their own confirmation and never join the file Trash selection.
struct DeveloperInventory: View {
    let session: ToolStorageSession
    let scan: CleanupSession
    let openTools: () -> Void
    @State private var expanded = true
    @State private var confirming: ToolStorage?
    @State private var result = false

    private var scanning: Bool {
        if case .scanning = scan.phase { return true }
        return false
    }

    var body: some View {
        let platforms = session.rows.filter { $0.id.hasPrefix("simulators.runtime.") }
            .sorted {
                if $0.olderRuntime != $1.olderRuntime { return $0.olderRuntime }
                return String(localized: $0.tool).localizedStandardCompare(String(localized: $1.tool))
                    == .orderedAscending
            }
        VStack(spacing: 0) {
            if scan.lastScanned != nil || scanning {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        if platforms.isEmpty {
                            Label("Developer Tools", systemImage: AppSection.developerTools.symbol)
                                .font(.headline)
                        } else {
                            Button {
                                expanded.toggle()
                            } label: {
                                Label {
                                    Text("Installed simulator platforms (\(platforms.count))").font(.headline)
                                } icon: {
                                    Image(systemName: expanded ? "chevron.down" : "chevron.forward")
                                        .font(.caption.bold()).frame(width: 14)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(Text(expanded ? "Collapse" : "Expand"))
                        }
                        Spacer(minLength: 0)
                        if session.phase == .inspecting {
                            ProgressView().controlSize(.small)
                            Text("Checking developer tools…").font(.callout).foregroundStyle(.secondary)
                        }
                        Button("Review tools and caches…", action: openTools)
                    }
                    if !platforms.isEmpty && expanded {
                        if platforms.count <= 5 {
                            rows(platforms)
                        } else {
                            ScrollView {
                                rows(platforms).scrollTargetLayout()
                            }
                            .scrollTargetBehavior(.viewAligned)
                            .frame(height: 5 * rowHeight)
                        }
                    } else if platforms.isEmpty && session.phase == .ready {
                        Text("No simulator platforms reported. Check Xcode › Settings › Components.")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .feedbackMotion(value: expanded)
                Divider()
            }
        }
        .onChange(of: scanning, initial: true) { _, active in
            if (active && session.phase == .ready) || ((active || scan.lastScanned != nil) && session.phase == .idle) {
                Task { await session.inspect() }
            }
        }
        .sheet(item: $confirming) { row in
            ConfirmToolCleanupSheet(row: row) {
                confirming = nil
                Task {
                    await session.runCleanup(rowID: row.id)
                    result = true
                }
            }
        }
        .sheet(isPresented: $result) {
            if let run = session.lastRun { ToolRunResultSheet(run: run) }
        }
    }

    private let rowHeight: CGFloat = 34

    private func rows(_ platforms: [ToolStorage]) -> some View {
        let hasManagedRows = platforms.contains { $0.cleanup == nil }
        return VStack(spacing: 0) {
            ForEach(platforms) { row in
                HStack(spacing: 12) {
                    Image(systemName: row.category.symbol)
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    Text(row.tool).lineLimit(1)
                    if row.olderRuntime {
                        Text("Older").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if let date = row.lastUsed {
                        Text("Last used \(date, format: .relative(presentation: .numeric))")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if let bytes = row.size {
                        SizeText(bytes: bytes).frame(width: 80, alignment: .trailing)
                    }
                    Group {
                        if row.cleanup != nil {
                            Button("Remove…") { confirming = row }
                                .disabled(session.phase != .ready)
                                .accessibilityValue(Text(row.tool))
                        } else {
                            Text("Managed by Xcode").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: hasManagedRows ? 130 : nil, alignment: .trailing)
                }
                .frame(height: rowHeight)
                .padding(.leading, 20)
                .padding(.trailing, platforms.count > 5 ? 16 : 0)
                .overlay(alignment: .bottom) {
                    if row.id != platforms.last?.id { Divider().padding(.leading, 50) }
                }
            }
        }
    }
}
