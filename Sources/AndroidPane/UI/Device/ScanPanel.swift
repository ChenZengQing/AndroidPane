import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Shows a QR code picture to apps in Android through the virtual back camera. The Mac's own camera is not involved.
struct ScanPanel: View {
    @Environment(AppState.self) private var app
    let session: DeviceSession
    @State private var isDropTarget = false
    @State private var needsScreenPermission = false

    private var camera: CameraFeed { session.camera }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                well
                VStack(spacing: 8) {
                    Button(action: chooseImage) {
                        Label("选择图片…", systemImage: "photo").frame(maxWidth: .infinity)
                    }
                    Button(action: capture) {
                        Label("截取屏幕上的二维码", systemImage: "camera.viewfinder").frame(maxWidth: .infinity)
                    }
                }
                .controlSize(.large)
                .disabled(camera.isWorking)
                result
            }
            .padding(16)
        }
        .alert("需要“屏幕录制”权限", isPresented: $needsScreenPermission) {
            Button("打开系统设置") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("在“隐私与安全性”里允许 AndroidPane 录制屏幕，然后重新打开 AndroidPane。没有这个权限，截图里看不到其他窗口。")
        }
    }

    private var well: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(.quaternary.opacity(0.5))
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay {
                if let image = camera.image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.medium)
                        .aspectRatio(contentMode: .fit)
                        .padding(14)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "qrcode")
                            .font(.system(size: 36, weight: .light))
                        Text("把二维码图片拖到这里")
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isDropTarget ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isDropTarget ? 3 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if camera.image != nil {
                    Button("移除图片", systemImage: "xmark.circle.fill") {
                        Task { await session.clearCamera() }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .font(.title3)
                    .padding(8)
                    .help("移除图片")
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                return show(url)
            } isTargeted: {
                isDropTarget = $0
            }
    }

    @ViewBuilder
    private var result: some View {
        if camera.isWorking {
            HStack {
                ProgressView().controlSize(.small)
                Text("正在处理图片…").foregroundStyle(.secondary)
            }
        } else if let problem = camera.problem {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .textSelection(.enabled)
        } else if camera.image != nil {
            VStack(alignment: .leading, spacing: 12) {
                if let payload = camera.payload {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("二维码内容").font(.headline)
                        Text(payload)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(5)
                    }
                    if let url = URL(string: payload), ["http", "https"].contains(url.scheme?.lowercased()) {
                        Button("在 Android 中打开链接") { Task { await session.openLinkInAndroid(url) } }
                            .disabled(session.phase != .ready)
                    }
                } else {
                    Label("没有在图片里认出二维码。换一张更清晰的，或只截取二维码部分。", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                Divider()
                switch camera.outcome {
                case .needsRestart:
                    Text("图片已存好。重新启动设备后，相机就会看到它。")
                        .foregroundStyle(.secondary)
                    Button("重新启动设备") { app.restart(session.id) }
                        .disabled(!session.phase.isActive)
                default:
                    Text("现在在 Android 里打开 App 的扫一扫，相机看到的就是这张图片。如果扫码界面已经开着，请关掉再打开。")
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("选好图片后，Android 里的相机会看到它，用来代替对着二维码拍摄。不会使用 Mac 的摄像头。")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = "使用"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = show(url)
    }

    private func show(_ url: URL) -> Bool {
        guard let image = CGImage.load(from: url) else { return false }
        Task { await session.showInCamera(image) }
        return true
    }

    private func capture() {
        guard SystemScreenCapture.isPermitted || SystemScreenCapture.requestPermission() else {
            needsScreenPermission = true
            return
        }
        Task { await session.captureForCamera() }
    }
}
