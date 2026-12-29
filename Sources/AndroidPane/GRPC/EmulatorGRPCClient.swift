import Foundation
import GRPCCore
import GRPCNIOTransportHTTP2

final class EmulatorGRPCClient: @unchecked Sendable {
    /// Full-screen frames are larger than the gRPC default of 4 MB.
    private static let screenshotMessageLimit = 64 * 1024 * 1024
    private let host: String
    private let port: Int
    private let token: String?
    private var client: GRPCClient<HTTP2ClientTransport.Posix>?
    private var runTask: Task<Void, Error>?

    init(host: String = "127.0.0.1", port: Int, token: String?) {
        self.host = host
        self.port = port
        self.token = token
    }

    func connect() async throws {
        let transport = try HTTP2ClientTransport.Posix(
            target: .ipv4(address: host, port: port),
            transportSecurity: .plaintext
        )
        let client = GRPCClient(transport: transport)
        self.client = client
        runTask = Task {
            try await client.runConnections()
        }
        // Give the connection a brief moment to start; RPCs also wait/fail independently.
        try await Task.sleep(nanoseconds: 150_000_000)
    }

    func shutdown() {
        client?.beginGracefulShutdown()
        runTask?.cancel()
        client = nil
        runTask = nil
    }

    func getStatus() async throws -> EmulatorStatusMessage {
        let raw = try await unary(method: "getStatus", request: EmptyMessage.raw)
        return try EmulatorStatusMessage.decode(raw)
    }

    func getScreenshot(width: UInt32 = 0, height: UInt32 = 0) async throws -> ScreenshotImage {
        let format = ImageFormatMessage(format: .rgba8888, width: width, height: height)
        // A 1080×2400 RGBA frame is about 10 MB. This transport applies the request limit to incoming messages too, and its default is 4 MB.
        let raw = try await unary(
            method: "getScreenshot",
            request: format.encode(),
            maxResponseBytes: Self.screenshotMessageLimit
        )
        return try ScreenshotImage.decode(raw)
    }

    func streamScreenshots(
        width: UInt32 = 0,
        height: UInt32 = 0,
        onFrame: @escaping @Sendable (ScreenshotImage) -> Void
    ) async throws {
        guard let client else { throw AppError.message("模拟器控制连接尚未建立") }
        let format = ImageFormatMessage(format: .rgba8888, width: width, height: height)
        var options = CallOptions.defaults
        options.maxResponseMessageBytes = Self.screenshotMessageLimit
        options.maxRequestMessageBytes = Self.screenshotMessageLimit
        options.waitForReady = true
        try await client.serverStreaming(
            request: ClientRequest(message: format.encode(), metadata: metadata()),
            descriptor: descriptor("streamScreenshot", type: .serverStreaming),
            serializer: RawProtobufSerializer(),
            deserializer: RawProtobufDeserializer(),
            options: options
        ) { response in
            for try await message in response.messages {
                let image = try ScreenshotImage.decode(message)
                onFrame(image)
            }
        }
    }

    func sendKey(_ event: KeyboardEventMessage) async throws {
        _ = try await unary(method: "sendKey", request: event.encode())
    }

    func sendTouch(_ event: TouchEventMessage) async throws {
        _ = try await unary(method: "sendTouch", request: event.encode())
    }

    func setVmState(_ state: VmRunStateValue) async throws {
        _ = try await unary(method: "setVmState", request: VmRunStateMessage(state: state).encode())
    }

    func setClipboard(_ text: String) async throws {
        _ = try await unary(method: "setClipboard", request: ClipDataMessage(text: text).encode())
    }

    func getClipboard() async throws -> String {
        let raw = try await unary(method: "getClipboard", request: EmptyMessage.raw)
        return try ClipDataMessage.decode(raw).text
    }

    func streamClipboard(onChange: @escaping @Sendable (String) -> Void) async throws {
        guard let client else { throw AppError.message("模拟器控制连接尚未建立") }
        var options = CallOptions.defaults
        options.waitForReady = true
        try await client.serverStreaming(
            request: ClientRequest(message: EmptyMessage.raw, metadata: metadata()),
            descriptor: descriptor("streamClipboard", type: .serverStreaming),
            serializer: RawProtobufSerializer(),
            deserializer: RawProtobufDeserializer(),
            options: options
        ) { response in
            for try await message in response.messages {
                let clip = try ClipDataMessage.decode(message)
                onChange(clip.text)
            }
        }
    }

    private func unary(
        method: String,
        request: RawProtobufMessage,
        maxResponseBytes: Int? = nil
    ) async throws -> RawProtobufMessage {
        guard let client else { throw AppError.message("模拟器控制连接尚未建立") }
        var options = CallOptions.defaults
        options.waitForReady = true
        if let maxResponseBytes {
            options.maxResponseMessageBytes = maxResponseBytes
            options.maxRequestMessageBytes = maxResponseBytes
        }
        return try await client.unary(
            request: ClientRequest(message: request, metadata: metadata()),
            descriptor: descriptor(method, type: .unary),
            serializer: RawProtobufSerializer(),
            deserializer: RawProtobufDeserializer(),
            options: options
        ) { response in
            try response.message
        }
    }

    private func descriptor(_ method: String, type: MethodDescriptor.RPCType) -> MethodDescriptor {
        MethodDescriptor(
            fullyQualifiedService: "android.emulation.control.EmulatorController",
            method: method,
            type: type
        )
    }

    private func metadata() -> Metadata {
        var metadata = Metadata()
        if let token, !token.isEmpty {
            metadata.addString("Bearer \(token)", forKey: "authorization")
        }
        return metadata
    }
}
