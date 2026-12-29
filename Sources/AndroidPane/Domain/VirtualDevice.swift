import Foundation

/// One Android device the user owns. Persisted in `devices.json`; the emulator's own files live in its AVD folder.
struct VirtualDevice: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    /// Folder and lookup name used by the emulator. Never changes after creation.
    var avdName: String
    var imageID: SystemImage.ID
    var hardware: HardwareConfig
    var performance: PerformanceConfig
    var createdAt = Date()
    var lastUsedAt: Date?
    /// Set when the app quits with this device running, so the next launch can bring it back.
    var resumeOnLaunch = false
    /// The next start erases user data. Needed because storage size is fixed when the disk is created.
    var eraseOnNextStart = false

    var image: SystemImage? { SystemImage.catalog.first { $0.id == imageID } }

    static func newAVDName(for id: UUID) -> String {
        "Device_" + id.uuidString.prefix(8)
    }
}

/// Screen geometry and AVD metadata. These are ordinary emulator settings: Android itself still reports the emulator's model.
struct HardwareConfig: Codable, Hashable, Sendable {
    var profileID: HardwareProfile.ID
    var brand: String
    var model: String
    var width: Int
    var height: Int
    var dpi: Int

    static let widthRange = 320...3840
    static let heightRange = 320...3840
    static let dpiRange = 120...640

    init(profile: HardwareProfile) {
        profileID = profile.id
        brand = profile.brand
        model = profile.name
        width = profile.width
        height = profile.height
        dpi = profile.dpi
    }

    var isCustom: Bool { profileID == HardwareProfile.customID }
    var aspectRatio: Double { Double(width) / Double(max(height, 1)) }
    var resolutionText: String { "\(width) × \(height)" }

    var problem: String? {
        if !Self.widthRange.contains(width) || !Self.heightRange.contains(height) {
            return "分辨率的宽和高需在 320 到 3840 之间。"
        }
        if !Self.dpiRange.contains(dpi) {
            return "DPI 需在 120 到 640 之间。"
        }
        return nil
    }
}

struct HardwareProfile: Identifiable, Hashable, Sendable {
    /// Matches the ids of `avdmanager list device`, apart from `customID`.
    let id: String
    let brand: String
    let name: String
    let width: Int
    let height: Int
    let dpi: Int

    static let customID = "custom"
    static let google = "Google"
    static let generic = "通用"

    static let all: [HardwareProfile] = [
        .init(id: "pixel_10_pro", brand: google, name: "Pixel 10 Pro", width: 1280, height: 2856, dpi: 480),
        .init(id: "pixel_10", brand: google, name: "Pixel 10", width: 1080, height: 2424, dpi: 420),
        .init(id: "pixel_9_pro_xl", brand: google, name: "Pixel 9 Pro XL", width: 1344, height: 2992, dpi: 480),
        .init(id: "pixel_9", brand: google, name: "Pixel 9", width: 1080, height: 2424, dpi: 420),
        .init(id: "pixel_8", brand: google, name: "Pixel 8", width: 1080, height: 2400, dpi: 420),
        .init(id: "pixel_7", brand: google, name: "Pixel 7", width: 1080, height: 2400, dpi: 420),
        .init(id: "pixel_6", brand: google, name: "Pixel 6", width: 1080, height: 2400, dpi: 420),
        .init(id: "pixel_tablet", brand: google, name: "Pixel Tablet", width: 2560, height: 1600, dpi: 320),
        .init(id: "medium_phone", brand: generic, name: "标准手机", width: 1080, height: 2400, dpi: 420),
        .init(id: "small_phone", brand: generic, name: "小屏手机", width: 720, height: 1280, dpi: 320),
        .init(id: "medium_tablet", brand: generic, name: "平板", width: 2560, height: 1600, dpi: 320)
    ]

    static let brands = [google, generic]
    static let standard = all.first { $0.id == "pixel_6" }!

    static func find(_ id: String) -> HardwareProfile? { all.first { $0.id == id } }

