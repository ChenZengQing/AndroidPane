import Foundation

struct EmulatorLaunchOptions {
    var avdName: String
    var ports: PortLease
    var performance: PerformanceConfig
    var cameraArgument: String
    var eraseData: Bool
}

final class EmulatorLauncher: @unchecked Sendable {
    private(set) var process: Process?
    let logURL: URL
    private let options: EmulatorLaunchOptions
    /// Called when the emulator exits on its own. Passes `true` for a clean exit (status 0).
    var onExit: (@Sendable (Bool) -> Void)?

    init(options: EmulatorLaunchOptions) {
        self.options = options
        logURL = AppPaths.emulatorLog(options.avdName)
    }

    var isRunning: Bool { process?.isRunning == true }

    func start() throws {
        try AppPaths.ensureDirectories()
        FileManager.default.createFile(atPath: logURL.path, contents: Data(), attributes: nil)
        let logHandle = try FileHandle(forWritingTo: logURL)

        var arguments = [
            "-avd", options.avdName,
            "-port", "\(options.ports.console)",
            "-no-window",
            "-no-audio",
            "-no-boot-anim",
            "-no-metrics",
            "-camera-back", options.cameraArgument,
            "-camera-front", "none",
            "-netdelay", "none",
            "-netspeed", "full",
            "-grpc", "\(options.ports.grpc)",
            "-grpc-use-token",
            "-snapshot", "default_boot",
            "-memory", "\(options.performance.memoryMB)",
            "-cores", "\(options.performance.cores)",
            "-vsync-rate", "\(options.performance.frameRate)",
            "-gpu", options.performance.graphics.emulatorArgument
        ]
        if options.eraseData {
            arguments.append("-wipe-data")
        }

        var environment = ProcessInfo.processInfo.environment
        environment["ANDROID_SDK_ROOT"] = AppPaths.sdkRoot.path
        environment["ANDROID_HOME"] = AppPaths.sdkRoot.path
        environment["ANDROID_AVD_HOME"] = AppPaths.avdHome.path

        try Self.recordLaunchCamera(avdName: options.avdName, cameraArgument: options.cameraArgument)
        if !HostInfo.hardwareVirtualizationAvailable {
            arguments += ["-accel", "off", "-feature", "-HVF"]
            environment["ANDROID_I_WANT_MY_TCG"] = "yes"
        }

        let process = Process()
        process.executableURL = AppPaths.emulator
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = logHandle
        process.standardError = logHandle
        process.standardInput = FileHandle.nullDevice
        process.terminationHandler = { [weak self] process in
            let cleanly = process.terminationReason == .exit && process.terminationStatus == 0
            self?.onExit?(cleanly)
        }
        try process.run()
        self.process = process
    }

    func waitUntilExit(timeout: TimeInterval) async -> Bool {
        guard let process else { return true }
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return !process.isRunning
    }

    func terminate() {
        process?.terminate()
    }

    func kill() {
        guard let process, process.isRunning else { return }
        Darwin.kill(process.processIdentifier, SIGKILL)
    }

    func logTail(lines: Int = 12) -> String {
        let text = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
        return text.split(whereSeparator: \.isNewline).suffix(lines).joined(separator: "\n")
    }

    /// Keep the AVD camera setting equal to the camera the emulator is started with, so a saved snapshot can load.
    private static func recordLaunchCamera(avdName: String, cameraArgument: String) throws {
        let directory = AppPaths.avdDirectory(avdName)
        let configURL = directory.appendingPathComponent("config.ini")
        guard FileManager.default.fileExists(atPath: configURL.path) else { return }
        var config = INIFile(contentsOf: configURL)
        config["hw.camera.back"] = cameraArgument
        config["hw.camera.front"] = "none"
        try config.write(to: configURL)
        // boot.prop is applied by qemu-props, which prefixes the name with vendor. and SELinux rejects it.
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("boot.prop"))
    }
}
