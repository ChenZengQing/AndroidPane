import AppKit
import LocalAuthentication
import Metal
import Observation

enum DevicePhase: Equatable {
    case stopped
    /// The emulator process is coming up. No picture yet.
    case starting
    /// The picture is live but Android has not finished booting.
    case booting(isSlow: Bool)
    case ready
    case stopping
    case failed(String)

    var isActive: Bool {
        switch self {
        case .stopped, .failed: false
        default: true
        }
    }

    var acceptsInput: Bool {
        switch self {
        case .booting, .ready: true
        default: false
        }
    }
}

struct TransferItem: Identifiable, Equatable {
    enum Kind { case installApp, send, export, screenshot, fingerprint }
    enum State: Equatable {
        case waiting
        case active
        case done(URL?)
        case failed(String)
    }

    let id = UUID()
    let kind: Kind
    let name: String
    var state: State = .waiting

    var isFinished: Bool {
        switch state {
        case .waiting, .active: false
        case .done, .failed: true
        }
    }
}

struct CameraFeed: Equatable {
    var image: CGImage?
    /// What the Mac read from the code. Nil when it found none.
    var payload: String?
    var outcome: CameraInjectionOutcome?
    var problem: String?
    var isWorking = false
}

/// One device's running emulator: process, control connection, picture, input and file work.
@MainActor
@Observable
final class DeviceSession: Identifiable {
    nonisolated static let downloadsFolder = "/sdcard/Download"

    nonisolated let id: VirtualDevice.ID
    private(set) var device: VirtualDevice
    private(set) var phase: DevicePhase = .stopped
    private(set) var frameSize: CGSize
    private(set) var naturalFrameSize: CGSize
    private(set) var rotation: ScreenRotation = .portrait
    private(set) var hasFrame = false
    private(set) var transfers: [TransferItem] = []
    private(set) var camera = CameraFeed()
    /// Bumped after each file is sent, so an open file browser can refresh.
    private(set) var remoteFilesRevision = 0

    @ObservationIgnored let renderer: MetalScreenRenderer
    @ObservationIgnored nonisolated private let frames: FrameStore
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private var ports: PortLease?
    @ObservationIgnored private var launcher: EmulatorLauncher?
    @ObservationIgnored private var grpc: EmulatorGRPCClient?
    @ObservationIgnored private var adb: ADBClient?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var stopTask: Task<Void, Never>?
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var clipboardStreamTask: Task<Void, Never>?
    @ObservationIgnored private var clipboardPollTask: Task<Void, Never>?
    @ObservationIgnored private var lastPasteboardChangeCount: Int = NSPasteboard.general.changeCount
    @ObservationIgnored private var lastSyncedClipboard: String?
    @ObservationIgnored private var transferTask: Task<Void, Never>?
    @ObservationIgnored private var inputQueue: AsyncStream<InputEvent>.Continuation?
    @ObservationIgnored private var touching = false
    /// Tells the library that the emulator accepted the launch options.
    @ObservationIgnored var onLaunched: (() -> Void)?

    private enum InputEvent: Sendable {
        case touch(TouchEventMessage)
        case key(KeyboardEventMessage)
    }

    init(device: VirtualDevice, services: AppServices) {
        guard let metal = MTLCreateSystemDefaultDevice(), let renderer = MetalScreenRenderer(device: metal) else {
            fatalError("Metal is required")
        }
        id = device.id
        self.device = device
        self.services = services
        self.renderer = renderer
        frames = renderer.frames
        let initialSize = CGSize(width: device.hardware.width, height: device.hardware.height)
        frameSize = initialSize
        naturalFrameSize = initialSize
    }

    var serial: String? { adb?.serial }

    // MARK: - Lifecycle

    /// Settings only take effect at the next start, so a running session keeps the values it launched with.
    func update(_ device: VirtualDevice) {
        self.device = device
        if !phase.isActive {
            frameSize = CGSize(width: device.hardware.width, height: device.hardware.height)
            naturalFrameSize = frameSize
            rotation = .portrait
        }
    }

    func start() {
        guard !phase.isActive else { return }
        phase = .starting
        startTask = Task {
            do {
                try await launch()
            } catch {
                if Task.isCancelled { return }
                await tearDown(savingState: false)
                phase = .failed(error.localizedDescription)
            }
        }
    }