    /// Custom geometry still needs a base definition when the AVD is created.
    static func avdmanagerID(for id: String) -> String {
        find(id)?.id ?? "medium_phone"
    }
}

enum GraphicsMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic, hardware, software

    var id: Self { self }

    var title: String {
        switch self {
        case .automatic: "自动"
        case .hardware: "硬件加速"
        case .software: "软件渲染"
        }
    }

    var explanation: String {
        switch self {
        case .automatic: "推荐。能用 Mac 的 GPU 时就用它。"
        case .hardware: "始终使用 Mac 的 GPU，画面最流畅。"
        case .software: "用 CPU 绘制，较慢。仅在画面异常时使用。"
        }
    }

    var emulatorArgument: String {
        switch self {
        case .automatic: HostInfo.hardwareVirtualizationAvailable ? "host" : "swiftshader_indirect"
        case .hardware: "host"
        case .software: "swiftshader_indirect"
        }
    }
}

struct PerformanceConfig: Codable, Hashable, Sendable {
    var cores: Int
    var memoryMB: Int
    var storageGB: Int
    var frameRate: Int
    var graphics: GraphicsMode

    static let storageOptions = [8, 16, 32, 64, 128]

    static var coreRange: ClosedRange<Int> {
        1...max(2, min(8, HostInfo.coreCount))
    }

    static var memoryOptions: [Int] {
        let ceiling = max(2048, HostInfo.physicalMemoryMB / 2)
        return [1536, 2048, 3072, 4096, 6144, 8192, 12288, 16384].filter { $0 <= ceiling }
    }

    /// The emulator documents rates above the Mac's own display as undefined behaviour.
    static func frameRateOptions(displayMaximum: Int) -> [Int] {
        [30, 60, 90, 120].filter { $0 <= max(60, displayMaximum) }
    }
}

enum PerformancePreset: String, CaseIterable, Identifiable {
    case efficient, balanced, fast

    var id: Self { self }

    var title: String {
        switch self {
        case .efficient: "省资源"
        case .balanced: "均衡"
        case .fast: "高性能"
        }
    }

    func apply(to config: inout PerformanceConfig) {
        let memory: Int
        switch self {
        case .efficient:
            config.cores = 2
            memory = 2048
            config.frameRate = 30
        case .balanced:
            config.cores = HostInfo.recommendedCores
            memory = HostInfo.recommendedGuestRAMMB
            config.frameRate = 60
        case .fast:
            config.cores = max(HostInfo.recommendedCores, min(8, HostInfo.coreCount / 2))
            memory = 8192
            config.frameRate = 60
        }
        config.memoryMB = PerformanceConfig.memoryOptions.last { $0 <= memory } ?? PerformanceConfig.memoryOptions[0]
        config.graphics = .automatic
    }

    static func matching(_ config: PerformanceConfig) -> PerformancePreset? {
        // Balanced comes first so it wins on small Macs, where the presets can coincide.
        [balanced, efficient, fast].first {
            var candidate = config
            $0.apply(to: &candidate)
            return candidate == config
        }
    }

    static func defaultConfig() -> PerformanceConfig {
        var config = PerformanceConfig(cores: 2, memoryMB: 2048, storageGB: 16, frameRate: 60, graphics: .automatic)
        balanced.apply(to: &config)
        return config
    }
}

/// What the create and settings forms edit. Nothing reaches disk until it is saved.
struct DeviceDraft: Equatable {
    var name: String
    var imageID: SystemImage.ID
    var hardware: HardwareConfig
    var performance: PerformanceConfig

    init(name: String, imageID: SystemImage.ID) {
        self.name = name
        self.imageID = imageID
        hardware = HardwareConfig(profile: .standard)
        performance = PerformancePreset.defaultConfig()
    }

    init(_ device: VirtualDevice) {
        name = device.name
        imageID = device.imageID
        hardware = device.hardware
        performance = device.performance
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var problem: String? {
        if trimmedName.isEmpty { return "请填写设备名称。" }
        return hardware.problem
    }
}
