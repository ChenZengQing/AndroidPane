import Foundation

struct ProcessResult {
    var exitCode: Int32
    var stdout: String
    var stderr: String

    var combined: String {
        [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

enum ProcessRunner {
    /// Blocking child processes stay off Swift's small cooperative thread pool.
    private static let queue = DispatchQueue(label: "app.androidpane.process", attributes: .concurrent)

    /// Runs the process without blocking the caller. Cancelling the task terminates the process.
    static func runAsync(
        executable: URL,
        arguments: [String],
        environment: [String: String] = [:],
        clearedEnvironmentKeys: Set<String> = [],
        stdin: String? = nil,
        timeout: TimeInterval? = nil,
        onOutput: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessResult {
        let handle = ProcessHandle()
        let result: ProcessResult = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    continuation.resume(with: Result {
                        try run(
                            executable: executable,
                            arguments: arguments,
                            environment: environment,
                            clearedEnvironmentKeys: clearedEnvironmentKeys,
                            stdin: stdin,
                            timeout: timeout,
                            onStart: handle.attach,
                            onOutput: onOutput
                        )
                    })
                }
            }
        } onCancel: {
            handle.cancel()
        }
        try Task.checkCancellation()
        return result
    }

    static func run(
        executable: URL,
        arguments: [String],
        environment: [String: String] = [:],
        clearedEnvironmentKeys: Set<String> = [],
        currentDirectory: URL? = nil,
        stdin: String? = nil,
        timeout: TimeInterval? = nil,
        onStart: ((Process) -> Void)? = nil,
        onOutput: ((String) -> Void)? = nil
    ) throws -> ProcessResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let currentDirectory {
            process.currentDirectoryURL = currentDirectory
        }

        var env = ProcessInfo.processInfo.environment
        for key in clearedEnvironmentKeys {
            env.removeValue(forKey: key)
        }
        for (key, value) in environment {
            env[key] = value
        }
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        if let stdin {
            let stdinPipe = Pipe()
            process.standardInput = stdinPipe
            try process.run()
            if let data = stdin.data(using: .utf8) {
                stdinPipe.fileHandleForWriting.write(data)
            }
            try stdinPipe.fileHandleForWriting.close()
        } else {
            try process.run()
        }

        onStart?(process)

        let stdoutData = NSMutableData()
        let stderrData = NSMutableData()
        let lock = NSLock()

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { return }
            lock.lock()
            stdoutData.append(chunk)
            lock.unlock()
            onOutput?(String(decoding: chunk, as: UTF8.self))
        }
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { return }
            lock.lock()
            stderrData.append(chunk)
            lock.unlock()
            onOutput?(String(decoding: chunk, as: UTF8.self))
        }

        if let timeout {
            let deadline = Date().addingTimeInterval(timeout)
            while process.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if process.isRunning {
                process.terminate()
                process.waitUntilExit()
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                throw AppError.timeout("命令超时：\(executable.lastPathComponent)")
            }
        } else {
            process.waitUntilExit()
        }

        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil

        // Drain remaining data.
        stdoutData.append(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
        stderrData.append(stderrPipe.fileHandleForReading.readDataToEndOfFile())

        let stdout = String(data: stdoutData as Data, encoding: .utf8) ?? ""
        let stderr = String(data: stderrData as Data, encoding: .utf8) ?? ""
        return ProcessResult(exitCode: process.terminationStatus, stdout: stdout, stderr: stderr)
    }
}

private final class ProcessHandle: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var isCancelled = false

    func attach(_ process: Process) {
        lock.lock()
        defer { lock.unlock() }
        self.process = process
        if isCancelled { process.terminate() }
    }

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        isCancelled = true
        if let process, process.isRunning { process.terminate() }
    }
}

enum AppError: LocalizedError {
    case message(String)
    case timeout(String)
    case missingTool(String)
    case downloadFailed(String)
    case emulatorFailed(String)

    var errorDescription: String? {
        switch self {
        case .message(let text), .timeout(let text), .missingTool(let text),
             .downloadFailed(let text), .emulatorFailed(let text):
            return text
        }
    }
}
