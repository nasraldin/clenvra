import SwiftUI

struct AboutView: View {
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    private let project = URL(string: "https://github.com/nasraldin/clenvra")

    var body: some View {
        GeometryReader { pane in
            let compact = pane.size.height < 540
            ScrollView {
                VStack(spacing: compact ? 16 : 26) {
                    VStack(spacing: 6) {
                        Image(nsImage: NSApp.applicationIconImage)
                            .resizable().scaledToFit()
                            .frame(height: compact ? 84 : 124)
                            .accessibilityHidden(true)
                        Text(verbatim: "Clenvra")
                            .font(.system(size: 32, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        Text("Version \(version) (\(build))")
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("about.version")
                    }

                    if let project {
                        VStack(spacing: 0) {
                            resource(project, "Release Notes", "sparkles", "releases")
                            Divider().padding(.leading, 50)
                            resource(project, "Source Code", "chevron.left.forwardslash.chevron.right", "")
                            Divider().padding(.leading, 50)
                            resource(project, "Report an Issue", "bubble.left", "issues/new")
                        }
                        .frame(maxWidth: 376)
                        .workspacePanel()
                    }

                    VStack(spacing: 8) {
                        HStack(spacing: 4) {
                            if let website = URL(string: "https://nasraldin.com/") {
                                Link(destination: website) {
                                    HStack(spacing: 7) {
                                        Image(systemName: "globe")
                                        Text(verbatim: "nasraldin.com")
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 32)
                                    .contentShape(Capsule())
                                }
                                .accessibilityIdentifier("about.website")
                            }
                            Divider().frame(height: 14)
                            if let profile = URL(string: "https://x.com/_nasraldin") {
                                Link(destination: profile) {
                                    HStack(spacing: 7) {
                                        Text(verbatim: "𝕏").font(.system(size: 16, weight: .medium))
                                        Text(verbatim: "@_nasraldin")
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 32)
                                    .contentShape(Capsule())
                                }
                                .accessibilityLabel(Text(verbatim: "X · @_nasraldin"))
                                .accessibilityIdentifier("about.x")
                            }
                        }
                        .buttonStyle(AboutLinkStyle())
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.instrument)

                        HStack(spacing: 10) {
                            Text(verbatim: "© 2026 Nasr Aldin")
                            if let project {
                                Text(verbatim: "·")
                                Link("MIT License", destination: project.appending(path: "blob/HEAD/LICENSE"))
                                    .foregroundStyle(
                                        Color.instrument)
                            }
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: pane.size.height)
            }.workspaceScrolling()
                .scrollBounceBehavior(.basedOnSize)
        }
        .workspaceBody()
    }

    private func resource(_ project: URL, _ title: LocalizedStringResource, _ symbol: String, _ path: String)
        -> some View
    {
        Link(destination: path.isEmpty ? project : project.appending(path: path)) {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(Color.instrument).frame(width: 22)
                Text(title).fontWeight(.medium)
                Spacer()
                Image(systemName: "arrow.up.forward").font(.callout).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .frame(height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(AboutLinkStyle())
    }
}

private struct AboutLinkStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Color.primary.opacity(configuration.isPressed ? 0.12 : hovered ? 0.06 : 0), in: .rect(cornerRadius: 12)
            )
            .onHover { hovered = $0 }
    }
}
