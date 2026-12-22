import SwiftUI

@main
struct SpaceApp: App {
    var body: some Scene {
        Window("Clenvra Space", id: "main") {
            SpaceView()
        }
        .defaultSize(width: 1060, height: 720)
        .commands {
            CommandGroup(replacing: .help) {
                PolicyButton()
            }
        }
        Window("privacy", id: "privacy") {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label("privacy", systemImage: "hand.raised.fill").font(.largeTitle.bold())
                    Text("policyScope")
                    Text("policyData")
                    Text("policyStorage")
                    Text("policyControl")
                }.padding(32)
            }.frame(minWidth: 440, minHeight: 400)
        }.defaultSize(width: 520, height: 440)
    }
}

struct PolicyButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("privacy") { openWindow(id: "privacy") }
    }
}

struct SpaceView: View {
    @State var model = SpaceModel()
    private let colors: [Color] = [.indigo, .teal, .blue, .purple, .orange, .pink, .green, .cyan]
    private var folderName: String { model.folder?.lastPathComponent ?? "" }

    private func displayPath(_ path: String) -> String {
        guard let root = model.snapshot?.root, root != "/" else { return path }
        if path == root { return folderName }
        guard path.hasPrefix(root + "/") else { return path }
        return folderName + path.dropFirst(root.count)
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if let snapshot = model.snapshot {
                HStack(spacing: 20) {
                    Image(systemName: "folder.fill").font(.largeTitle).foregroundStyle(.blue).accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text(verbatim: folderName).accessibilityIdentifier("scanRoot").font(.title2.bold()).lineLimit(1)
                            .truncationMode(.middle)
                        if let total = snapshot.aggregate(at: snapshot.root) {
                            HStack {
                                Text(total.allocated, format: .byteCount(style: .file)).bold()
                                Text("onDisk")
                                Divider().frame(height: 12)
                                Text(total.fileCount, format: .number)
                                Text("files")
                            }.foregroundStyle(.primary)
                        }
                    }
                    Spacer()
                    Picker("section", selection: $model.page) {
                        Text("map").tag(SpaceModel.Page.map)
                        Text("largest").tag(SpaceModel.Page.largest)
                        Text("duplicates").tag(SpaceModel.Page.duplicates)
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }.padding(20)
                Divider()
                if !snapshot.skipped.isEmpty || !snapshot.isComplete {
                    warning(snapshot.skipped.count)
                }
                switch model.page {
                case .map: map(snapshot)
                case .largest: largest(snapshot)
                case .duplicates: duplicates
                }
            } else if model.busy {
                ProgressView {
                    HStack {
                        Text("scanning")
                        Text(model.progress, format: .number)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                welcome
            }
            Divider()
            HStack {
                Image(systemName: "lock.fill").accessibilityHidden(true)
                Text("readOnly")
                Spacer()
                PolicyButton().buttonStyle(.link)
            }.font(.body.weight(.semibold)).foregroundStyle(.primary).padding(.horizontal, 20).padding(
                .vertical, 12)
        }
        .frame(minWidth: 830, minHeight: 560)
        .background(.background)
        .toolbar {
            if model.folder != nil {
                Button("choose", systemImage: "folder.badge.plus", action: model.choose)
                    .keyboardShortcut("o")
                if model.busy {
                    Button("stop", systemImage: "stop.fill") {
                        if model.snapshot == nil { model.close() } else { model.stop() }
                    }
                } else if let folder = model.folder {
                    Button("refresh", systemImage: "arrow.clockwise") { model.open(folder) }
                        .keyboardShortcut("r")
                    if model.snapshot != nil {
                        Button("remember", systemImage: "bookmark") { model.remember(folder) }
                    }
                    if model.saved != nil {
                        Button("forget", systemImage: "bookmark.slash") { model.saved = nil }
                    }
                    Button("close", systemImage: "xmark.circle", action: model.close)
                }
            }
        }
        .onChange(of: model.page) { model.query = "" }
        .onDisappear { model.close() }
        .alert("error", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("ok") { model.problem = nil }
        } message: {
            Text(LocalizedStringKey(model.problem ?? ""))
        }
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 104, height: 104).accessibilityHidden(
                true)
            Text("welcome").font(.largeTitle.bold())
            Text("intro").font(.title3.weight(.medium)).foregroundStyle(.primary).multilineTextAlignment(.center).frame(
                maxWidth: 420)
            Button(action: model.choose) { Label("choose", systemImage: "folder") }
                .controlSize(.large).buttonStyle(.borderedProminent).keyboardShortcut("o")
            if model.saved != nil {
                HStack {
                    Button("reopen", action: model.reopen)
                    Button("forget") { model.saved = nil }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func warning(_ skipped: Int) -> some View {
        HStack {
            Label("skipped", systemImage: "exclamationmark.triangle")
            Text(skipped, format: .number)
            Spacer()
        }.padding(10).background(.orange.opacity(0.12))
    }

    private func matches(_ text: String) -> Bool {
        model.query.isEmpty || text.localizedStandardContains(model.query)
    }

    private var search: some View {
        @Bindable var model = model
        return HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.primary).accessibilityHidden(true)
            TextField("filter", text: $model.query).textFieldStyle(.plain).accessibilityLabel("filter")
            if !model.query.isEmpty {
                Button("clear", systemImage: "xmark.circle.fill") { model.query = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
            }
        }.padding(12)
    }

    private func map(_ snapshot: StorageSnapshot) -> some View {
        let rows = model.rows.filter { matches($0.name) }
        return VStack(spacing: 0) {
            HStack {
                Button("back", systemImage: "chevron.backward") {
                    model.navigate((model.path as NSString).deletingLastPathComponent)
                }.disabled(model.path == snapshot.root)
                Text(verbatim: displayPath(model.path)).lineLimit(1).truncationMode(.head).foregroundStyle(
                    Color.primary)
                Spacer()
                reveal(model.path)
            }.padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("breakdown").font(.headline)
                    if rows.first?.bytes ?? 0 > 0 {
                        tiles(Array(rows.prefix(20)))
                        Text("mapNote").font(.caption).foregroundStyle(Color.primary)
                    } else {
                        Label("noFolders", systemImage: "folder").font(.headline).frame(
                            maxWidth: .infinity, maxHeight: .infinity)
                    }
                }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                VStack(spacing: 0) {
                    search
                    Divider()
                    List(rows) { row in
                        Button {
                            model.navigate(row.id)
                        } label: {
                            HStack {
                                Image(systemName: "folder.fill").foregroundStyle(.blue).accessibilityHidden(true)
                                Text(verbatim: row.name).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(row.bytes, format: .byteCount(style: .file)).monospacedDigit()
                                Image(systemName: "chevron.forward").foregroundStyle(.tertiary).accessibilityHidden(
                                    true)
                            }.padding(.vertical, 6).contentShape(Rectangle())
                        }.buttonStyle(.plain).contextMenu { reveal(row.id) }
                    }.listStyle(.inset).accessibilityLabel("breakdown")
                }.frame(minWidth: 300, idealWidth: 350, maxWidth: 410)
            }
        }
    }

