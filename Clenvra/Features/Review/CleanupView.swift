import ClenvraKit
import SwiftUI

/// System Junk: the rule review, plus a separate, deliberate entry for browser history and cookies.
struct CleanupView: View {
    let environment: AppEnvironment

    let openBrowserData: () -> Void

    var body: some View {
        RuleReviewView(
            section: .cleanup, session: environment.cleanupSession,
            introduction:
                "Find caches, logs, crash reports, old installers and other files that apps recreate. Nothing is removed until you review it.",
            exclude: environment.exclude
        ) {
            Divider()
            Button {
                openBrowserData()
            } label: {
                Text("Browser History & Cookies…")
            }
            .accessibilityIdentifier("cleanup.browserData")
        }
    }
}
