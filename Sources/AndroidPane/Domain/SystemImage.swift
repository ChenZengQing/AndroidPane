import Foundation

/// An official ARM64 system image that `sdkmanager` can download.
struct SystemImage: Identifiable, Hashable, Sendable {
    enum Variant: String, Sendable {
        case aosp = "default"
        case googlePlay = "google_apis_playstore"
    }

    let apiLevel: Int
    let androidVersion: String
    let variant: Variant
    let downloadBytes: Int64

    /// The sdkmanager package path, which is also what devices store.
    var id: String { "system-images;android-\(apiLevel);\(variant.rawValue);arm64-v8a" }

    var hasPlayStore: Bool { variant == .googlePlay }
    var title: String { "Android \(androidVersion)" }
    var variantTitle: String { hasPlayStore ? "带 Google Play" : "不带 Google Play" }
    var fullTitle: String { hasPlayStore ? "\(title) · Google Play" : title }

    var summary: String {
        hasPlayStore
            ? "可登录 Google 账号，从 Play 商店安装 App。"
            : "纯净的 AOSP 系统，拖入 APK 即可安装。"
    }

    var directory: URL {
        AppPaths.sdkRoot.appendingPathComponent(id.replacingOccurrences(of: ";", with: "/"), isDirectory: true)
    }

    static let catalog: [SystemImage] = [
        .init(apiLevel: 36, androidVersion: "16", variant: .googlePlay, downloadBytes: 1_886_000_000),
        .init(apiLevel: 36, androidVersion: "16", variant: .aosp, downloadBytes: 810_000_000),
        .init(apiLevel: 35, androidVersion: "15", variant: .googlePlay, downloadBytes: 1_789_000_000),
        .init(apiLevel: 35, androidVersion: "15", variant: .aosp, downloadBytes: 769_000_000)
    ]

    static let standard = catalog.first { $0.apiLevel == 35 && $0.variant == .aosp }!
    static let standardWithPlay = catalog.first { $0.apiLevel == 35 && $0.variant == .googlePlay }!

    static func find(_ id: ID) -> SystemImage? { catalog.first { $0.id == id } }
}

struct SetupProgress: Equatable, Sendable {
    var title: String
    var detail: String
    var fraction: Double?
}

enum ImageState: Equatable {
    case notInstalled
    case waiting
    case installing(SetupProgress)
    case installed(bytes: Int64?)
    case failed(String)

    var isInstalled: Bool {
        if case .installed = self { true } else { false }
    }

    var isBusy: Bool {
        switch self {
        case .waiting, .installing: true
        default: false
        }
    }
}
