import ClenvraKit
import SwiftUI

struct ConfirmUninstallSheet: View {
    let app: InstalledApp
    let items: [OwnedItem]
    let bytes: Int64
    let confirm: (DeletionMode) -> Void

    var body: some View {
        DeleteReviewSheet(
            title: Text("Delete selected items?"), count: items.count + 1, bytes: bytes,
            ownerIDs: Set([app.bundleIdentifier].compactMap { $0 })
        ) {
            DeleteReviewRow(title: Text(verbatim: app.name)) {
                AppIcon(path: app.id, size: 28)
            } details: {
                PathText(path: app.id)
                ForEach(items) { item in
                    HStack {
                        PathText(path: item.path)
                        Spacer()
                        SizeText(bytes: item.reclaimableSize)
                    }
                }
            }
        } options: {
        } confirm: {
            confirm($0)
        }
    }
}

/// Which apps were removed, which were kept and why, and the way to the backups.
struct BatchUninstallResultSheet: View {
    let result: AppsSession.BatchUninstallResult
    /// Uninstall deleted the apps for good; otherwise they were moved to the Trash.
    var isPermanent = false
    let showBackups: () -> Void

    @Environment(\.dismiss) private var dismiss

    private struct Line: Identifiable {
        let id: Int
        let name: String
        let reason: AppsSession.SkipReason?
    }

