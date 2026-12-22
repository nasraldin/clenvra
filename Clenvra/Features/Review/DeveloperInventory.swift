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
            .sorted { $0.olderRuntime && !$1.olderRuntime }
        VStack(alignment: .leading, spacing: 8) {
            if scan.lastScanned != nil || scanning {
                HStack {
                    Label("Developer Tools", systemImage: "terminal").font(.headline)
                    if session.phase == .inspecting { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Review tools and caches…", action: openTools)
                }
                if !platforms.isEmpty {
                    DisclosureGroup("Installed simulator platforms (\(platforms.count))", isExpanded: $expanded) {
                        ScrollView {
                            VStack(spacing: 6) {
                                ForEach(platforms) { row in
                                    HStack {
                                        Text(row.tool)
                                        if row.olderRuntime { Text("Older").foregroundStyle(.secondary).font(.caption) }
                                        Spacer()
                                        if let date = row.lastUsed {
                                            Text("Last used \(date, format: .relative(presentation: .numeric))")
                                                .foregroundStyle(.secondary).font(.callout)
                                        }
                                        if let bytes = row.size { SizeText(bytes: bytes) }
                                        if row.cleanup != nil {
                                            Button("Remove…") { confirming = row }.disabled(session.phase != .ready)
                                        } else {
                                            Text("Managed by Xcode").foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(height: CGFloat(min(4, platforms.count)) * 32)
                    }
                } else if session.phase == .ready {
                    Text("No simulator platforms reported. Check Xcode › Settings › Components.")
                        .foregroundStyle(.secondary)
                }
                Divider()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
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
}
