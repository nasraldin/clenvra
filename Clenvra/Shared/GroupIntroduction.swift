import SwiftUI

struct GroupIntroduction: View {
    let group: AppSection.Group
    let select: (AppSection) -> Void

    var body: some View {
        GeometryReader { pane in
            let compact = pane.size.height < 480
            let pages = group.pages
            let columns = pages.count == 4 ? 2 : 3
            let gap = CGFloat(16)
            let width = min(228, (pane.size.width - gap * CGFloat(columns - 1)) / CGFloat(columns))
            ScrollView {
                VStack(spacing: compact ? 20 : 32) {
                    Text(group.title)
                        .font(.system(size: 32, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: gap) {
                        ForEach(0..<((pages.count + columns - 1) / columns), id: \.self) { row in
                            HStack(spacing: gap) {
                                ForEach(pages.dropFirst(row * columns).prefix(columns)) { page in
                                    Button {
                                        select(page)
                                    } label: {
                                        VStack(spacing: compact ? 12 : 18) {
                                            Image(systemName: page.symbol)
                                                .font(.system(size: compact ? 42 : 54, weight: .medium))
                                                .symbolRenderingMode(.hierarchical)
                                                .foregroundStyle(Color.instrument)
                                                .frame(height: compact ? 52 : 68)
                                                .accessibilityHidden(true)
                                            Text(page.title)
                                                .font(.system(size: 16, weight: .semibold))
                                                .multilineTextAlignment(.center)
                                                .lineLimit(2).minimumScaleFactor(0.85)
                                        }
                                        .padding(.horizontal, 10)
                                        .frame(width: width, height: compact ? 134 : 176)
                                    }
                                    .buttonStyle(GroupToolStyle())
                                    .accessibilityIdentifier("group.\(page.rawValue)")
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: pane.size.height)
            }.workspaceScrolling()
                .scrollBounceBehavior(.basedOnSize)
        }
        .workspaceBody()
    }
}

private struct GroupToolStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: WorkspaceLayout.radius)
        configuration.label
            .workspacePanel()
            .background(Color.primary.opacity(configuration.isPressed ? 0.12 : hovered ? 0.06 : 0), in: shape)
            .contentShape(shape)
            .onHover { hovered = $0 }
            .feedbackMotion(value: hovered)
    }
}
