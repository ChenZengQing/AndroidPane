import Foundation

/// Downloads Google's tools and system images with `sdkmanager`.
struct SDKInstaller: SDKProviding {
    var toolsAreInstalled: Bool {
        let fm = FileManager.default
        return [AppPaths.sdkManager, AppPaths.avdManager, AppPaths.emulator, AppPaths.adb]
            .allSatisfy { fm.isExecutableFile(atPath: $0.path) }
    }

    func installTools(progress: @escaping ProgressHandler) async throws {
        try AppPaths.ensureDirectories()

        progress(SetupProgress(title: "安装模拟器引擎（1/2）", detail: "准备 Java 运行时（需要 Java 17 或更高版本）", fraction: 0))
        let javaHome = try await JavaRuntime.resolveJavaHome { detail, fraction in
            let javaDetail = detail.isEmpty ? "准备 Java 运行时" : "准备 Java 运行时 · \(detail)"
            progress(SetupProgress(title: "安装模拟器引擎（1/2）", detail: javaDetail, fraction: fraction.map { $0 * 0.1 }))
        }

        if !FileManager.default.isExecutableFile(atPath: AppPaths.sdkManager.path) {
            try await downloadCommandLineTools { fraction, detail in
                progress(SetupProgress(title: "安装模拟器引擎（1/2）", detail: "Android 命令行工具 · \(detail)", fraction: 0.1 + fraction * 0.25))
            }
        }

        try writeLicenses(["android-sdk-license", "android-sdk-preview-license"])

        try await installPackage("platform-tools", name: "platform-tools（adb）", expectedBytes: 20_000_000, javaHome: javaHome) { fraction, detail in
            progress(SetupProgress(title: "安装模拟器引擎（1/2）", detail: detail.isEmpty ? "platform-tools（adb）" : "platform-tools（adb） · \(detail)", fraction: 0.35 + fraction * 0.05))
        }
        try await installPackage("emulator", name: "Android Emulator", expectedBytes: 380_000_000, javaHome: javaHome) { fraction, detail in
            progress(SetupProgress(title: "安装模拟器引擎（1/2）", detail: detail.isEmpty ? "Android Emulator" : "Android Emulator · \(detail)", fraction: 0.4 + fraction * 0.6))
        }
        guard toolsAreInstalled else {
            throw AppError.missingTool("下载已结束，但没有找到模拟器程序。请重试。")
        }
    }

    func isInstalled(_ image: SystemImage) -> Bool {
        FileManager.default.fileExists(atPath: image.directory.appendingPathComponent("system.img").path)
    }

    func installedSize(of image: SystemImage) async -> Int64? {
        await DiskUsage.measure(image.directory)
    }

    func install(_ image: SystemImage, progress: @escaping ProgressHandler) async throws {
        let javaHome = try await JavaRuntime.resolveJavaHome { detail, _ in
            progress(SetupProgress(title: "准备 Java 运行时", detail: detail, fraction: nil))
        }
        try writeLicenses(image.hasPlayStore ? ["android-sdk-license", "android-sdk-arm-dbt-license"] : ["android-sdk-license"])
        let title = "下载 \(image.fullTitle)"
        let total = ByteText.size(image.downloadBytes)
        progress(SetupProgress(title: title, detail: "约 \(total)", fraction: 0))
        try await installPackage(image.id, name: image.fullTitle, expectedBytes: image.downloadBytes, javaHome: javaHome) { fraction, detail in
            let fallbackDetail = fraction < 1 ? "约 \(total)" : "正在完成安装…"
            progress(SetupProgress(
                title: title,
                detail: detail.isEmpty ? fallbackDetail : detail,
                fraction: fraction
            ))
        }
        guard isInstalled(image) else {
            throw AppError.message("下载已结束，但没有找到 \(image.fullTitle) 的系统文件。请重试。")
        }
    }

    func remove(_ image: SystemImage) async throws {
        try await Task.detached {
            try FileManager.default.removeItem(at: image.directory)
        }.value
    }

    static func environment(javaHome: URL) -> [String: String] {
        AppPaths.toolEnvironment.merging([
            "JAVA_HOME": javaHome.path,
            "PATH": "\(javaHome.appendingPathComponent("bin").path):\(AppPaths.cmdlineToolsBin.path):/usr/bin:/bin"
        ]) { $1 }
    }

    // MARK: - Steps

    private static let proxyKeys: Set<String> = [
        "http_proxy", "https_proxy", "all_proxy", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"
    ]

