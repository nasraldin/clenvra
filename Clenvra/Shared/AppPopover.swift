import SwiftUI

/// A fixed header keeps dismissal available even with long folder lists or additional displays.
struct AppPopover<Content: View>: View {
    let title: Text
    let identifier: String
    var image: NSImage?
    var subtitle: Text?
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if let image {
                    Image(nsImage: image)
                        .resizable().scaledToFit().frame(width: 76, height: 58)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    title.font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    if let subtitle { subtitle.foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("\(identifier).done")
            }
            let bodyContent = VStack(alignment: .leading, spacing: 10, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
            ViewThatFits(in: .vertical) {
                bodyContent.fixedSize(horizontal: false, vertical: true)
                ScrollView { bodyContent }.workspaceScrolling()
            }
            .frame(maxHeight: 360)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

extension View {
    func popoverGroup(verticalInset: CGFloat = 12) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, verticalInset)
            .background(.quaternary.opacity(0.48), in: .rect(cornerRadius: 14))
    }
}

/// Shared alignment for detail and review rows, including the inset of their separators.
enum PopoverRow {
    static let symbolWidth: CGFloat = 26
    static let gap: CGFloat = 10
    static let textInset = symbolWidth + gap
    static let height: CGFloat = 64

    static func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(Color.instrument)
            .frame(width: symbolWidth)
            .accessibilityHidden(true)
    }
}
