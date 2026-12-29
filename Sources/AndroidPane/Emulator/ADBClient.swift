import Foundation

/// Boot, snapshot and settings commands for one running emulator.
struct ADBClient: Sendable {
    /// This Mac has no hardware virtualization, and boot takes long enough that 10 is still too small.
    private static let slowBootTimeoutMultiplier = "30"
    var serial: String

    /// Software emulation is slow enough that Android's watchdog restarts the system during boot.
    /// The emulator ignores `-prop ro.hw_timeout_multiplier`, and a userdebug image accepts the property through root adb.
    /// Returns false when this image does not allow root, which is the case for Google Play images.
    @discardableResult
    func applySlowBootTimeout() async -> Bool {
        guard !HostInfo.hardwareVirtualizationAvailable else { return true }
        // Software emulation can take several minutes before adbd answers.
        // A single adb root can also miss while the guest is still busy, so keep trying.
        let deadline = Date().addingTimeInterval(20 * 60)
        while Date() < deadline {
            if await property("ro.hw_timeout_multiplier") == Self.slowBootTimeoutMultiplier { return true }
            guard await waitUntilShellReady(timeout: 90) else { continue }

            _ = try? await run(["root"], timeout: 120)
            _ = try? await run(["wait-for-device"], timeout: 180)
            guard await waitUntilShellReady(timeout: 90) else { continue }
            let identity = try? await run(["shell", "id"], timeout: 120)
            guard identity?.stdout.contains("uid=0") == true else {
                try? await Task.sleep(for: .seconds(3))
                continue
            }

            _ = try? await run(["shell", "setprop", "ro.hw_timeout_multiplier", Self.slowBootTimeoutMultiplier], timeout: 120)
            guard await property("ro.hw_timeout_multiplier") == Self.slowBootTimeoutMultiplier else {
                try? await Task.sleep(for: .seconds(3))
                continue
            }

            // system_server reads the multiplier when it starts. If it is already running, restart the framework.
            let server = try? await run(["shell", "pidof", "system_server"], timeout: 120)
            if let pid = server?.stdout.trimmingCharacters(in: .whitespacesAndNewlines), !pid.isEmpty {
                _ = try? await run(["shell", "stop"], timeout: 120)
                _ = try? await run(["shell", "setprop", "sys.boot_completed", "0"], timeout: 120)
                _ = try? await run(["shell", "start"], timeout: 120)
            }
            return true
        }
        return false
    }

    /// Waits up to `timeout`, then throws `AppError.timeout`.
    func waitForBoot(timeout: TimeInterval) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let result = try? await run(["shell", "getprop", "sys.boot_completed"], timeout: 90)
            if result?.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "1" {
                return
            }
            try await Task.sleep(for: .milliseconds(800))
        }
        throw AppError.timeout("等待 Android 启动完成超时")
    }

    func saveQuickBootSnapshot() async {
        _ = try? await run(["emu", "avd", "snapshot", "save", "default_boot"], timeout: 180)
    }

    func pasteClipboard() async {
        _ = try? await run(["shell", "input", "keyevent", "279"], timeout: 10)
    }

    func copySelection() async {
        _ = try? await run(["shell", "input", "keyevent", "278"], timeout: 10)
    }

    func cutSelection() async {
        _ = try? await run(["shell", "input", "keyevent", "277"], timeout: 10)
    }

    func selectAll() async {
        // KEYCODE_CTRL_LEFT (113) + KEYCODE_A (29)
        _ = try? await run(["shell", "input", "keycombination", "113", "29"], timeout: 10)
    }

    func touchFingerprint(id: Int = 1) async {
        _ = try? await run(["emu", "finger", "touch", "\(id)"], timeout: 10)
    }

    func setLandscape(_ landscape: Bool) async {
        // Keep Android in free auto-rotation and move the physical sensor cleanly between 0° and 90°.
        let accel = landscape ? "-9.81:0:0" : "0:9.81:0"
        _ = try? await run(["shell", "settings put system accelerometer_rotation 1; wm user-rotation free"], timeout: 15)
        _ = try? await run(["emu", "sensor", "set", "acceleration", accel], timeout: 15)
    }

    /// Sets the name Android shows in Settings, and wakes the screen for good. A sleeping screen looks like a broken black window.
    func prepareForUse(name: String) async {
        // Recover cleanly if a previous snapshot was saved while upside-down (180°).
        if let sensor = try? await run(["emu", "sensor", "get", "acceleration"], timeout: 10),
           let y = Self.accelerationY(in: sensor.stdout), y < -5 {
            _ = try? await run(["emu", "sensor", "set", "acceleration", "0:9.81:0"], timeout: 10)
        }
        let commands = [
            "settings put global device_name \(ADBFileTransfer.quote(name))",
            "settings put system accelerometer_rotation 1",
            "wm user-rotation free",
            // Android 16 pixel_6 SystemUI overlay clips the top half of the status bar.
            "if [ \"$(getprop ro.build.version.sdk)\" -ge 36 ]; then cmd overlay disable com.android.systemui.emulation.pixel_6 >/dev/null 2>&1 || true; fi",
            "svc power stayon true",
            "input keyevent KEYCODE_WAKEUP",
            "wm dismiss-keyguard"
        ]
        _ = try? await run(["shell", commands.joined(separator: "; ")], timeout: 120)
    }

    private static func accelerationY(in output: String) -> Double? {
        guard let line = output.split(whereSeparator: \.isNewline).first(where: { $0.contains("acceleration") }),
              let eq = line.firstIndex(of: "=") else { return nil }
        let parts = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count >= 2 else { return nil }
        return Double(parts[1])
    }

    private func property(_ name: String) async -> String {
        let result = try? await run(["shell", "getprop", name], timeout: 120)
        return result?.stdout.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func waitUntilShellReady(timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let result = try? await run(["shell", "echo", "ready"], timeout: 90),
               result.stdout.contains("ready") {
                return true
            }
            try? await Task.sleep(for: .seconds(2))
        }
        return false
    }

    private func run(_ arguments: [String], timeout: TimeInterval) async throws -> ProcessResult {
        try await ProcessRunner.runAsync(
            executable: AppPaths.adb,
            arguments: ["-s", serial] + arguments,
            environment: AppPaths.toolEnvironment,
            timeout: timeout
        )
    }
}
