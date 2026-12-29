import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Browse the device's shared storage, send files to it, and export files from it.
struct FilePanel: View {
    let session: DeviceSession

    private struct Place: Hashable {
        let title: String
        let path: String
        let systemImage: String
    }

    private static let root = "/sdcard"
    private static let places = [
        Place(title: "下载", path: "/sdcard/Download", systemImage: "arrow.down.circle"),
        Place(title: "相机", path: "/sdcard/DCIM", systemImage: "photo.on.rectangle"),
        Place(title: "图片", path: "/sdcard/Pictures", systemImage: "photo"),
        Place(title: "影片", path: "/sdcard/Movies", systemImage: "film"),
        Place(title: "音乐", path: "/sdcard/Music", systemImage: "music.note"),
        Place(title: "文稿", path: "/sdcard/Documents", systemImage: "doc"),
        Place(title: "全部文件", path: root, systemImage: "internaldrive")
    ]

    private struct Request: Hashable {
        let folder: String
        let revision: Int
        let isReady: Bool
    }

    @State private var folder = DeviceSession.downloadsFolder
    @State private var files: [RemoteFile] = []
    @State private var selection: Set<RemoteFile.ID> = []
    @State private var problem: String?
    @State private var isLoading = false
    @State private var reloads = 0
    @State private var isDropTarget = false

    private var isReady: Bool { session.phase == .ready }
    private var selectedFiles: [RemoteFile] { files.filter { selection.contains($0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            list
            Divider()
            footer
        }
        .task(id: Request(folder: folder, revision: session.remoteFilesRevision + reloads, isReady: isReady)) {
            await load()
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button("上一级", systemImage: "chevron.up") { open((folder as NSString).deletingLastPathComponent) }
                .labelStyle(.iconOnly)
                .disabled(folder == Self.root)
                .help("上一级文件夹")
            Menu {
                ForEach(Self.places, id: \.self) { place in
                    Button(place.title, systemImage: place.systemImage) { open(place.path) }
                }
            } label: {
                Text(folderTitle).lineLimit(1)
            }
            .menuStyle(.button)
            .frame(maxWidth: .infinity)
            Button("刷新", systemImage: "arrow.clockwise") { reloads += 1 }
                .labelStyle(.iconOnly)
                .disabled(isLoading)
                .help("刷新")
        }
        .buttonStyle(.bordered)
        .disabled(!isReady)
        .padding(12)
    }

    private var list: some View {
        List(files, selection: $selection) { file in
            RemoteFileRow(file: file)
        }
        .listStyle(.inset)
        .contextMenu(forSelectionType: RemoteFile.ID.self) { ids in
            Button("导出到 Mac…") { export(files.filter { ids.contains($0.id) }) }
                .disabled(ids.isEmpty)
        } primaryAction: { ids in
            guard let file = files.first(where: { ids.contains($0.id) }) else { return }
            if file.isDirectory { open(file.path) } else { export([file]) }
        }
        .overlay {
            if !isReady {
                ContentUnavailableView("Android 还没准备好", systemImage: "hourglass", description: Text("启动完成后就能浏览文件。"))
            } else if let problem {
                ContentUnavailableView("无法打开文件夹", systemImage: "folder", description: Text(problem))
            } else if isLoading && files.isEmpty {
                ProgressView()
            } else if files.isEmpty {
                ContentUnavailableView("这里没有文件", systemImage: "folder", description: Text("把文件拖到这里，或点“发送文件”。"))
            }
        }
        .overlay {
            if isDropTarget && isReady {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(.tint, lineWidth: 3)
                    .padding(3)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard isReady else { return false }
            session.receiveFiles(urls, folder: folder)
            return true
        } isTargeted: {
            isDropTarget = $0
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button { send() } label: {
                    Text("发送文件…").frame(maxWidth: .infinity)
                }
                .disabled(!isReady)
                Button { export(selectedFiles) } label: {
                    Text(selection.count > 1 ? "导出 \(selection.count) 项…" : "导出…").frame(maxWidth: .infinity)
                }
                .disabled(selection.isEmpty || !isReady)
            }
            .controlSize(.large)
            if !session.transfers.isEmpty {
                HStack {
                    Text("最近传输").font(.headline)
                    Spacer()
                    Button("清除") { session.clearFinishedTransfers() }
                        .buttonStyle(.borderless)
                }
                ForEach(session.transfers.suffix(4).reversed()) { TransferRow(item: $0) }
            }
        }
        .padding(12)
    }

    private var folderTitle: String {
        Self.places.first { $0.path == folder }?.title ?? (folder as NSString).lastPathComponent
    }

    private func open(_ path: String) {
        folder = path
        files = []
        selection = []
    }

    private func load() async {
        guard isReady else {
            files = []
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let listing = try await session.listFiles(in: folder)
            files = listing
            selection.formIntersection(listing.map(\.id))
            problem = nil
        } catch {
            if Task.isCancelled { return }
            files = []
            problem = error.localizedDescription
        }
    }

    private func send() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.prompt = "发送"
        panel.message = "选择要传到 Android 的文件。APK 会直接安装。"
        guard panel.runModal() == .OK else { return }
        session.receiveFiles(panel.urls, folder: folder)
    }

    private func export(_ files: [RemoteFile]) {
        guard !files.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.prompt = "导出"
        panel.message = "选择存放位置。"
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        session.export(files, to: directory)
    }
}

private struct RemoteFileRow: View {
    let file: RemoteFile

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(for: type))
                .resizable()
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .help(file.name)
    }

    private var type: UTType {
        file.isDirectory ? .folder : UTType(filenameExtension: (file.name as NSString).pathExtension) ?? .data
    }

    private var detail: String {
        let date = file.modified.formatted(date: .abbreviated, time: .shortened)
        return file.isDirectory ? date : "\(ByteText.size(file.size))，\(date)"
    }
}
