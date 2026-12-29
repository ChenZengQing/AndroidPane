import Foundation

struct JSONDeviceRepository: DeviceRepository {
    func load() throws -> [VirtualDevice] {
        guard FileManager.default.fileExists(atPath: AppPaths.devicesFile.path) else {
            return legacyDevice().map { [$0] } ?? []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([VirtualDevice].self, from: Data(contentsOf: AppPaths.devicesFile))
    }

    func save(_ devices: [VirtualDevice]) throws {
        try AppPaths.ensureDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(devices).write(to: AppPaths.devicesFile, options: .atomic)
    }

    /// Version 0.1 had one device and no list. Adopt it with its settings so its data and snapshot carry over.
    private func legacyDevice() -> VirtualDevice? {
        let name = AppPaths.legacyAVDName
        guard FileManager.default.fileExists(atPath: AppPaths.avdPointer(name).path) else { return nil }
        let config = INIFile(contentsOf: AppPaths.avdDirectory(name).appendingPathComponent("config.ini"))
        var performance = PerformancePreset.defaultConfig()
        performance.cores = config["hw.cpu.ncore"].flatMap(Int.init) ?? performance.cores
        performance.memoryMB = config["hw.ramSize"].flatMap(Int.init) ?? performance.memoryMB
        performance.storageGB = 6
        var device = VirtualDevice(
            name: "我的 Android",
            avdName: name,
            imageID: SystemImage.standard.id,
            hardware: HardwareConfig(profile: .standard),
            performance: performance
        )
        device.lastUsedAt = InstallStateStore.load().lastLaunchedAt
        device.resumeOnLaunch = true
        return device
    }
}

/// `key=value` files as the emulator writes them. Unknown lines and their order are kept.
struct INIFile {
    private var lines: [String]

    init(contentsOf url: URL) {
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        lines = text.split(whereSeparator: \.isNewline).map(String.init)
    }

    subscript(key: String) -> String? {
        get {
            lines.lazy.compactMap(Self.pair).first { $0.key == key }?.value
        }
        set {
            let index = lines.firstIndex { Self.pair($0)?.key == key }
            switch (index, newValue) {
            case (let index?, let value?): lines[index] = "\(key)=\(value)"
            case (let index?, nil): lines.remove(at: index)
            case (nil, let value?): lines.append("\(key)=\(value)")
            case (nil, nil): break
            }
        }
    }

    func write(to url: URL) throws {
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    private static func pair(_ line: String) -> (key: String, value: String)? {
        guard let equals = line.firstIndex(of: "=") else { return nil }
        return (
            line[..<equals].trimmingCharacters(in: .whitespaces),
            line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
        )
    }
}

struct AVDProvisioner: DeviceProvisioning {
    func exists(_ device: VirtualDevice) -> Bool {
        FileManager.default.fileExists(atPath: AppPaths.avdPointer(device.avdName).path)
    }

    func create(_ device: VirtualDevice) async throws {
        try AppPaths.ensureDirectories()
        let javaHome = try await JavaRuntime.resolveJavaHome { _, _ in }
        let result = try await ProcessRunner.runAsync(
            executable: AppPaths.avdManager,
            arguments: [
                "create", "avd",
                // Replaces what an interrupted attempt left behind. AVD names are unique, so nothing else can match.
                "--force",
                "--name", device.avdName,
                "--package", device.imageID,
                "--device", HardwareProfile.avdmanagerID(for: device.hardware.profileID)
            ],
            environment: SDKInstaller.environment(javaHome: javaHome),
            stdin: "no\n",
            timeout: 120
        )
        guard result.exitCode == 0,
              FileManager.default.fileExists(atPath: AppPaths.avdPointer(device.avdName).path) else {
            throw AppError.message("创建设备失败。\n\n\(result.combined)")
        }
        try applyConfiguration(of: device)
    }

    func applyConfiguration(of device: VirtualDevice) throws {
        let directory = AppPaths.avdDirectory(device.avdName)
        let url = directory.appendingPathComponent("config.ini")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw AppError.message("找不到“\(device.name)”的设备文件。它可能已被移动或删除。")
        }
        var config = INIFile(contentsOf: url)
        config["avd.ini.displayname"] = device.name
        config["hw.device.manufacturer"] = device.hardware.brand
        config["hw.device.name"] = device.hardware.isCustom ? device.hardware.model : device.hardware.profileID
        // Stale once the geometry differs from the stock definition.
        config["hw.device.hash2"] = nil
        config["hw.lcd.width"] = "\(device.hardware.width)"
        config["hw.lcd.height"] = "\(device.hardware.height)"
        config["hw.lcd.density"] = "\(device.hardware.dpi)"
        config["hw.lcd.vsync"] = "\(device.performance.frameRate)"
        config["hw.initialOrientation"] = device.hardware.width > device.hardware.height ? "landscape" : "portrait"
        config["skin.name"] = "\(device.hardware.width)x\(device.hardware.height)"
        config["skin.path"] = "_no_skin"
        config["showDeviceFrame"] = "no"
        config["hw.cpu.ncore"] = "\(device.performance.cores)"
        config["hw.ramSize"] = "\(device.performance.memoryMB)"
        config["disk.dataPartition.size"] = "\(device.performance.storageGB)G"
        config["hw.gpu.enabled"] = "yes"
        config["hw.gpu.mode"] = device.performance.graphics.emulatorArgument
        config["hw.keyboard"] = "yes"
        // The launcher feeds the back camera from this file. The saved snapshot records the same camera, so the next start can resume.
        config["hw.camera.back"] = "imagefile:\(ImageFileCamera.file(for: device).path)"
        config["hw.camera.front"] = "none"
        config["PlayStore.enabled"] = device.image?.hasPlayStore == true ? "yes" : "no"
        config["fastboot.forceColdBoot"] = "no"
        config["fastboot.forceFastBoot"] = "yes"
        try config.write(to: url)
        try "saveOnExit = true\n".write(
            to: directory.appendingPathComponent("quickbootChoice.ini"), atomically: true, encoding: .utf8
        )
    }

