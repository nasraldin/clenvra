import AppKit
import SwiftUI

@main
struct ClenvraApp: App {
    @State private var destination: WorkspaceDestination = .page(.overview)
    @State private var environment = AppEnvironment()
    @AppStorage(PermissionsGuideView.seenKey) private var hasSeenPermissionsGuide = false
    /// Also tracked per launch: a launch argument can override the stored value.
    @State private var dismissedPermissionsGuide = false

    var body: some Scene {
        WindowGroup(id: "main") {
            MainWindow(destination: $destination, environment: environment)
                // Room for the sidebar, a list and the details panel side by side.
                .frame(minWidth: 1000, minHeight: 560)
                .task { await environment.loadInstalledApps() }
                .task { await environment.prepareTools() }
                .task { await environment.refreshHelper() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    if !environment.helperAvailable && !environment.updatingHelper {
                        Task { await environment.refreshHelper() }
                    }
                }
                .task { environment.scheduler.start() }
                .workspaceSheet(
                    isPresented: Binding(
                        get: { !hasSeenPermissionsGuide && !dismissedPermissionsGuide },
                        set: { isShown in
                            if !isShown {
                                dismissedPermissionsGuide = true
                                hasSeenPermissionsGuide = true
                            }
                        })
                ) {
                    PermissionsGuideView(home: environment.home)
                }
                .preferredColorScheme(Self.forcedColorScheme)
                .onAppear(perform: Self.fitMainWindow)
        }
        .windowToolbarStyle(.expanded)
        .defaultSize(width: 1100, height: 720)
        // Keep enough room for the sidebar, a list and the details panel.
        .windowResizability(.contentMinSize)
        .commands {
            // View › Show/Hide Sidebar (⌃⌘S) and the toolbar items, as in every Mac app.
            WorkspaceSidebarCommands()
            ToolbarCommands()
            // Its own key: "Go" alone is also the Go language in Developer, which must not be translated.
            CommandMenu(Text("menu.go", comment: "Menu that switches between sections")) {
                ForEach(AppSection.Group.allCases.filter { !$0.pages.isEmpty }, id: \.self) { group in
                    Section {
                        ForEach(group.pages) { section in
                            Button {
                                destination = .page(section)
                            } label: {
                                Text(section.title)
                            }
                            .keyboardShortcut(section.shortcut.map { KeyboardShortcut($0, modifiers: .command) })
                        }
                    }
                }
            }
        }

        MenuBarExtra(
            isInserted: Binding(
                get: { environment.showsMenuBarExtra },
                // MenuBarExtra writes this back on every scene update, usually unchanged. Each write would count as an
                // observable change, re-run this body and trigger another write: an endless loop. Only real changes pass.
                set: { if environment.showsMenuBarExtra != $0 { environment.showsMenuBarExtra = $0 } })
        ) {
            MenuBarExtraView(environment: environment)
        } label: {
            Image(systemName: "sparkles")
                .accessibilityLabel(Text("Clenvra"))
        }

        Settings {
            SettingsView(environment: environment)
        }
    }

    /// Restoring a window from a larger display can leave both toolbar edges offscreen.
    private static func fitMainWindow() {
        #if DEBUG
            let centerForTests = UserDefaults.standard.bool(forKey: "ClenvraUITestMainDisplay")
        #else
            let centerForTests = false
        #endif
        DispatchQueue.main.async {
            for window in NSApp.windows where window.isVisible && window.canBecomeMain {
                guard let screen = centerForTests ? NSScreen.screens.first : window.screen else { continue }
                let area = screen.visibleFrame
                var frame = window.frame
                guard centerForTests || frame.width > area.width || frame.height > area.height else { continue }
                frame.size.width = min(frame.width, area.width)
                frame.size.height = min(frame.height, area.height)
                frame.origin = CGPoint(x: area.midX - frame.width / 2, y: area.midY - frame.height / 2)
                window.setFrame(frame, display: true)
            }
        }
    }

    /// UI tests pass `-ClenvraUITestAppearance light|dark` to run in either appearance whatever the Mac uses.
    /// Debug builds only; release builds always follow the system.
    private static var forcedColorScheme: ColorScheme? {
        #if DEBUG
            switch UserDefaults.standard.string(forKey: "ClenvraUITestAppearance") {
            case "light": .light
            case "dark": .dark
            default: nil
            }
        #else
            nil
        #endif
    }
}
