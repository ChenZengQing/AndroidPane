import Foundation

enum AppPaths {
    static let appSupportName = "AndroidPane"
    /// The single device made by version 0.1.
    static let legacyAVDName = "AndroidPane"
    static let cmdlineToolsURL = URL(string: "https://dl.google.com/android/repository/commandlinetools-mac_arm64_latest.zip")!
    static let temurinJREURL = URL(string: "https://api.adoptium.net/v3/binary/latest/21/ga/mac/aarch64/jre/hotspot/normal/eclipse")!

    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent(appSupportName, isDirectory: true)
    }

    static var sdkRoot: URL { root.appendingPathComponent("sdk", isDirectory: true) }
    static var avdHome: URL { root.appendingPathComponent("avd", isDirectory: true) }
    static var jreHome: URL { root.appendingPathComponent("jre", isDirectory: true) }
    static var downloads: URL { root.appendingPathComponent("downloads", isDirectory: true) }
    static var logs: URL { root.appendingPathComponent("logs", isDirectory: true) }
    static var stateFile: URL { root.appendingPathComponent("state.json") }

    static var cmdlineToolsBin: URL {
        sdkRoot.appendingPathComponent("cmdline-tools/latest/bin", isDirectory: true)
    }

    static var androidCLI: URL { cmdlineToolsBin.appendingPathComponent("android") }
    static var sdkManager: URL { cmdlineToolsBin.appendingPathComponent("sdkmanager") }
    static var sdkCacheDir: URL { sdkRoot.appendingPathComponent(".sdk", isDirectory: true) }
    static var avdManager: URL { cmdlineToolsBin.appendingPathComponent("avdmanager") }
    static var emulator: URL { sdkRoot.appendingPathComponent("emulator/emulator") }
    static var adb: URL { sdkRoot.appendingPathComponent("platform-tools/adb") }
    static var devicesFile: URL { root.appendingPathComponent("devices.json") }

    static func avdDirectory(_ avdName: String) -> URL {
        avdHome.appendingPathComponent("\(avdName).avd", isDirectory: true)
    }

    static func avdPointer(_ avdName: String) -> URL {
        avdHome.appendingPathComponent("\(avdName).ini")
    }

    static func emulatorLog(_ avdName: String) -> URL {
        logs.appendingPathComponent("\(avdName).log")
    }

    static var toolEnvironment: [String: String] {
        [
            "ANDROID_SDK_ROOT": sdkRoot.path,
            "ANDROID_HOME": sdkRoot.path,
            "ANDROID_AVD_HOME": avdHome.path
        ]
    }

    static var licensesDir: URL { sdkRoot.appendingPathComponent("licenses", isDirectory: true) }

    static func ensureDirectories() throws {
        let fm = FileManager.default
        for url in [root, sdkRoot, avdHome, downloads, logs] {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}

struct InstallState: Codable {
    var licensesAccepted: Bool = false
    var setupCompleted: Bool = false
    var lastLaunchedAt: Date?
    // Optional so that files written before this existed still decode.
    var playLicenseAccepted: Bool?
}

enum InstallStateStore {
    static func load() -> InstallState {
        guard let data = try? Data(contentsOf: AppPaths.stateFile),
              let state = try? JSONDecoder().decode(InstallState.self, from: data) else {
            return InstallState()
        }
        return state
    }

    static func save(_ state: InstallState) {
        try? AppPaths.ensureDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(state) {
            try? data.write(to: AppPaths.stateFile, options: .atomic)
        }
    }
}
