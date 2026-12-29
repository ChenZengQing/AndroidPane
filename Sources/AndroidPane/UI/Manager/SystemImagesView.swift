import SwiftUI

struct SystemImagesView: View {
    @Environment(AppState.self) private var app
    @State private var awaitingConsent: SystemImage?
    @State private var removing: SystemImage?

    var body: some View {
        Form {
            section("带 Google Play", images: SystemImage.catalog.filter(\.hasPlayStore))
            section("不带 Google Play", images: SystemImage.catalog.filter { !$0.hasPlayStore })
        }
        .formStyle(.grouped)
        .navigationTitle("系统镜像")
        .alert("Google Play 镜像的附加条款", isPresented: Binding(
            get: { awaitingConsent != nil }, set: { if !$0 { awaitingConsent = nil } }
        ), presenting: awaitingConsent) { image in
            Button("同意并下载") {
                app.acceptPlayLicense()
                app.install(image)
            }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text(LicenseText.playSummary)
        }
        .confirmationDialog(
            "要移除 \(removing?.fullTitle ?? "") 吗？",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { image in
            Button("移除", role: .destructive) { app.remove(image) }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("需要时可以重新下载。")
        }
    }

    private func section(_ title: String, images: [SystemImage]) -> some View {
        Section(title) {
            ForEach(images) { image in
                row(image)
            }
        }
    }

    @ViewBuilder
    private func row(_ image: SystemImage) -> some View {
        let state = app.images[image.id] ?? .notInstalled
        let users = app.devices(using: image).count
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(image.title).font(.headline)
                    Text(caption(image, state: state, users: users))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                control(image, state: state, users: users)
            }
            switch state {
            case .installing(let progress):
                ProgressReadout(progress: progress)
            case .failed(let message):
                ScrollView {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(maxHeight: 150)
                .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            default:
                EmptyView()
            }
        }
        .padding(.vertical, 4)
    }

    private func caption(_ image: SystemImage, state: ImageState, users: Int) -> String {
        switch state {
        case .installed(let bytes):
            let size = bytes.map { "占用 \(ByteText.size($0))" } ?? "已下载"
            return users == 0 ? "\(size)，没有设备在用" : "\(size)，\(users) 台设备在用"
        default:
            return "下载约 \(ByteText.size(image.downloadBytes))"
        }
    }

    @ViewBuilder
    private func control(_ image: SystemImage, state: ImageState, users: Int) -> some View {
        switch state {
        case .installed:
            Button("移除…") { removing = image }
                .disabled(users > 0)
                .help(users > 0 ? "先删除使用它的设备" : "从这台 Mac 移除")
        case .waiting:
            HStack(spacing: 8) {
                Text("排队中").foregroundStyle(.secondary)
                Button("取消") { app.cancelInstall(image) }
            }
        case .installing:
            Button("取消") { app.cancelInstall(image) }
        case .notInstalled, .failed:
            Button(state == .notInstalled ? "下载" : "重试") {
                if image.hasPlayStore && !app.playLicenseAccepted {
                    awaitingConsent = image
                } else {
                    app.install(image)
                }
            }
        }
    }
}