    private func installPackage(
        _ package: String,
        name: String,
        expectedBytes: Int64,
        javaHome: URL,
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws {
        let firstAttempt = try await runPackageInstall(
            package,
            expectedBytes: expectedBytes,
            javaHome: javaHome,
            clearProxy: false,
            progress: progress
        )
        if firstAttempt.exitCode == 0 { return }

        let env = ProcessInfo.processInfo.environment
        let hasProxyEnv = Self.proxyKeys.contains { !(env[$0] ?? "").isEmpty }
        if hasProxyEnv && Self.looksLikeConnectionFailure(firstAttempt.combined) {
            progress(0, "连接中断，正在尝试直连重试…")
            let retryAttempt = try await runPackageInstall(
                package,
                expectedBytes: expectedBytes,
                javaHome: javaHome,
                clearProxy: true,
                progress: progress
            )
            if retryAttempt.exitCode == 0 { return }
            throw AppError.message("安装 \(name) 失败（直连重试后仍失败）。\n\n\(Self.readableError(retryAttempt.combined))")
        }

        throw AppError.message("安装 \(name) 失败。\n\n\(Self.readableError(firstAttempt.combined))")
    }

    private func runPackageInstall(
        _ package: String,
        expectedBytes: Int64,
        javaHome: URL,
        clearProxy: Bool,
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> ProcessResult {
        let useAndroidCLI = FileManager.default.isExecutableFile(atPath: AppPaths.androidCLI.path)
        let executable = useAndroidCLI ? AppPaths.androidCLI : AppPaths.sdkManager
        let arguments = useAndroidCLI
            ? ["--sdk=\(AppPaths.sdkRoot.path)", "sdk", "install", package]
            : ["--sdk_root=\(AppPaths.sdkRoot.path)", "--install", package]

        let tracker = DownloadProgressTracker(expectedBytes: expectedBytes, onUpdate: progress)
        let baselineBytes = Self.cacheBytes()
        let monitor = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled { return }
                let downloaded = max(0, Self.cacheBytes() - baselineBytes)
                if downloaded > 0 {
                    tracker.reportBytes(downloaded)
                }
            }
        }
        defer { monitor.cancel() }

        let result = try await ProcessRunner.runAsync(
            executable: executable,
            arguments: arguments,
            environment: Self.environment(javaHome: javaHome),
            clearedEnvironmentKeys: clearProxy ? Self.proxyKeys : [],
            timeout: 60 * 90,
            onOutput: { chunk in
                tracker.ingestOutput(chunk)
            }
        )
        return result
    }

    private static func cacheBytes() -> Int64 {
        let dirs = [
            AppPaths.sdkCacheDir.appendingPathComponent("arch", isDirectory: true),
            AppPaths.sdkCacheDir.appendingPathComponent("unzips", isDirectory: true),
            AppPaths.sdkRoot.appendingPathComponent(".temp", isDirectory: true)
        ]
        var total: Int64 = 0
        let fm = FileManager.default
        for dir in dirs where fm.fileExists(atPath: dir.path) {
            total += DiskUsage.sumBytes(dir)
        }
        return total
    }

    private static func looksLikeConnectionFailure(_ output: String) -> Bool {
        let lower = output.lowercased()
        let tokens = [
            "proxy", "connect", "connection reset", "timed out", "timeout",
            "refused", "unreachable", "eof", "ssl", "tls", "network", "socket",
            "failed to download", "could not download", "unable to resolve"
        ]
        return tokens.contains { lower.contains($0) }
    }

