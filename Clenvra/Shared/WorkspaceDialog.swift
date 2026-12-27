import AppKit
import SwiftUI

/// Share chrome while leaving each sheet in control of its size and keyboard actions.
extension View {
    func workspaceSheet<Body: View>(
        isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Body
    ) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) { content().dialogSurface() }
    }

    func workspaceSheet<Item: Identifiable, Body: View>(
        item: Binding<Item?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (Item) -> Body
    ) -> some View {
        sheet(item: item, onDismiss: onDismiss) { value in content(value).dialogSurface() }
    }

    private func dialogSurface() -> some View {
        self.buttonBorderShape(.capsule)
            .presentationBackground(Color(nsColor: .windowBackgroundColor).gradient)
            .presentationCornerRadius(WorkspaceLayout.radius + 6)
    }
}

struct WorkspaceSheetHeading: View {
    let title: Text
    let symbol: String
    var tint: Color = .instrument

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 21, weight: .medium))
                .foregroundStyle(tint).frame(width: 42, height: 42)
                .workspacePanel().accessibilityHidden(true)
            title.font(.title2.bold()).accessibilityAddTraits(.isHeader)
        }
    }
}

struct WorkspaceDecision: View {
    let title: Text
    let message: Text
    let symbol: String
    var icon: NSImage?
    var destructive = false
    var informational = false
    var identifier = "decision"
    let actionTitle: Text
    let confirm: () -> Void
    @State private var messageHeight: CGFloat = 20
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if let icon {
                        Image(nsImage: icon).resizable().scaledToFit()
                    } else {
                        Image(systemName: symbol).font(.system(size: 25)).foregroundStyle(Color.instrument)
                            .frame(width: 48, height: 48).workspacePanel()
                    }
                }.frame(width: 48, height: 48).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 7) {
                    title.font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    ScrollView {
                        message.frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) {
                                $0.size.height
                            } action: {
                                messageHeight = $0
                            }
                    }.workspaceScrolling(clearance: 10).scrollBounceBehavior(.basedOnSize)
                        .frame(height: min(206, messageHeight))
                }
            }
            HStack(spacing: 10) {
                Spacer()
                if !informational {
                    Button("Cancel", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction).accessibilityIdentifier(identifier + ".cancel")
                }
                Button(role: destructive ? .destructive : nil) {
                    dismiss()
                    confirm()
                } label: {
                    actionTitle.frame(minWidth: 84)
                }
                .buttonStyle(.borderedProminent).tint(destructive ? Color.red : Color.instrument)
                .accessibilityIdentifier(identifier + ".confirm")
            }.controlSize(.large)
        }.padding(22).frame(width: 480)
    }
}

/// Capture the actual running instances at review time. A newly launched instance
/// or another copy with the same bundle identifier must never receive this request.
struct QuitRequest: Identifiable {
    let id = UUID()
    let name: String
    let instances: [NSRunningApplication]
    var icon: NSImage? { instances.first?.icon }

    init?(bundleID: String?, path: String? = nil) {
        let matches = NSWorkspace.shared.runningApplications.filter { app in
            guard !app.isTerminated, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                app.activationPolicy != .prohibited, let url = app.bundleURL,
                app.bundleIdentifier != "com.apple.finder"
            else { return false }
            if let bundleID, app.bundleIdentifier != bundleID { return false }
            if let path { return url.standardizedFileURL.path == URL(filePath: path).standardizedFileURL.path }
            return bundleID != nil
        }
        guard let first = matches.first, let name = first.localizedName,
            matches.allSatisfy({ $0.bundleURL == first.bundleURL })
        else { return nil }
        self.name = name
        instances = matches
    }
}

struct QuitForReview: View {
    let bundleID: String?
    var path: String?
    var compact = false
    let refresh: () async -> Void
    @State private var pending: QuitRequest?
    @State private var waiting = false
    @State private var failed = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        Button {
            if let request = QuitRequest(bundleID: bundleID, path: path) {
                pending = request
            } else {
                update(nil)
            }
        } label: {
            if waiting {
                ProgressView().controlSize(.small)

            } else if compact {
                Text("In Use…")
            } else {
                Text("Quit…")
            }
        }
        .disabled(waiting)
        .help(Text("Quit the app and review again"))
        .accessibilityIdentifier("owner.quit." + (bundleID ?? path ?? ""))
        .workspaceSheet(item: $pending) { request in
            WorkspaceDecision(
                title: Text("Quit \(request.name)?"),
                message: Text(
                    "Save your work first. Clenvra will ask the app to quit, then refresh the review. Nothing will be deleted."
                ),
                symbol: "power", icon: request.icon, identifier: "owner.quit", actionTitle: Text("Quit")
            ) { update(request) }
        }
        .workspaceSheet(isPresented: $failed) {
            WorkspaceDecision(
                title: Text("App still open"),
                message: Text("Finish saving your work and quit the app, then check again."),
                symbol: "power", informational: true, actionTitle: Text("Check Again")
            ) { update(nil) }
        }
        .onDisappear { task?.cancel() }
    }

    private func update(_ request: QuitRequest?) {
        guard !waiting else { return }
        waiting = true
        task = Task {
            defer { waiting = false }
            if let request {
                for app in request.instances where !app.isTerminated { _ = app.terminate() }
                for _ in 0..<40 {
                    guard !Task.isCancelled else { return }
                    if request.instances.allSatisfy(\.isTerminated) { break }
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            guard !Task.isCancelled else { return }
            if let request, request.instances.contains(where: { !$0.isTerminated }) {
                failed = true
                return
            }
            await refresh()
        }
    }
}
