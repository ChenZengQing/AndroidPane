import Foundation

struct ADBFileTransfer: FileTransferring {
    func list(_ path: String, serial: String) async throws -> [RemoteFile] {
        try await waitForSharedStorage(serial: serial)
        // A freshly booted device has no Download folder until something is saved there.
        _ = try? await adb(["shell", "mkdir -p \(Self.quote(path))"], serial: serial, timeout: 120)
        let script = "find \(Self.quote(path + "/")) -mindepth 1 -maxdepth 1 -exec stat -L -c '%F|%s|%Y|%n' {} +"
        let result = try await adb(["shell", script], serial: serial, timeout: 180)
        let files = result.stdout.split(whereSeparator: \.isNewline).compactMap { Self.parse(String($0), parent: path) }
        // Unreadable entries make find exit non-zero even though the rest of the listing is good.
        if files.isEmpty && result.exitCode != 0 {
            throw AppError.message("无法打开这个文件夹。\n\(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return files.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func push(_ file: URL, to directory: String, serial: String) async throws {
        try await waitForSharedStorage(serial: serial)
        _ = try await adb(["shell", "mkdir -p \(Self.quote(directory))"], serial: serial, timeout: 120)
        let result = try await adb(["push", file.path, directory + "/"], serial: serial, timeout: 60 * 60)
        guard result.exitCode == 0 else {
            throw AppError.message("“\(file.lastPathComponent)”没有传过去。\n\(Self.lastLine(result.combined))")
        }
        // Makes photos and videos show up in gallery apps straight away.
        _ = try? await adb(
            ["shell", "content call --uri content://media --method scan_volume --arg external_primary"],
            serial: serial, timeout: 180
        )
    }

    func pull(_ file: RemoteFile, to directory: URL, serial: String) async throws -> URL {
        try await waitForSharedStorage(serial: serial)
        let destination = Self.unusedURL(for: file.name, in: directory)
        let result = try await adb(["pull", "-a", file.path, destination.path], serial: serial, timeout: 60 * 60)
        guard result.exitCode == 0 else {
            throw AppError.message("“\(file.name)”没有导出。\n\(Self.lastLine(result.combined))")
        }
        return destination
    }

    func installApp(_ apk: URL, serial: String) async throws {
        let result = try await adb(["install", "-r", "-t", apk.path], serial: serial, timeout: 10 * 60)
        if result.exitCode != 0 || result.combined.contains("Failure") {
            throw AppError.message(Self.explainInstallFailure(result.combined))
        }
    }

    func openLink(_ url: URL, serial: String) async throws {
        let command = "am start -a android.intent.action.VIEW -d \(Self.quote(url.absoluteString))"
        let result = try await adb(["shell", command], serial: serial, timeout: 60)
        if result.exitCode != 0 || result.combined.contains("Error") {
            throw AppError.message("Android 里没有能打开这个链接的 App。")
        }
    }

    /// `/sdcard` is the mount point. While the volume is unmounted, a push lands on the empty directory and disappears when storage mounts.
    private func waitForSharedStorage(serial: String) async throws {
        let deadline = Date().addingTimeInterval(30 * 60)
        while Date() < deadline {
            let result = try? await adb(["shell", "sm", "list-volumes"], serial: serial, timeout: 120)
            let mounted = result?.stdout.split(whereSeparator: \.isNewline).contains {
                $0.hasPrefix("emulated;0 mounted")
            } ?? false
            if mounted { return }
            try await Task.sleep(for: .seconds(4))
        }
        throw AppError.message("Android 的共享存储还没准备好。请稍后再打开文件传输。")
    }

    private func adb(_ arguments: [String], serial: String, timeout: TimeInterval) async throws -> ProcessResult {
        try await ProcessRunner.runAsync(
            executable: AppPaths.adb,
            arguments: ["-s", serial] + arguments,
            environment: AppPaths.toolEnvironment,
            timeout: timeout
        )
    }

    // MARK: - Helpers

    static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func parse(_ line: String, parent: String) -> RemoteFile? {
        let fields = line.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false)
        guard fields.count == 4, let size = Int64(fields[1]), let modified = TimeInterval(fields[2]) else { return nil }
        let name = (String(fields[3]) as NSString).lastPathComponent
        guard !name.hasPrefix(".") else { return nil }
        return RemoteFile(
            name: name,
            path: parent + "/" + name,
            isDirectory: fields[0] == "directory",
            size: size,
            modified: Date(timeIntervalSince1970: modified)
        )
    }

    static func unusedURL(for name: String, in directory: URL) -> URL {
        let original = directory.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: original.path) else { return original }
        let base = (name as NSString).deletingPathExtension
        let suffix = (name as NSString).pathExtension.isEmpty ? "" : "." + (name as NSString).pathExtension
        var number = 2
        while true {
            let candidate = directory.appendingPathComponent("\(base) \(number)\(suffix)")
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            number += 1
        }
    }

    static func explainInstallFailure(_ output: String) -> String {
        let reasons = [
            ("INSTALL_FAILED_NO_MATCHING_ABIS", "这个 APK 不支持 ARM64 处理器。"),
            ("INSTALL_FAILED_UPDATE_INCOMPATIBLE", "设备里已有签名不同的同名 App。请先在 Android 里卸载它。"),
            ("INSTALL_FAILED_VERSION_DOWNGRADE", "设备里已有更新的版本。请先在 Android 里卸载它。"),
            ("INSTALL_FAILED_INSUFFICIENT_STORAGE", "设备的储存空间不足。"),
            ("INSTALL_FAILED_OLDER_SDK", "这个 App 需要更新的 Android 版本。"),
            ("INSTALL_FAILED_DEPRECATED_SDK_VERSION", "这个 App 太旧，当前 Android 版本不再支持。"),
            ("INSTALL_FAILED_MISSING_SPLIT", "这只是拆分安装包的一部分，需要完整的 APK。"),
            ("INSTALL_PARSE_FAILED", "这个 APK 文件已损坏或不完整。")
        ]
        return reasons.first { output.contains($0.0) }?.1 ?? "安装失败。\n\(lastLine(output))"
    }

    private static func lastLine(_ output: String) -> String {
        output.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
    }
}
