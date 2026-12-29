import SwiftUI

struct ManagerWindow: View {
    @Environment(AppState.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var app = app
        Group {
            switch app.setup {
            case .checking:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .needsConsent, .installing, .failed:
                SetupView()
            case .ready:
                LibraryView()
            }
        }
        .frame(minWidth: 760, minHeight: 520)
        .onAppear { app.bootstrap() }
        .onChange(of: app.windowRequest, initial: true) { _, request in
            guard let request else { return }
            openWindow(id: WindowID.device, value: request)
            app.windowRequest = nil
        }
        .alert("操作没有完成", isPresented: Binding(
            get: { app.errorMessage != nil },
            set: { if !$0 { app.errorMessage = nil } }
        )) {
            Button("好") {}
        } message: {
            Text(app.errorMessage ?? "")
        }
    }
}

struct LibraryView: View {
    @Environment(AppState.self) private var app
    @State private var isCreating = false
    @State private var editing: VirtualDevice?
    @State private var deleting: VirtualDevice?

    var body: some View {
        @Bindable var app = app
        NavigationSplitView {
            List(selection: $app.selection) {
                Section("设备") {
                    ForEach(app.devices) { device in
                        DeviceRow(device: device)
                            .tag(SidebarItem.device(device.id))
                            .contextMenu { actions(for: device) }
                    }
                }
                Section("资源") {
                    Label("系统镜像", systemImage: "square.stack.3d.up")
                        .tag(SidebarItem.images)
                }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
            .toolbar {
                ToolbarItem {
                    Button("新建设备", systemImage: "plus") { isCreating = true }
                        .help("新建设备（⌘N）")
                }
            }
        } detail: {
            switch app.selection {
            case .device(let id):
                if let device = app.device(id) {
                    DeviceDetailView(device: device, edit: { editing = device }, delete: { deleting = device })
                        .id(id)
                }
            case .images:
                SystemImagesView()
            case nil:
                ContentUnavailableView {
                    Label("没有选择设备", systemImage: "smartphone")
                } actions: {
                    Button("新建设备…") { isCreating = true }
                }
            }
        }
        .focusedSceneValue(\.newDevice) { isCreating = true }
        .sheet(isPresented: $isCreating) { NewDeviceSheet() }
        .sheet(item: $editing) { DeviceSettingsSheet(device: $0) }
        .confirmationDialog(
            "要删除“\(deleting?.name ?? "")”吗？",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { device in
            Button("删除", role: .destructive) { app.delete(device.id) }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("设备里的 App 和文件会一起删除，无法恢复。")
        }
    }

    @ViewBuilder
    private func actions(for device: VirtualDevice) -> some View {
        let isActive = app.phase(of: device.id).isActive
        if isActive {
            Button("打开窗口") { app.windowRequest = device.id }
            Button("停止") { app.stop(device.id) }
        } else {
            Button("启动") { app.start(device.id) }
                .disabled(!app.canStart(device))
        }
        Divider()
        Button("设置…") { editing = device }
            .disabled(app.provisioning[device.id] != nil)
        Button("克隆") { app.clone(device.id) }
            .disabled(isActive || app.provisioning[device.id] != nil || app.provisioningFailures[device.id] != nil)
        Divider()
        Button("删除…", role: .destructive) { deleting = device }
    }
}

private struct DeviceRow: View {
    @Environment(AppState.self) private var app
    let device: VirtualDevice

    var body: some View {
        let status = DeviceStatus(device, in: app)
        HStack(spacing: 10) {
            DeviceSilhouette(device: device, still: DeviceSession.still(for: device), cornerRadius: 3)
                .frame(width: 24, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                    .lineLimit(1)
                StatusLabel(status: status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
