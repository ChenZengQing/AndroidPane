import Foundation

enum JavaRuntime {
    static func resolveJavaHome(
        progress: @escaping (String, Double?) -> Void
    ) async throws -> URL {
        if let bundled = bundledJavaHome() {
            progress("使用已下载的 Java 运行时", 1)
            return bundled
        }
        if let system = systemJavaHome() {
            progress("使用本机 Java：\(system.path)", 1)
            return system
        }

        progress("未找到 Java 17+，正在下载 Temurin JRE 21…", 0)
        try AppPaths.ensureDirectories()
        let archive = AppPaths.downloads.appendingPathComponent("temurin-jre21.tar.gz")
        let downloader = Downloader()
        _ = try await downloader.download(from: AppPaths.temurinJREURL, to: archive) { fraction, written, total in
            let detail: String
            if total > 0 {
                detail = "下载 Java 运行时 \(byteString(written)) / \(byteString(total))"
            } else {
                detail = "下载 Java 运行时 \(byteString(written))"
            }
            progress(detail, fraction)
        }

        progress("正在解压 Java 运行时…", nil)
        let extractRoot = AppPaths.downloads.appendingPathComponent("jre-extract", isDirectory: true)
        if FileManager.default.fileExists(atPath: extractRoot.path) {
            try FileManager.default.removeItem(at: extractRoot)
        }
        try Archive.untarGzip(archive, to: extractRoot)

        guard let extracted = findJavaHome(in: extractRoot) else {
            throw AppError.message("Java 运行时解压后未找到 java 可执行文件")
        }

        if FileManager.default.fileExists(atPath: AppPaths.jreHome.path) {
            try FileManager.default.removeItem(at: AppPaths.jreHome)
        }
        try FileManager.default.createDirectory(at: AppPaths.jreHome.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: extracted, to: AppPaths.jreHome)
        try? FileManager.default.removeItem(at: extractRoot)
        progress("Java 运行时已就绪", 1)
        return AppPaths.jreHome
    }

    static func bundledJavaHome() -> URL? {
        let candidates = [
            AppPaths.jreHome,
            AppPaths.jreHome.appendingPathComponent("Contents/Home", isDirectory: true)
        ]
        return candidates.first(where: isValidJavaHome)
    }

    static func systemJavaHome() -> URL? {
        if let env = ProcessInfo.processInfo.environment["JAVA_HOME"], isValidJavaHome(URL(fileURLWithPath: env)) {
            return URL(fileURLWithPath: env)
        }

        let studioJBRs = [
            "/Applications/Android Studio.app/Contents/jbr/Contents/Home",
            NSHomeDirectory() + "/Applications/Android Studio.app/Contents/jbr/Contents/Home"
        ]
        for path in studioJBRs where isValidJavaHome(URL(fileURLWithPath: path)) {
            return URL(fileURLWithPath: path)
        }

        let javaHomeTool = URL(fileURLWithPath: "/usr/libexec/java_home")
        if FileManager.default.isExecutableFile(atPath: javaHomeTool.path),
           let result = try? ProcessRunner.run(executable: javaHomeTool, arguments: ["-v", "17+"]),
           result.exitCode == 0 {
            let path = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            let url = URL(fileURLWithPath: path)
            if isValidJavaHome(url) { return url }
        }
        return nil
    }

    private static func isValidJavaHome(_ url: URL) -> Bool {
        let java = url.appendingPathComponent("bin/java")
        guard FileManager.default.isExecutableFile(atPath: java.path) else { return false }
        guard let result = try? ProcessRunner.run(executable: java, arguments: ["-version"]) else { return false }
        let text = result.combined
        let pattern = #"version \"(\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text),
              let major = Int(text[range]) else {
            return false
        }
        return major >= 17
    }

    private static func findJavaHome(in root: URL) -> URL? {
        let fm = FileManager.default
        if isValidJavaHome(root) { return root }
        let home = root.appendingPathComponent("Contents/Home", isDirectory: true)
        if isValidJavaHome(home) { return home }
        guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return nil
        }
        for child in children {
            if isValidJavaHome(child) { return child }
            let nested = child.appendingPathComponent("Contents/Home", isDirectory: true)
            if isValidJavaHome(nested) { return nested }
        }
        return nil
    }

    private static func byteString(_ value: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: value)
    }
}
