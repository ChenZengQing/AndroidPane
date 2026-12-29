import Foundation

struct EmulatorDiscovery {
    var pid: Int32
    var consolePort: Int?
    var adbPort: Int?
    var grpcPort: Int?
    var grpcToken: String?
    var avdName: String?

    var serial: String? {
        guard let consolePort else { return nil }
        return "emulator-\(consolePort)"
    }

    static func discoveryDirectories() -> [URL] {
        var dirs: [URL] = []
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        dirs.append(home.appendingPathComponent("Library/Caches/TemporaryItems/avd/running", isDirectory: true))
        dirs.append(URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("avd/running", isDirectory: true))
        if let runtime = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"] {
            dirs.append(URL(fileURLWithPath: runtime, isDirectory: true).appendingPathComponent("avd/running", isDirectory: true))
        }
        return dirs
    }

    static func load(pid: Int32) -> EmulatorDiscovery? {
        for directory in discoveryDirectories() {
            let file = directory.appendingPathComponent("pid_\(pid).ini")
            if let parsed = parse(file: file, pid: pid) {
                return parsed
            }
        }
        return nil
    }

    static func wait(pid: Int32, timeout: TimeInterval) async throws -> EmulatorDiscovery {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let found = load(pid: pid), found.grpcPort != nil {
                return found
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw AppError.timeout("等待模拟器控制端口超时")
    }

    private static func parse(file: URL, pid: Int32) -> EmulatorDiscovery? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        var values: [String: String] = [:]
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard let idx = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<idx]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
            values[key] = value
        }
        return EmulatorDiscovery(
            pid: pid,
            consolePort: values["port.serial"].flatMap(Int.init),
            adbPort: values["port.adb"].flatMap(Int.init),
            grpcPort: values["grpc.port"].flatMap(Int.init),
            grpcToken: values["grpc.token"],
            avdName: values["avd.name"]
        )
    }
}

/// An emulator left running by an earlier crash holds the AVD lock and blocks a new start.
enum LeftoverEmulator {
    static func stop(avdName: String) async {
        for pid in runningPIDs(avdName: avdName) {
            kill(pid, SIGTERM)
            for _ in 0..<150 where isOurEmulator(pid) {
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            if isOurEmulator(pid) { kill(pid, SIGKILL) }
        }
    }

    private static func runningPIDs(avdName: String) -> [pid_t] {
        EmulatorDiscovery.discoveryDirectories().flatMap { directory in
            (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        }
        .filter { $0.hasPrefix("pid_") && $0.hasSuffix(".ini") }
        .compactMap { pid_t($0.dropFirst(4).dropLast(4)) }
        .filter { isOurEmulator($0) && EmulatorDiscovery.load(pid: $0)?.avdName == avdName }
    }

    private static func isOurEmulator(_ pid: pid_t) -> Bool {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        return String(cString: buffer).hasPrefix(AppPaths.sdkRoot.path + "/emulator/")
    }
}

enum PortPicker {
    static func freePort(startingAt start: UInt16 = 8554) -> UInt16 {
        for port in start..<(start + 200) {
            if isFree(port) { return port }
        }
        return start
    }

    static func isFree(_ port: UInt16) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let result = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }
}