    func clone(_ source: VirtualDevice, to copy: VirtualDevice) async throws {
        let from = AppPaths.avdDirectory(source.avdName)
        let to = AppPaths.avdDirectory(copy.avdName)
        try await Task.detached {
            let fm = FileManager.default
            do {
                // APFS shares unchanged blocks, so this is quick and takes little space at first.
                try fm.copyItem(at: from, to: to)
                // Snapshots and locks name the original device and cannot be used by the copy.
                try? fm.removeItem(at: to.appendingPathComponent("snapshots"))
                try? fm.removeItem(at: to.appendingPathComponent("hardware-qemu.ini"))
                for file in try fm.contentsOfDirectory(atPath: to.path) where file.hasSuffix(".lock") {
                    try fm.removeItem(at: to.appendingPathComponent(file))
                }
                var pointer = INIFile(contentsOf: AppPaths.avdPointer(source.avdName))
                pointer["path"] = to.path
                pointer["path.rel"] = nil
                try pointer.write(to: AppPaths.avdPointer(copy.avdName))
            } catch {
                try? fm.removeItem(at: to)
                try? fm.removeItem(at: AppPaths.avdPointer(copy.avdName))
                throw error
            }
        }.value
        try applyConfiguration(of: copy)
    }

    func delete(_ device: VirtualDevice) async throws {
        try await Task.detached {
            let fm = FileManager.default
            for url in [
                AppPaths.avdDirectory(device.avdName),
                AppPaths.avdPointer(device.avdName),
                AppPaths.emulatorLog(device.avdName)
            ] where fm.fileExists(atPath: url.path) {
                try fm.removeItem(at: url)
            }
        }.value
    }

    func clearSnapshot(of device: VirtualDevice) async throws {
        try await Task.detached {
            let snapshots = AppPaths.avdDirectory(device.avdName).appendingPathComponent("snapshots")
            if FileManager.default.fileExists(atPath: snapshots.path) {
                try FileManager.default.removeItem(at: snapshots)
            }
        }.value
    }

    func resetData(of device: VirtualDevice) async throws {
        try await Task.detached {
            let fm = FileManager.default
            let dir = AppPaths.avdDirectory(device.avdName)
            let targets = [
                "snapshots",
                "userdata-qemu.img.qcow2",
                "cache.img.qcow2",
                "encryptionkey.img.qcow2",
                "last-screen.png"
            ]
            for name in targets {
                let url = dir.appendingPathComponent(name)
                if fm.fileExists(atPath: url.path) {
                    try fm.removeItem(at: url)
                }
            }
        }.value
    }

    func diskUsage(of device: VirtualDevice) async -> Int64? {
        await DiskUsage.measure(AppPaths.avdDirectory(device.avdName))
    }

    func snapshotUsage(of device: VirtualDevice) async -> Int64? {
        let snapshots = AppPaths.avdDirectory(device.avdName).appendingPathComponent("snapshots")
        guard FileManager.default.fileExists(atPath: snapshots.path) else { return 0 }
        return await DiskUsage.measure(snapshots)
    }
}

final class PortAllocator: PortAllocating, @unchecked Sendable {
    private let lock = NSLock()
    private var leased: Set<PortLease> = []

    func lease() throws -> PortLease {
        lock.lock()
        defer { lock.unlock() }
        let consoles = Set(leased.map(\.console))
        let grpcs = Set(leased.map(\.grpc))
        // adb only discovers emulators by itself on 5554 through 5585.
        let console = stride(from: UInt16(5554), through: 5584, by: 2).first {
            !consoles.contains($0) && PortPicker.isFree($0) && PortPicker.isFree($0 + 1)
        }
        let grpc = (UInt16(8554)..<8754).first { !grpcs.contains($0) && PortPicker.isFree($0) }
        guard let console, let grpc else {
            throw AppError.message("同时运行的设备太多了。请先停止一台再试。")
        }
        let lease = PortLease(console: console, grpc: grpc)
        leased.insert(lease)
        return lease
    }

    func release(_ lease: PortLease) {
        lock.lock()
        defer { lock.unlock() }
        leased.remove(lease)
    }
}
