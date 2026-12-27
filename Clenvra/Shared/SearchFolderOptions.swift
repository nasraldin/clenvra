import AppKit
import ClenvraKit
import SwiftUI

/// Both searches use the same folder controls.
struct SearchFolderOptions: View {
    let roots: [String]
    let addRoot: (String) -> Void
    let removeRoot: (String) -> Void
    let isBusy: Bool
    let inPopover: Bool
    var minimumSize: Binding<Int64>?

    var body: some View {
        if inPopover {
            AppPopover(
                title: Text("Search Options"), identifier: minimumSize == nil ? "photos.options" : "duplicates.options"
            ) {
                controls
            }
        } else {
            controls
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Folders to Search").font(.headline)
                Spacer()
                addButton
            }
            let folders = VStack(spacing: 0) {
                if roots.isEmpty { emptyMessage.frame(minHeight: 44) }
                ForEach(roots, id: \.self) { root in
                    if root != roots.first { Divider().padding(.leading, PopoverRow.textInset) }
                    folder(root)
                }
            }
            // Keep the size picker and Add Folder available as the list grows.
            let visibleRows = minimumSize == nil ? 4 : 3
            Group {
                if roots.count > visibleRows {
                    ScrollView { folders.padding(.trailing, 8) }.workspaceScrolling()
                        .frame(height: CGFloat(visibleRows) * (rowHeight + 1))
                } else {
                    folders
                }
            }
            .popoverGroup(verticalInset: 3)
            if let minimumSize {
                sizePicker(minimumSize)
                    .pickerStyle(.menu)
                    .popoverGroup()
            }
            footer.font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .disabled(isBusy)
    }

    private var rowHeight: CGFloat { inPopover ? PopoverRow.height : 52 }

    private var footer: some View {
        Group {
            if minimumSize == nil {
                Text("Hidden files and the Photos library are not searched.")
            } else {
                Text("Hidden files, apps and photo libraries are not searched.")
            }
        }.foregroundStyle(.secondary)
    }

    private var emptyMessage: some View {
        Text("Add at least one folder to search.").foregroundStyle(.secondary)
    }

    private func folder(_ root: String) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: IconCache.shared.icon(forFile: root))
                .resizable().scaledToFit()
                .frame(width: PopoverRow.symbolWidth, height: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: URL(filePath: root).lastPathComponent)
                    .font(.headline).lineLimit(1).truncationMode(.middle)
                PathText(path: root).font(.callout).foregroundStyle(.secondary)
            }

            Spacer()
            Button {
                removeRoot(root)
            } label: {
                Label("Remove", systemImage: "minus.circle").labelStyle(.iconOnly)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help(Text("Remove"))
            .accessibilityValue(root)
        }.frame(minHeight: rowHeight)
    }

    private func sizePicker(_ size: Binding<Int64>) -> some View {
        Picker(selection: size) {
            ForEach(DuplicatesSession.minimumSizeChoices, id: \.self) { value in
                Text(value, format: .byteCount(style: .file)).tag(value)
            }
        } label: {
            Text("Ignore files smaller than")
        }
    }

    private var addButton: some View {
        Button(action: chooseFolders) { Label("Add Folder…", systemImage: "plus") }
    }

    private func chooseFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Add")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { addRoot(url.path(percentEncoded: false)) }
    }
}

/// Shared setup for both folder-based scans. Long folder lists scroll independently of the action.
struct FolderSearchStart<Options: View>: View {
    let section: AppSection
    let explanation: LocalizedStringResource
    let buttonTitle: LocalizedStringResource
    let canStart: Bool
    let start: () -> Void
    @ViewBuilder let options: () -> Options

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: WorkspaceLayout.gap) {
                HStack(spacing: 10) {
                    PopoverRow.icon(section.symbol)
                    Text(section.title).font(.title2.bold())
                }
                options()
                Divider()
                HStack(spacing: WorkspaceLayout.gap) {
                    Text(explanation).foregroundStyle(.secondary)
                    Spacer()
                    Button(action: start) { Text(buttonTitle) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canStart)
                }
            }
            .padding(WorkspaceLayout.inset)
            .frame(maxWidth: 680)
            .workspaceCard()
            .padding(WorkspaceLayout.inset)
            .frame(maxWidth: .infinity)
        }.workspaceScrolling()
    }
}