    private var lines: [Line] {
        let removed = result.removed.map { (name: $0, reason: AppsSession.SkipReason?.none) }
        let skipped = result.skipped.map { (name: $0.name, reason: Optional($0.reason)) }
        return (removed + skipped).enumerated().map {
            Line(id: $0.offset, name: $0.element.name, reason: $0.element.reason)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isPermanent {
                WorkspaceSheetHeading(title: Text("Uninstalled \(result.removed.count) apps"), symbol: "app.badge")
            } else {
                WorkspaceSheetHeading(title: Text("Removed \(result.removed.count) apps"), symbol: "app.badge")
            }
            if result.summary.removedPermanentlyCount > 0 {
                Text(
                    "\(result.summary.removedPermanentlyCount) items were deleted for good, freeing about \(result.summary.permanentlyRemovedBytes.formatted(.byteCount(style: .file)))."
                )
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            if result.summary.movedToTrashCount > 0 {
                Text(
                    "About \(result.summary.trashedBytes.formatted(.byteCount(style: .file))) is now in the Trash. Empty the Trash to free that space; until then you can put items back."
                )
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            if !result.backups.isEmpty {
                Text("\(result.backups.count) backups were made.")
            }
            if !result.receiptsKept.isEmpty {
                Text(
                    "The app is gone, but these installer records stay (no helper or no password): \(result.receiptsKept.joined(separator: ", "))"
                )
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            List(lines) { line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: line.reason == nil ? "checkmark.circle.fill" : "minus.circle")
                        .foregroundStyle(line.reason == nil ? .green : .secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: line.name)
                        if let reason = line.reason {
                            Text(reason.explanation)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else if isPermanent {
                            Text("Deleted for good")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Moved to the Trash")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }.workspaceScrolling(.native)
                .frame(minHeight: 120, maxHeight: 220)
                .accessibilityIdentifier("review.results")
            if !result.summary.problems.isEmpty {
                Text("\(result.summary.problems.count) items were skipped")
                    .font(.headline)
                List(result.summary.problems, id: \.path) { problem in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(problem.reason.explanation)
                        PathText(path: problem.path)
                    }
                }.workspaceScrolling(.native)
                    .frame(minHeight: 80, maxHeight: 160)
            }
            HStack {
                Button(action: showBackups) {
                    Text("Show Backups")
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("Done")
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 500)
    }
}

extension AppsSession.SkipReason {
    /// Plain-language reason an app was kept.
    var explanation: LocalizedStringResource {
        switch self {
        case .running: "Kept: it is open. Quit it and try again."
        case .protected: "Kept: it is part of macOS or Clenvra, or a security or management tool."
        case .changed: "Kept: it changed or moved after you checked it."
        case .backupFailed(let reason): "Kept: its backup failed (\(reason))."
        case .homebrewFailed(let reason): "Kept: Homebrew could not remove it (\(reason))."
        }
    }
}

/// Confirmation before uninstalling apps completely: lists, per app, everything that will be deleted for good and
/// how (Homebrew apps through `brew`), what stays and why, with "Back up first" on by default.
struct ConfirmCompleteUninstallSheet: View {
    let session: AppsSession
    let apps: [InstalledApp]
    let backupFolder: URL
    /// Called with the backup scope (`nil` = no backup) and the plans shown, so nothing else is touched.
    var defaultsOnly = false
    let confirm: (AppBackup.Scope?, [AppsSession.UninstallPlan], DeletionMode) -> Void

    @State private var plans: [AppsSession.UninstallPlan]?
    @State private var backsUp = true
    @State private var scope = AppBackup.Scope.wholeApp

    private var removable: [AppsSession.UninstallPlan] { (plans ?? []).filter { $0.skip == nil } }
    private var bytes: Int64 { removable.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        DeleteReviewSheet(
            title: defaultsOnly ? Text("Delete selected items?") : Text("Uninstall \(apps.count) apps completely?"),
            count: removable.reduce(0) { $0 + 1 + $1.items.count }, bytes: bytes,
            identifier: defaultsOnly ? "applications.batch" : "applications.uninstall", enabled: !removable.isEmpty,
            ownerIDs: Set(removable.compactMap { $0.app.bundleIdentifier })
        ) {
            if let plans {
                ForEach(plans) { plan in
                    if plan.id != plans.first?.id { Divider() }
                    DeleteReviewRow(title: Text(verbatim: plan.app.name), bytes: plan.skip == nil ? plan.bytes : nil) {
                        AppIcon(path: plan.id, size: 28)
                    } details: {
                        planRows(plan)
                    }
                    if let skip = plan.skip {
                        HStack {
                            Text(skip.explanation).font(.callout).foregroundStyle(.secondary)
                            Spacer()
                            if skip == .running {
                                QuitForReview(bundleID: plan.app.bundleIdentifier, path: plan.app.id) {
                                    let refreshed = await session.uninstallPlans(
                                        for: [plan.app], defaultsOnly: defaultsOnly)
                                    if let value = refreshed.first,
                                        let index = plans.firstIndex(where: { $0.id == plan.id })
                                    {
                                        self.plans?[index] = value
                                    }
                                    await session.refreshAvailability()
                                }
                            }
                        }.padding(.bottom, 8)
                    }
                }
            } else {
                ProgressView("Finding everything the apps installed…").padding()
            }
        } options: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Toggle("Back up first", isOn: $backsUp)
                        .accessibilityIdentifier(
                            defaultsOnly ? "applications.batch.backup" : "applications.uninstall.backup")
                    if backsUp && !defaultsOnly {
                        Picker("Back up", selection: $scope) {
                            Text("Whole app").tag(AppBackup.Scope.wholeApp)
                            Text("Settings only").tag(AppBackup.Scope.settingsOnly)
                        }.labelsHidden().pickerStyle(.segmented)
                    }
                }
                if backsUp {
                    PathText(path: backupFolder.path(percentEncoded: false)).font(.callout).foregroundStyle(.secondary)
                }
                if !defaultsOnly && removable.contains(where: { $0.source.uninstallLine != nil }) {
                    Text("Only permanent deletion runs uninstall commands or removes installer records.").font(.callout)
                }
            }
        } confirm: { mode in
            confirm(backsUp ? scope : nil, plans ?? [], mode)
        }
        .task { plans = await session.uninstallPlans(for: apps, defaultsOnly: defaultsOnly) }
    }

    @ViewBuilder private func planRows(_ plan: AppsSession.UninstallPlan) -> some View {
        if plan.skip != nil {
            PathText(path: plan.app.id)
        } else {
            if !defaultsOnly, let line = plan.source.uninstallLine {
                Label {
                    Text(line)
                } icon: {
                    Image(systemName: "terminal")
                }
                .font(.callout)
            }
            HStack {
                PathText(path: plan.app.id)
                Spacer()
                if let bundle = plan.bundle { SizeText(bytes: bundle.reclaimableSize) }
            }
            ForEach(plan.items) { item in
                HStack {
                    PathText(path: item.path)
                    if session.needsHelper(item) {
                        Image(systemName: "lock")
                            .foregroundStyle(.secondary)
                            .help(Text("Needs your administrator password"))
                    }
                    Spacer()
                    SizeText(bytes: item.reclaimableSize)
                }
            }
            if !plan.kept.isEmpty {
                Text("\(plan.kept.count) items stay: they are shared with another app, protected, or need the helper.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

extension InstallSource {
    /// How Uninstall removes an app installed this way, when it is more than deleting files.
    var uninstallLine: LocalizedStringResource? {
        switch self {
        case .homebrewCask(let token): "Homebrew cask \(token): removed with “brew uninstall --cask --zap” first."
        case .homebrewFormula(let name): "Homebrew formula \(name): removed with “brew uninstall” first."
        case .appStore: "From the App Store. You can download it again from your purchases."
        case .package(let ids):
            "Installed by a package (\(ids.joined(separator: ", "))). Its installer record is removed too; macOS asks for an administrator’s password."
        case .direct: nil
        }
    }
}

/// Confirmation before running `brew uninstall`, which bypasses the Trash.
struct ConfirmHomebrewSheet: View {
    let appName: String
    let command: Command
    let confirm: () -> Void

    var body: some View {
        DeleteReviewSheet(
            title: Text("Uninstall \(appName) with Homebrew?"), count: 1, allowsTrash: false,
            permanentTitle: "Run Command"
        ) {
            DeleteReviewRow(title: Text(verbatim: appName)) {
                PopoverRow.icon("terminal")
            } details: {
                CommandText(command: command)
            }
        } options: {
            Text("Homebrew removes the app permanently. It does not go to the Trash and can't be put back.").font(
                .callout)
        } confirm: { _ in
            confirm()
        }
    }
}

struct HomebrewResultSheet: View {
    let result: CommandResult
    let output: [String]

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if result.terminationReason == .exited && result.exitStatus == 0 {
                WorkspaceSheetHeading(title: Text("Homebrew removed the app"), symbol: "checkmark.circle")
            } else {
                WorkspaceSheetHeading(
                    title: Text("Homebrew could not remove the app"), symbol: "exclamationmark.triangle")
                Text("Nothing else was changed. The output below explains what went wrong.")
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                Text(verbatim: output.joined(separator: "\n"))
                    .font(.callout.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .environment(\.layoutDirection, .leftToRight)
            }.workspaceScrolling()
                .frame(minHeight: 120, maxHeight: 260)
                .accessibilityIdentifier("review.results")
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("Done")
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}

/// Shown when an uninstall was not started because the app became unavailable after review.
struct NotUninstalledSheet: View {
    var body: some View {
        WorkspaceDecision(
            title: Text("Nothing was removed"),
            message: Text("The app is open, or it changed after you reviewed it. Quit it and try again."),
            symbol: "exclamationmark.triangle", informational: true, actionTitle: Text("Done")
        ) {}
    }
}
