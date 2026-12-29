import AppKit
import SwiftUI

extension TransferItem {
    var statusText: String {
        switch (kind, state) {
        case (_, .waiting): "排队中"
        case (.installApp, .active): "正在安装"
        case (.send, .active): "正在传到 Android"
        case (.export, .active): "正在导出到 Mac"
        case (.screenshot, .active): "正在截屏"
        case (.fingerprint, .active): "正在验证指纹"
        case (.installApp, .done): "已安装"
        case (.send, .done): "已传到 Android"
        case (.export, .done): "已导出"
        case (.screenshot, .done): "已保存到桌面并复制"
        case (.fingerprint, .done): "已发送虚拟指纹"
        case (_, .failed(let message)): message
        }
    }
}

struct TransferRow: View {
    let item: TransferItem
    var dismiss: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            icon
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            Spacer(minLength: 0)
            if case .done(let url?) = item.state {
                Button("显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    .controlSize(.small)
                    .help("在访达中显示")
            }
            if let dismiss, item.isFinished {
                Button("关闭", systemImage: "xmark", action: dismiss)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        switch item.state {
        case .waiting, .active:
            ProgressView().controlSize(.small)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}

/// Brief feedback over the device screen. Successes leave by themselves; failures wait to be read.
struct TransferToasts: View {
    let session: DeviceSession

    var body: some View {
        VStack(spacing: 8) {
            ForEach(session.transfers.suffix(3)) { item in
                TransferRow(item: item) { session.dismissTransfer(item.id) }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .frame(maxWidth: 360)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: item.state) {
                        guard case .done = item.state else { return }
                        try? await Task.sleep(for: .seconds(5))
                        if !Task.isCancelled { session.dismissTransfer(item.id) }
                    }
            }
        }
        .animation(.easeOut(duration: 0.2), value: session.transfers)
    }
}