    private func tiles(_ rows: [FolderRow]) -> some View {
        GeometryReader { proxy in
            let frames = TreemapLayout.squarify(sizes: rows.map(\.bytes), in: CGRect(origin: .zero, size: proxy.size))
            ZStack(alignment: .topLeading) {
                ForEach(rows.indices, id: \.self) { i in
                    let rect = frames[i].insetBy(dx: 2, dy: 2)
                    let row = rows[i]
                    if rect.width > 4 && rect.height > 4 {
                        Button {
                            model.navigate(row.id)
                        } label: {
                            RoundedRectangle(cornerRadius: 9)
                                .fill(colors[i % colors.count].opacity(0.24))
                                .overlay(alignment: .topLeading) {
                                    if rect.width > 74 && rect.height > 48 {
                                        VStack(alignment: .leading) {
                                            Text(verbatim: row.name).font(.headline).lineLimit(1)
                                            Text(row.bytes, format: .byteCount(style: .file)).font(.callout)
                                        }.padding(10)
                                    }
                                }
                        }.buttonStyle(.plain).accessibilityLabel(Text(verbatim: row.name))
                            .frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
                    }
                }
            }.frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }

    private func reveal(_ path: String) -> some View {
        Button("finder", systemImage: "magnifyingglass") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
        }
    }

    private func file(_ path: String, size: Int64, date: Date) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "doc").font(.title2).foregroundStyle(Color.primary).accessibilityHidden(
                true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: (path as NSString).lastPathComponent).fontWeight(.medium).lineLimit(1)
                Text(verbatim: displayPath((path as NSString).deletingLastPathComponent)).font(.caption)
                    .foregroundStyle(Color.primary).lineLimit(1).truncationMode(.head)
            }
            Spacer()
            Text(date, style: .date).foregroundStyle(Color.primary)
            Text(size, format: .byteCount(style: .file)).monospacedDigit().frame(width: 104, alignment: .trailing)
            reveal(path)
        }.padding(.vertical, 7)
    }

    private func largest(_ snapshot: StorageSnapshot) -> some View {
        let files = snapshot.largeFiles.filter { matches(displayPath($0.path)) }
        return VStack(spacing: 0) {
            HStack {
                search
                Text("limit").foregroundStyle(Color.primary).fixedSize()
            }.padding(.horizontal)
            Divider()
            List(files, id: \.path) { item in
                file(item.path, size: item.size.allocated, date: item.modificationDate)
            }.accessibilityLabel("largest").overlay { if files.isEmpty { ContentUnavailableView.search } }
        }
    }

    @ViewBuilder private var duplicates: some View {
        if model.busy {
            ProgressView("comparing").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let result = model.comparison {
            let groups = result.groups.filter { group in group.files.contains { matches(displayPath($0.path)) } }
            HStack {
                search
                Button("compare", action: model.findDuplicates)
            }.padding(.horizontal)
            if !result.skipped.isEmpty || !result.isComplete { warning(result.skipped.count) }
            List {
                ForEach(groups) { group in
                    HStack {
                        Text(group.files.count, format: .number)
                        Text("copies")
                        Divider().frame(height: 12)
                        Text(group.size, format: .byteCount(style: .file))
                        Text("each")
                    }.font(.headline).padding(.vertical, 6)
                    ForEach(group.files, id: \.path) { item in
                        file(item.path, size: item.size, date: item.modificationDate)
                    }
                }
            }.accessibilityLabel("duplicates").overlay {
                if groups.isEmpty { ContentUnavailableView("noMatches", systemImage: "doc.on.doc") }
            }
        } else {
            ContentUnavailableView {
                Label("duplicates", systemImage: "doc.on.doc")
            } description: {
                Text("compareNote")
            } actions: {
                Button("compare", action: model.findDuplicates).buttonStyle(.borderedProminent)
            }
        }
    }
}