    /// Saves the device's state and shuts it down. Safe to call more than once.
    func stop() async {
        if let stopTask {
            await stopTask.value
            return
        }
        guard phase.isActive else { return }
        let bootFinished = phase == .ready
        phase = .stopping
        let task = Task {
            startTask?.cancel()
            await startTask?.value
            saveStill()
            await tearDown(savingState: bootFinished)
            phase = .stopped
        }
        stopTask = task
        await task.value
        stopTask = nil
    }

    func restart() async {
        await stop()
        start()
    }

    private func launch() async throws {
        await LeftoverEmulator.stop(avdName: device.avdName)
        try Task.checkCancellation()

        let ports = try services.ports.lease()
        self.ports = ports
        let launcher = EmulatorLauncher(options: EmulatorLaunchOptions(
            avdName: device.avdName,
            ports: ports,
            performance: device.performance,
            cameraArgument: try services.camera.cameraArgument(for: device),
            eraseData: device.eraseOnNextStart
        ))
        launcher.onExit = { [weak self] cleanly in
            Task { @MainActor in await self?.emulatorExited(cleanly: cleanly) }
        }
        try launcher.start()
        self.launcher = launcher

        let discovery = try await EmulatorDiscovery.wait(pid: launcher.process!.processIdentifier, timeout: 90)
        guard let grpcPort = discovery.grpcPort, let serial = discovery.serial else {
            throw AppError.emulatorFailed("模拟器没有公布控制端口。")
        }
        let grpc = EmulatorGRPCClient(port: grpcPort, token: discovery.grpcToken)
        self.grpc = grpc
        try await connect(grpc)
        let adb = ADBClient(serial: serial)
        self.adb = adb
        onLaunched?()

        startInput(grpc)
        startFrameStream(grpc)
        startClipboardSync(grpc)
        phase = .booting(isSlow: false)
        await adb.applySlowBootTimeout()
        while true {
            do {
                try await adb.waitForBoot(timeout: 180)
                break
            } catch AppError.timeout {
                phase = .booting(isSlow: true)
            }
        }
        try Task.checkCancellation()
        phase = .ready
        await adb.prepareForUse(name: device.name)
    }

    private func connect(_ grpc: EmulatorGRPCClient) async throws {
        var lastError: Error?
        for _ in 0..<40 {
            do {
                try await grpc.connect()
                _ = try await grpc.getStatus()
                return
            } catch {
                lastError = error
                grpc.shutdown()
                try await Task.sleep(for: .milliseconds(250))
            }
        }
        throw lastError ?? AppError.emulatorFailed("无法连接模拟器的控制接口。")
    }

    private func tearDown(savingState: Bool) async {
        streamTask?.cancel()
        streamTask = nil
        clipboardStreamTask?.cancel()
        clipboardStreamTask = nil
        clipboardPollTask?.cancel()
        clipboardPollTask = nil
        inputQueue?.finish()
        inputQueue = nil
        transferTask?.cancel()
        transferTask = nil
        failUnfinishedTransfers()
        launcher?.onExit = nil

        if let launcher, launcher.isRunning {
            if savingState {
                await adb?.saveQuickBootSnapshot()
            }
            do {
                guard let grpc else { throw AppError.message("no control connection") }
                try await grpc.setVmState(.shutdown)
            } catch {
                launcher.terminate()
            }
            if !(await launcher.waitUntilExit(timeout: 90)) {
                launcher.terminate()
                if !(await launcher.waitUntilExit(timeout: 10)) {
                    launcher.kill()
                    _ = await launcher.waitUntilExit(timeout: 5)
                }
            }
        }
        grpc?.shutdown()
        grpc = nil
        adb = nil
        launcher = nil
        if let ports { services.ports.release(ports) }
        ports = nil
        touching = false
        hasFrame = false
        frames.clear()
    }

    private func emulatorExited(cleanly: Bool) async {
        guard let launcher, stopTask == nil else { return }
        let wasRunning = phase == .ready || phase == .booting(isSlow: false) || phase == .booting(isSlow: true)
        startTask?.cancel()
        await startTask?.value
        if cleanly && wasRunning {
            saveStill()
            await tearDown(savingState: false)
            phase = .stopped
            return
        }
        let log = launcher.logTail()
        await tearDown(savingState: false)
        phase = .failed("模拟器意外退出。\n\n\(log)")
    }

