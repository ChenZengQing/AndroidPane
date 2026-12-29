import AppKit
import SwiftUI

extension DevicePhase {
    var title: String {
        switch self {
        case .stopped: "已停止"
        case .starting: "正在启动"
        case .booting(let isSlow): isSlow ? "Android 启动较慢，仍在等待" : "Android 正在启动"
        case .ready: "正在运行"
        case .stopping: "正在保存并停止"
        case .failed: "无法启动"
        }
    }

    var tint: Color {
        switch self {
        case .stopped: .secondary
        case .starting, .booting, .stopping: .orange
        case .ready: .green
        case .failed: .red
        }
    }
}

/// What the library shows for a device, including the time before its files exist.
struct DeviceStatus {
    let title: String
    let tint: Color
    let isBusy: Bool

    @MainActor
    init(_ device: VirtualDevice, in app: AppState) {
        if let progress = app.provisioning[device.id] {
            title = progress.fraction.map { "\(progress.title) \(Int($0 * 100))%" } ?? progress.title
            tint = .orange
            isBusy = true
        } else if app.provisioningFailures[device.id] != nil {
            title = "创建未完成"
            tint = .red
            isBusy = false
        } else {
            let phase = app.phase(of: device.id)
            title = phase.title
            tint = phase.tint
            isBusy = phase.isActive && phase != .ready
        }
    }
}

struct StatusLabel: View {
    let status: DeviceStatus

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(status.tint)
                .frame(width: 7, height: 7)
            Text(status.title)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// A device drawn to its real proportions, showing its last screen when there is one.
struct DeviceSilhouette: View {
    let device: VirtualDevice
    var still: NSImage?
    var cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color(white: 0.11))
            .overlay {
                if let still {
                    Image(nsImage: still)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.primary.opacity(0.15))
            }
            .aspectRatio(device.hardware.aspectRatio, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

struct PlayBadge: View {
    var body: some View {
        Text("Google Play")
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.green.opacity(0.16), in: Capsule())
            .foregroundStyle(.green)
    }
}

/// A selectable card for choosing a system image.
struct ImageChoiceCard: View {
    let image: SystemImage
    let state: ImageState
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(image.title).font(.headline)
                    if image.hasPlayStore { PlayBadge() }
                    Spacer(minLength: 0)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                        .imageScale(.large)
                }
                Text(image.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
                Text(state.isInstalled ? "已下载" : "需下载约 \(ByteText.size(image.downloadBytes))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct ProgressReadout: View {
    let progress: SetupProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(progress.title)
                Spacer()
                if let fraction = progress.fraction {
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            ProgressView(value: progress.fraction)
                .progressViewStyle(.linear)
            if !progress.detail.isEmpty {
                Text(progress.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }
}

/// Reports when the window hosting this view closes. `onDisappear` also fires for reasons other than closing.
struct WindowCloseObserver: NSViewRepresentable {
    let onClose: () -> Void

    func makeNSView(context: Context) -> ObserverView { ObserverView() }

    func updateNSView(_ view: ObserverView, context: Context) { view.onClose = onClose }

    final class ObserverView: NSView {
        var onClose: (() -> Void)?
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = window.map { window in
                NotificationCenter.default.addObserver(
                    forName: NSWindow.willCloseNotification, object: window, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onClose?() }
                }
            }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}
