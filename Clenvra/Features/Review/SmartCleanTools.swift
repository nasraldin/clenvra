import ClenvraKit
import SwiftUI

/// Each selected command is visible in the same confirmation as the files.
struct SmartCommandRows: View {
    let commands: [ToolStorage]

    var body: some View {
        ForEach(commands) { row in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label {
                        Text(row.tool).font(.headline)
                    } icon: {
                        Image(systemName: "terminal")
                    }
                    Spacer()
                    if let size = row.size { SizeText(bytes: size) }
                }
                Text(verbatim: row.cleanup?.summary ?? "").font(.callout.monospaced()).textSelection(.enabled)
                if let note = row.note { Text(note).font(.callout).foregroundStyle(.secondary) }
            }
            .padding(.vertical, 6)
        }
    }
}