    // MARK: - Picture

    private func startFrameStream(_ grpc: EmulatorGRPCClient) {
        streamTask?.cancel()
        streamTask = Task.detached { [weak self] in
            while !Task.isCancelled {
                // The call is rejected until the guest posts its first frame, so keep retrying.
                try? await grpc.streamScreenshots { [weak self] image in
                    self?.receive(image)
                }
                if Task.isCancelled { return }
                if let image = try? await grpc.getScreenshot() {
                    self?.receive(image)
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    nonisolated private func receive(_ image: ScreenshotImage) {
        let width = Int(image.width)
        let height = Int(image.height)
        guard image.format == .rgba8888, width > 0, height > 0, image.pixels.count >= width * height * 4 else { return }
        let bufferIsLandscape = width > height
        let displayIsLandscape = image.rotation.isLandscape
        let needsUVRotation = bufferIsLandscape != displayIsLandscape
        let uvRotation: UInt32 = needsUVRotation ? image.rotation.rawValue : 0
        let displaySize = needsUVRotation
            ? CGSize(width: height, height: width)
            : CGSize(width: width, height: height)
        let naturalSize = needsUVRotation
            ? CGSize(width: width, height: height)
            : (displayIsLandscape ? CGSize(width: height, height: width) : CGSize(width: width, height: height))

        let changed = frames.update(
            FrameImage(width: width, height: height, rgba: image.pixels, uvRotation: uvRotation),
            rotation: image.rotation
        )
        guard changed else { return }
        NSLog("Frame changed: buffer=%dx%d rot=%d uvRot=%d display=%dx%d", width, height, image.rotation.rawValue, uvRotation, Int(displaySize.width), Int(displaySize.height))
        Task { @MainActor in
            guard self.grpc != nil else { return }
            self.frameSize = displaySize
            self.naturalFrameSize = naturalSize
            self.rotation = image.rotation
            self.hasFrame = true
        }
    }

    private static func stillURL(for device: VirtualDevice) -> URL {
        AppPaths.avdDirectory(device.avdName).appendingPathComponent("last-screen.png")
    }

    static func still(for device: VirtualDevice) -> NSImage? {
        NSImage(contentsOf: stillURL(for: device))
    }

    private func saveStill() {
        guard let image = frames.latestImage() else { return }
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        try? png?.write(to: Self.stillURL(for: device), options: .atomic)
    }

    // MARK: - Input

    private func startInput(_ grpc: EmulatorGRPCClient) {
        let (stream, continuation) = AsyncStream.makeStream(of: InputEvent.self)
        inputQueue = continuation
        // One consumer keeps down, move and up in the order they happened.
        Task.detached {
            for await event in stream {
                switch event {
                case .touch(let touch): try? await grpc.sendTouch(touch)
                case .key(let key): try? await grpc.sendKey(key)
                }
            }
        }
    }

    func press(_ key: String) {
        inputQueue?.yield(.key(KeyboardEventMessage(eventType: .keypress, key: key, text: "")))
    }

    var isLandscape: Bool { frameSize.width > frameSize.height }

    func rotate() {
        guard let adb, phase.acceptsInput else { return }
        let toLandscape = !isLandscape
        Task {
            await adb.setLandscape(toLandscape)
            // Pull a fresh frame in case the guest screen is idle and streamScreenshot waits for a redraw.
            for delay in [250, 600] {
                try? await Task.sleep(for: .milliseconds(delay))
                if let image = try? await grpc?.getScreenshot() {
                    receive(image)
                }
            }
        }
    }

    func takeScreenshot() {
        guard let image = frames.latestImage() else { return }
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            transfers.append(TransferItem(kind: .screenshot, name: "截屏失败", state: .failed("无法编码图片。")))
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)

        let fm = FileManager.default
        let desktop = fm.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Desktop", isDirectory: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let baseName = "AndroidPane-\(formatter.string(from: Date()))"
        var url = desktop.appendingPathComponent("\(baseName).png")
        var counter = 2
        while fm.fileExists(atPath: url.path) {
            url = desktop.appendingPathComponent("\(baseName)-\(counter).png")
            counter += 1
        }
        do {
            try png.write(to: url, options: .atomic)
            transfers.append(TransferItem(kind: .screenshot, name: url.lastPathComponent, state: .done(url)))
        } catch {
            transfers.append(TransferItem(kind: .screenshot, name: url.lastPathComponent, state: .failed(error.localizedDescription)))
        }
    }

    func handleKey(_ event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            if let key = event.charactersIgnoringModifiers?.lowercased() {
                switch key {
                case "v": pasteClipboard(); return
                case "c": copySelection(); return
                case "x": cutSelection(); return
                case "a": selectAll(); return
                default: break
                }
            }
            return
        }
        guard let key = KeyMapping.w3cKey(for: event) else { return }
        // An atomic press cannot leave a key stuck when Shift is released before the letter.
        press(key)
    }

    // MARK: - Clipboard

    private func startClipboardSync(_ grpc: EmulatorGRPCClient) {
        clipboardStreamTask?.cancel()
        clipboardPollTask?.cancel()
        lastPasteboardChangeCount = NSPasteboard.general.changeCount
        lastSyncedClipboard = nil

        // Push current Mac clipboard right away so long-press Paste works immediately.
        if let initial = NSPasteboard.general.string(forType: .string), !initial.isEmpty {
            lastSyncedClipboard = initial
            Task { try? await grpc.setClipboard(initial) }
        }

        // Android -> Mac
        clipboardStreamTask = Task.detached { [weak self] in
            while !Task.isCancelled {
                try? await grpc.streamClipboard { [weak self] text in
                    Task { @MainActor [weak self] in
                        self?.applyGuestClipboard(text)
                    }
                }
                if Task.isCancelled { return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }

        // Mac -> Android
        clipboardPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(400))
                if Task.isCancelled { return }
                self?.pushHostClipboardIfChanged()
            }
        }
    }

    private func pushHostClipboardIfChanged() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastPasteboardChangeCount else { return }
        lastPasteboardChangeCount = pasteboard.changeCount
        guard let text = pasteboard.string(forType: .string), text != lastSyncedClipboard else { return }
        lastSyncedClipboard = text
        guard let grpc else { return }
        Task { try? await grpc.setClipboard(text) }
    }

