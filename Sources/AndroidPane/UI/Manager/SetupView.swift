import AppKit
import SwiftUI

/// First launch: choose a system, accept the licence, then watch the download.
struct SetupView: View {
    @Environment(AppState.self) private var app
    @State private var image = SystemImage.standard
    @State private var showsLicense = false

    var body: some View {
        VStack(spacing: 28) {
            VStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 88, height: 88)
                    .accessibilityHidden(true)
                Text("在 Mac 上运行 Android")
                    .font(.largeTitle.weight(.semibold))
            }
            content
                .frame(maxWidth: 560)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showsLicense) { LicenseSheet(includesPlay: image.hasPlayStore) }
    }

    @ViewBuilder
    private var content: some View {
        switch app.setup {
        case .installing(let progress):
            VStack(spacing: 14) {
                ProgressReadout(progress: progress)
                Text("共分两步：先安装模拟器引擎，再下载所选系统镜像。完成后会自动创建第一台设备，以后无需重复下载。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("取消") { app.cancelSetup() }
            }
        case .failed(let message):
            VStack(spacing: 16) {
                ScrollView {
                    Text(message)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 180)
                Button("重试") { app.retrySetup() }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
            }
        default:
            consent
        }
    }

    private var consent: some View {
        VStack(spacing: 20) {
            HStack(spacing: 12) {
                ForEach([SystemImage.standard, .standardWithPlay]) { choice in
                    ImageChoiceCard(image: choice, state: .notInstalled, isSelected: image == choice) {
                        image = choice
                    }
                }
            }
            Text("AndroidPane 会从 Google 下载模拟器和你选的系统，共约 \(ByteText.size(image.downloadBytes + 610_000_000))。继续即表示你接受 Android SDK 许可\(image.hasPlayStore ? "和 Google Play 镜像的附加条款" : "")。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("查看许可说明…") { showsLicense = true }
                Button("同意并下载") { app.acceptAndInstall(image) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
    }
}

private struct LicenseSheet: View {
    @Environment(\.dismiss) private var dismiss
    let includesPlay: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("许可说明").font(.title2.weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(LicenseText.androidSDKSummary)
                    if includesPlay { Text(LicenseText.playSummary) }
                    Link("阅读完整的 Android SDK 许可", destination: LicenseText.sdkTermsURL)
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("好") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520, height: 440)
    }
}
