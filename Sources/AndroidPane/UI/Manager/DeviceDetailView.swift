import SwiftUI

struct DeviceDetailView: View {
    @Environment(AppState.self) private var app
    let device: VirtualDevice
    let edit: () -> Void
    let delete: () -> Void
    @State private var confirmsClearSnapshot = false
    @State private var confirmsResetData = false

    private var phase: DevicePhase { app.phase(of: device.id) }
    private var isProvisioned: Bool {
        app.provisioning[device.id] == nil && app.provisioningFailures[device.id] == nil
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 36) {
                preview
                    .frame(minWidth: 160, idealWidth: 200, maxWidth: 320)
                details
                    .frame(minWidth: 300, idealWidth: 340, maxWidth: 480)
            }
            details
                .frame(maxWidth: 520)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle(device.name)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("设置", systemImage: "slider.horizontal.3", action: edit)
                    .disabled(app.provisioning[device.id] != nil)
                    .help("设备设置")
                Button("克隆", systemImage: "plus.square.on.square") { app.clone(device.id) }
                    .disabled(phase.isActive || !isProvisioned)
                    .help(phase.isActive ? "停止设备后才能克隆" : "克隆这台设备")
                Button("删除", systemImage: "trash", action: delete)
                    .help("删除这台设备")
            }
        }
    }

    // MARK: - Preview

    private var preview: some View {
        Group {
            if let session = liveSession {
                MetalScreenView(renderer: session.renderer, framesPerSecond: 15)
                    .aspectRatio(session.frameSize.width / max(session.frameSize.height, 1), contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(.primary.opacity(0.15))
                    }
            } else {
                DeviceSilhouette(device: device, still: DeviceSession.still(for: device), cornerRadius: 18)
                    .opacity(0.85)
            }
        }
        .frame(maxHeight: 520, alignment: .top)
        .onTapGesture(count: 2, perform: openOrStart)
    }

    private var liveSession: DeviceSession? {
        guard phase.isActive, let session = app.session(for: device.id), session.hasFrame else { return nil }
        return session
    }

    private func openOrStart() {
        if phase.isActive {
            app.windowRequest = device.id
        } else {
            app.start(device.id)
        }
    }

    // MARK: - Details

    private var details: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text(device.name)
                    .font(.largeTitle.weight(.semibold))
                    .lineLimit(2)
                StatusLabel(status: DeviceStatus(device, in: app))
                    .foregroundStyle(.secondary)
            }
            action
            specifications
        }
        .confirmationDialog("清理“\(device.name)”的快照？", isPresented: $confirmsClearSnapshot) {
            Button("清理快照") { app.clearSnapshot(device.id) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会保留设备里所有 App 和文件，只删除开机快照以释放空间。下次启动会改为冷启动（约十几秒）。")
        }
        .confirmationDialog("重置“\(device.name)”的数据？", isPresented: $confirmsResetData) {
            Button("重置数据", role: .destructive) { app.resetData(device.id) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会清空这台设备里所有已安装的 App、文件和设置，并立即释放占用的 Mac 空间，无法恢复。")
        }
    }

    @ViewBuilder
    private var action: some View {
        if let progress = app.provisioning[device.id] {
            ProgressReadout(progress: progress)
        } else if let failure = app.provisioningFailures[device.id] {
            VStack(alignment: .leading, spacing: 10) {
                Text(failure)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(8)
                Button("重新创建") { app.retryProvisioning(device.id) }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
            }
        } else if app.images[device.imageID]?.isInstalled != true {
            missingImage
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    if phase.isActive {
                        Button("打开窗口", systemImage: "macwindow") { app.windowRequest = device.id }
                            .buttonStyle(.borderedProminent)
                        Button("停止", systemImage: "stop.fill") { app.stop(device.id) }
                            .disabled(phase == .stopping)
                    } else {
                        Button("启动", systemImage: "play.fill") { app.start(device.id) }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .controlSize(.large)
                if case .failed(let message) = phase {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(8)
                }
                if device.eraseOnNextStart {
                    Label("下次启动会重置设备数据。", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    @ViewBuilder
    private var missingImage: some View {
        if let image = device.image {
            if case .installing(let progress) = app.images[image.id] {
                VStack(alignment: .leading, spacing: 10) {
                    ProgressReadout(progress: progress)
                    Button("取消下载") { app.cancelInstall(image) }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("这台设备需要 \(image.fullTitle) 系统镜像，但它不在这台 Mac 上。")
                        .foregroundStyle(.secondary)
                    Button("下载镜像") { app.install(image) }
                        .controlSize(.large)
                        .buttonStyle(.borderedProminent)
                        .disabled(app.images[image.id]?.isBusy == true)
                }
            }
        }
    }

    private var specifications: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 9) {
            specification("系统", device.image?.fullTitle ?? device.imageID)
            specification("机型", "\(device.hardware.brand) \(device.hardware.model)")
            specification("屏幕", "\(device.hardware.resolutionText)，\(device.hardware.dpi) DPI")
            Divider().gridCellUnsizedAxes(.horizontal)
            specification("处理器", "\(device.performance.cores) 核")
            specification("内存", ByteText.memory(device.performance.memoryMB))
            storageRow
            specification("帧率上限", "\(device.performance.frameRate) FPS")
            specification("图形", device.performance.graphics.title)
        }
    }

    private var storageText: String {
        let capacity = "\(device.performance.storageGB) GB"
        guard let used = app.diskUsage[device.id] else { return capacity }
        return "\(capacity)，占用 Mac \(ByteText.size(used))"
    }

    private var storageRow: some View {
        GridRow {
            Text("储存")
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Text(storageText)
                    .textSelection(.enabled)
                if isProvisioned {
                    storageMenu
                }
            }
        }
    }

    private var storageMenu: some View {
        let snapshotBytes = app.snapshotUsage[device.id] ?? 0
        let canClearSnapshot = !phase.isActive && snapshotBytes > 0
        let clearTitle = snapshotBytes > 0
            ? "清理快照（\(ByteText.size(snapshotBytes))）…"
            : "清理快照"
        return Menu {
            Button(clearTitle) { confirmsClearSnapshot = true }
                .disabled(!canClearSnapshot)
            Divider()
            Button("重置数据…", role: .destructive) { confirmsResetData = true }
                .disabled(phase.isActive)
            if phase.isActive {
                Divider()
                Text("停止设备后可操作")
            }
        } label: {
            Text("管理")
                .font(.callout)
                .foregroundStyle(.tint)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("清理快照或重置数据")
    }

    private func specification(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name)
                .foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
        }
    }
}