    private func applyGuestClipboard(_ text: String) {
        guard !text.isEmpty, text != lastSyncedClipboard else { return }
        lastSyncedClipboard = text
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        lastPasteboardChangeCount = pasteboard.changeCount
    }

    func pasteClipboard() {
        guard phase.acceptsInput, let grpc else { return }
        let text = NSPasteboard.general.string(forType: .string)
        Task {
            if let text, !text.isEmpty {
                lastSyncedClipboard = text
                lastPasteboardChangeCount = NSPasteboard.general.changeCount
                try? await grpc.setClipboard(text)
                try? await Task.sleep(for: .milliseconds(60))
            }
            await adb?.pasteClipboard()
        }
    }

    func copySelection() {
        guard phase.acceptsInput else { return }
        Task { await adb?.copySelection() }
    }

    func cutSelection() {
        guard phase.acceptsInput else { return }
        Task { await adb?.cutSelection() }
    }

    func selectAll() {
        guard phase.acceptsInput else { return }
        Task { await adb?.selectAll() }
    }

    func triggerFingerprint() {
        guard let adb, phase.acceptsInput else { return }
        let requireTouchID = UserDefaults.standard.bool(forKey: Preferences.requireTouchIDForFingerprint)
        let deviceName = device.name
        Task {
            if requireTouchID {
                let context = LAContext()
                var authError: NSError?
                let policy: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError)
                    ? .deviceOwnerAuthenticationWithBiometrics
                    : .deviceOwnerAuthentication
                do {
                    let ok = try await context.evaluatePolicy(policy, localizedReason: "验证以向“\(deviceName)”发送指纹")
                    guard ok else { return }
                } catch let error as LAError where error.code == .userCancel || error.code == .appCancel || error.code == .systemCancel {
                    return
                } catch {
                    transfers.append(TransferItem(kind: .fingerprint, name: "指纹验证失败", state: .failed(error.localizedDescription)))
                    return
                }
            }
            await adb.touchFingerprint(id: 1)
            transfers.append(TransferItem(kind: .fingerprint, name: "指纹验证", state: .done(nil)))
        }
    }

    func handleTouch(_ point: CGPoint, pressed: Bool) {
        guard pressed || touching else { return }
        touching = pressed
        inputQueue?.yield(.touch(TouchEventMessage(touches: [
            TouchPointMessage(
                x: Int32(max(point.x, 0).rounded()),
                y: Int32(max(point.y, 0).rounded()),
                identifier: 0,
                pressure: pressed ? 1 : 0
            )
        ])))
    }

    // MARK: - Files and apps

    nonisolated static func isApp(_ url: URL) -> Bool { url.pathExtension.lowercased() == "apk" }

    /// APKs are installed; everything else goes to `folder`.
    func receiveFiles(_ urls: [URL], folder: String = DeviceSession.downloadsFolder) {
        for url in urls {
            if Self.isApp(url) {
                enqueue(TransferItem(kind: .installApp, name: url.lastPathComponent)) { files, serial in
                    try await files.installApp(url, serial: serial)
                    return nil
                }
            } else {
                enqueue(TransferItem(kind: .send, name: url.lastPathComponent)) { files, serial in
                    try await files.push(url, to: folder, serial: serial)
                    return nil
                }
            }
        }
    }

    func export(_ remoteFiles: [RemoteFile], to directory: URL) {
        for file in remoteFiles {
            enqueue(TransferItem(kind: .export, name: file.name)) { files, serial in
                try await files.pull(file, to: directory, serial: serial)
            }
        }
    }

    func listFiles(in folder: String) async throws -> [RemoteFile] {
        guard let serial, phase == .ready else { throw AppError.message("Android 启动完成后才能浏览文件。") }
        return try await services.files.list(folder, serial: serial)
    }

    func clearFinishedTransfers() {
        transfers.removeAll(where: \.isFinished)
    }

    func dismissTransfer(_ id: TransferItem.ID) {
        transfers.removeAll { $0.id == id && $0.isFinished }
    }

    private func enqueue(
        _ item: TransferItem,
        work: @escaping @Sendable (any FileTransferring, String) async throws -> URL?
    ) {
        guard let serial, phase == .ready else { return }
        transfers.append(item)
        let previous = transferTask
        let files = services.files
        transferTask = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            setTransfer(item.id, .active)
            do {
                setTransfer(item.id, .done(try await work(files, serial)))
            } catch {
                setTransfer(item.id, .failed(error.localizedDescription))
            }
            if item.kind == .send { remoteFilesRevision += 1 }
        }
    }

    private func setTransfer(_ id: TransferItem.ID, _ state: TransferItem.State) {
        guard let index = transfers.firstIndex(where: { $0.id == id }), !transfers[index].isFinished else { return }
        transfers[index].state = state
    }

    private func failUnfinishedTransfers() {
        for index in transfers.indices where !transfers[index].isFinished {
            transfers[index].state = .failed("设备已停止，操作没有完成。")
        }
    }

    // MARK: - Camera image

    func showInCamera(_ image: CGImage) async {
        camera = CameraFeed(image: image, isWorking: true)
        let payload = await QRCode.contents(of: image)
        do {
            let outcome = try await services.camera.inject(image, into: device)
            camera = CameraFeed(image: image, payload: payload, outcome: outcome)
        } catch {
            camera = CameraFeed(image: image, payload: payload, problem: error.localizedDescription)
        }
    }

    func clearCamera() async {
        do {
            _ = try await services.camera.clear(device)
            camera = CameraFeed()
        } catch {
            camera.problem = error.localizedDescription
        }
    }

    func captureForCamera() async {
        do {
            if let image = try await services.screenCapture.captureRegion() {
                await showInCamera(image)
            }
        } catch {
            camera.problem = error.localizedDescription
        }
    }

    func openLinkInAndroid(_ url: URL) async {
        guard let serial else { return }
        do {
            try await services.files.openLink(url, serial: serial)
        } catch {
            camera.problem = error.localizedDescription
        }
    }
}