    /// Hashes sdkmanager looks for once the user has accepted the matching text in the app.
    private func writeLicenses(_ names: [String]) throws {
        let hashes = [
            "android-sdk-license": [
                "8933bad161af4178b1185d1a37fbf41ea5269c55",
                "d56f5187479451eabf01fb78af6dfcb131a6481e",
                "24333f8a63b6825ea9c5514f83c2829b004d1fee"
            ],
            "android-sdk-preview-license": ["84831b9409646a918e30573bab4c9c91346d8abd"],
            "android-sdk-arm-dbt-license": ["859f317696f67ef3d7f30a50a5560e7834b43903"]
        ]
        try FileManager.default.createDirectory(at: AppPaths.licensesDir, withIntermediateDirectories: true)
        for name in names {
            let body = (hashes[name] ?? []).joined(separator: "\n") + "\n"
            try body.write(to: AppPaths.licensesDir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
    }

    private func downloadCommandLineTools(progress: @escaping @Sendable (Double, String) -> Void) async throws {
        let zip = AppPaths.downloads.appendingPathComponent("commandlinetools-mac_arm64_latest.zip")
        _ = try await Downloader().download(from: AppPaths.cmdlineToolsURL, to: zip) { fraction, written, total in
            let detail = total > 0 ? "\(ByteText.size(written)) / \(ByteText.size(total))" : ByteText.size(written)
            progress(fraction, detail)
        }

        progress(1, "正在解压…")
        try await Task.detached {
            let fm = FileManager.default
            let extractRoot = AppPaths.downloads.appendingPathComponent("cmdline-extract", isDirectory: true)
            try? fm.removeItem(at: extractRoot)
            try Archive.unzip(zip, to: extractRoot)

            let extracted = extractRoot.appendingPathComponent("cmdline-tools", isDirectory: true)
            guard fm.fileExists(atPath: extracted.path) else {
                throw AppError.message("命令行工具压缩包结构异常。请重试。")
            }
            let latest = AppPaths.sdkRoot.appendingPathComponent("cmdline-tools/latest", isDirectory: true)
            try fm.createDirectory(at: latest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: latest)
            try fm.moveItem(at: extracted, to: latest)
            try? fm.removeItem(at: extractRoot)
            try? fm.removeItem(at: zip)
        }.value
    }

    fileprivate static func percent(in line: String) -> Double? {
        guard let range = line.range(of: #"\b\d{1,3}%"#, options: .regularExpression),
              let value = Double(line[range].dropLast()), value <= 100 else { return nil }
        return min(max(value / 100, 0), 1)
    }

    private static func isDeprecationBoilerplate(_ line: String) -> Bool {
        let lower = line.lowercased()
        return lower.contains("sdk manager cli tool (sdkmanager) is deprecated")
            || lower.contains("the 'android' binary can also be found")
            || lower.contains("to learn more about the android cli")
            || lower.contains("we strongly recommend running android init")
    }

    /// Strips progress bar noise and sdkmanager deprecation banners so the real error stands out.
    private static func readableError(_ output: String) -> String {
        let lines = output
            .split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && percent(in: $0) == nil && !isDeprecationBoilerplate($0) }

        let errorKeywords = [
            "error", "exception", "failed", "failure", "unable", "timeout", "timed out",
            "refused", "reset", "unreachable", "denied", "not found", "no space",
            "invalid", "corrupt", "proxy", "ssl", "tls", "certificate", "eof", "http "
        ]
        let highlighted = lines.filter { line in
            let lower = line.lowercased()
            return errorKeywords.contains { lower.contains($0) }
        }
        let chosen = highlighted.isEmpty ? lines : highlighted + lines.filter { !highlighted.contains($0) }.suffix(6)
        let deduped = chosen.reduce(into: [String]()) { acc, line in
            if acc.last != line { acc.append(line) }
        }
        if deduped.isEmpty { return "没有收到具体错误输出。请检查网络连接后重试。" }
        return deduped.suffix(24).joined(separator: "\n")
    }
}

private final class DownloadProgressTracker: @unchecked Sendable {
    private let lock = NSLock()
    private let expectedBytes: Int64
    private let onUpdate: @Sendable (Double, String) -> Void
    private var lastFraction: Double = 0
    private var sawOutputPercent = false
    private var latestStatus = ""

    init(expectedBytes: Int64, onUpdate: @escaping @Sendable (Double, String) -> Void) {
        self.expectedBytes = expectedBytes
        self.onUpdate = onUpdate
    }

    func ingestOutput(_ chunk: String) {
        let lines = chunk.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
        var percent: Double?
        var status: String?
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if let p = SDKInstaller.percent(in: line) {
                percent = p
            }
            let lower = line.lowercased()
            if lower.contains("unzip") || lower.contains("extract") {
                status = "正在解压安装…"
            } else if lower.contains("fetching") || lower.contains("checking") {
                status = "正在获取包信息…"
            } else if lower.contains("downloading") {
                status = "正在下载…"
            }
        }
        lock.lock()
        if let status { latestStatus = status }
        if let percent {
            sawOutputPercent = true
            if percent > lastFraction { lastFraction = percent }
            let currentStatus = latestStatus
            let frac = lastFraction
            lock.unlock()
            onUpdate(frac, currentStatus)
            return
        }
        if let status {
            let frac = lastFraction
            lock.unlock()
            onUpdate(frac, status)
            return
        }
        lock.unlock()
    }

    func reportBytes(_ bytes: Int64) {
        lock.lock()
        let byteText = ByteText.size(bytes)
        let detail = expectedBytes > 0 ? "\(byteText) / 约 \(ByteText.size(expectedBytes))" : byteText
        if !sawOutputPercent && expectedBytes > 0 {
            let estimated = min(0.95, Double(bytes) / Double(expectedBytes))
            if estimated > lastFraction { lastFraction = estimated }
        }
        let frac = lastFraction
        let status = latestStatus == "正在解压安装…" ? latestStatus : detail
        lock.unlock()
        onUpdate(frac, status)
    }
}

enum DiskUsage {
    /// Allocated bytes, so sparse disk images count only for what they really use.
    static func measure(_ directory: URL) async -> Int64? {
        await Task.detached(priority: .utility) { sum(directory) }.value
    }

    fileprivate static func sumBytes(_ directory: URL) -> Int64 {
        sum(directory) ?? 0
    }

    private static func sum(_ directory: URL) -> Int64? {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: Array(keys)) else {
            return nil
        }
        var total: Int64 = 0
        for case let file as URL in files {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}

enum ByteText {
    static func size(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }

    static func memory(_ megabytes: Int) -> String {
        megabytes.isMultiple(of: 1024)
            ? "\(megabytes / 1024) GB"
            : "\((Double(megabytes) / 1024).formatted(.number.precision(.fractionLength(1)))) GB"
    }
}
