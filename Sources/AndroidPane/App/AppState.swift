import AppKit
import Observation

enum SetupState: Equatable {
    case checking
    case needsConsent
    case installing(SetupProgress)
    case failed(String)
    case ready
}

enum Preferences {
    static let stopWhenWindowCloses = "stopWhenWindowCloses"
    static let resumeOnLaunch = "resumeOnLaunch"
    static let showNavigationBar = "showNavigationBar"
    static let requireTouchIDForFingerprint = "requireTouchIDForFingerprint"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            stopWhenWindowCloses: true,
            resumeOnLaunch: true,
            showNavigationBar: true,
            requireTouchIDForFingerprint: true
        ])
    }
}

/// The device library: what exists, what is running, and what is being downloaded.
@MainActor
@Observable
final class AppState {
    private(set) var setup: SetupState = .checking
    private(set) var devices: [VirtualDevice] = []
    private(set) var images: [SystemImage.ID: ImageState] = [:]
    /// Devices whose files are still being made.
    private(set) var provisioning: [VirtualDevice.ID: SetupProgress] = [:]
    private(set) var provisioningFailures: [VirtualDevice.ID: String] = [:]
    private(set) var diskUsage: [VirtualDevice.ID: Int64] = [:]
    private(set) var snapshotUsage: [VirtualDevice.ID: Int64] = [:]
    private(set) var playLicenseAccepted = InstallStateStore.load().playLicenseAccepted == true

    var selection: SidebarItem?
    /// A device window the manager should open as soon as it can.
    var windowRequest: VirtualDevice.ID?
    var errorMessage: String?

    private let services: AppServices
    private var sessions: [VirtualDevice.ID: DeviceSession] = [:]
    @ObservationIgnored private var hasBootstrapped = false
    @ObservationIgnored private var setupTask: Task<Void, Never>?
    @ObservationIgnored private var provisioningTasks: [VirtualDevice.ID: Task<Void, Never>] = [:]
    /// sdkmanager locks the SDK folder, so installs run one after another.
    @ObservationIgnored private var installQueue: Task<Void, Never>?
    @ObservationIgnored private var imageInstallTasks: [SystemImage.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var initialSetupImageID: SystemImage.ID?
    @ObservationIgnored private var isTerminating = false

    init(services: AppServices = .live) {
        self.services = services
    }

    // MARK: - First launch

    func bootstrap() {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        do {
            devices = try services.devices.load()
        } catch {
            setup = .failed("无法读取设备列表。\n\n\(error.localizedDescription)")
            return
        }
        guard services.sdk.toolsAreInstalled else {
            setup = .needsConsent
            return
        }
        finishSetup()
    }

    func acceptAndInstall(_ image: SystemImage) {
        var state = InstallStateStore.load()
        state.licensesAccepted = true
        InstallStateStore.save(state)
        if image.hasPlayStore { acceptPlayLicense() }
        setup = .installing(SetupProgress(title: "安装模拟器引擎（1/2）", detail: "准备下载", fraction: nil))
        setupTask = Task {
            do {
                try await services.sdk.installTools { progress in
                    Task { @MainActor in
                        if case .installing = self.setup { self.setup = .installing(progress) }
                    }
                }
                finishSetup()
                if devices.isEmpty {
                    if images[image.id]?.isInstalled != true {
                        initialSetupImageID = image.id
                    }
                    var draft = DeviceDraft(name: "我的 Android", imageID: image.id)
                    draft.performance = PerformancePreset.defaultConfig()
                    create(draft, startWhenReady: true)
                }
            } catch {
                initialSetupImageID = nil
                if Task.isCancelled { return }
                setup = .failed(error.localizedDescription)
            }
        }
    }

    func cancelSetup() {
        setupTask?.cancel()
        setupTask = nil
        initialSetupImageID = nil
        setup = .needsConsent
    }

    func retrySetup() {
        hasBootstrapped = false
        setup = .checking
        bootstrap()
    }

    private func finishSetup() {
        setup = .ready
        for image in SystemImage.catalog {
            images[image.id] = services.sdk.isInstalled(image) ? .installed(bytes: nil) : .notInstalled
        }
        for device in devices where !services.provisioning.exists(device) {
            provisioningFailures[device.id] = "这台设备上次没有创建完成。"
        }
        saveDevices()
        selection = selection ?? devices.first.map { .device($0.id) } ?? .images
        refreshSizes()

        let resumable = devices.filter(\.resumeOnLaunch)
        updateDevices { $0.resumeOnLaunch = false }
        if UserDefaults.standard.bool(forKey: Preferences.resumeOnLaunch) {
            for device in resumable where canStart(device) { start(device.id) }
        }
    }

    // MARK: - Reading

    func device(_ id: VirtualDevice.ID) -> VirtualDevice? { devices.first { $0.id == id } }

    func session(for id: VirtualDevice.ID) -> DeviceSession? {
        if let session = sessions[id] { return session }
        guard let device = device(id) else { return nil }
        let session = DeviceSession(device: device, services: services)
        session.onLaunched = { [weak self] in self?.deviceLaunched(id) }
        sessions[id] = session
        return session
    }

    /// Does not create a session, so it is safe to call for every row of a list.
    func phase(of id: VirtualDevice.ID) -> DevicePhase { sessions[id]?.phase ?? .stopped }

    func canStart(_ device: VirtualDevice) -> Bool {
        provisioning[device.id] == nil && provisioningFailures[device.id] == nil
            && images[device.imageID]?.isInstalled == true && !phase(of: device.id).isActive
    }

    var activeDevices: [VirtualDevice] { devices.filter { phase(of: $0.id).isActive } }

    func devices(using image: SystemImage) -> [VirtualDevice] { devices.filter { $0.imageID == image.id } }

    // MARK: - Running devices

    func start(_ id: VirtualDevice.ID) {
        guard let device = device(id), canStart(device), let session = session(for: id) else { return }
        do {
            try services.provisioning.applyConfiguration(of: device)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        session.update(device)
        session.start()
        windowRequest = id
    }

    func stop(_ id: VirtualDevice.ID) {
        guard let session = sessions[id] else { return }
        Task {
            await session.stop()
            refreshDiskUsage(of: id)
        }
    }

    func restart(_ id: VirtualDevice.ID) {
        guard let session = sessions[id] else { return }
        Task {
            await session.stop()
            start(id)
        }
    }

    func deviceWindowClosed(_ id: VirtualDevice.ID) {
        guard !isTerminating, UserDefaults.standard.bool(forKey: Preferences.stopWhenWindowCloses) else { return }
        stop(id)
    }

    private func deviceLaunched(_ id: VirtualDevice.ID) {
        updateDevice(id) {
            $0.lastUsedAt = Date()
            $0.eraseOnNextStart = false
        }
        if let device = device(id) { sessions[id]?.update(device) }
    }

    func prepareToTerminate() async {
        isTerminating = true
        let running = Set(activeDevices.map(\.id))
        updateDevices { $0.resumeOnLaunch = running.contains($0.id) }
        setupTask?.cancel()
        installQueue?.cancel()
        provisioningTasks.values.forEach { $0.cancel() }
        await withTaskGroup(of: Void.self) { group in
            for session in sessions.values {
                group.addTask { await session.stop() }
            }
        }
    }

    // MARK: - Managing devices

    func suggestedName() -> String {
        let names = Set(devices.map(\.name))
        return (1...).lazy.map { "Android \($0)" }.first { !names.contains($0) }!
    }

    func create(_ draft: DeviceDraft, startWhenReady: Bool) {
        let id = UUID()
        let device = VirtualDevice(
            id: id,
            name: draft.trimmedName,
            avdName: VirtualDevice.newAVDName(for: id),
            imageID: draft.imageID,
            hardware: draft.hardware,
            performance: draft.performance
        )
        devices.append(device)
        saveDevices()
        selection = .device(id)
        provision(device, startWhenReady: startWhenReady)
    }

    func retryProvisioning(_ id: VirtualDevice.ID) {
        guard let device = device(id) else { return }
        provision(device, startWhenReady: false)
    }

    private func provision(_ device: VirtualDevice, startWhenReady: Bool) {
        guard let image = device.image else { return }
        provisioningFailures[device.id] = nil
        let isInitialImage = initialSetupImageID == image.id && images[image.id]?.isInstalled != true
        provisioning[device.id] = isInitialImage
            ? SetupProgress(title: "下载系统镜像（2/2）", detail: image.fullTitle, fraction: nil)
            : SetupProgress(title: "准备创建", detail: image.fullTitle, fraction: nil)
        let install = images[image.id]?.isInstalled == true ? nil : self.install(image)
        provisioningTasks[device.id] = Task {
            do {
                await install?.value
                try Task.checkCancellation()
                guard images[image.id]?.isInstalled == true else {
                    if case .failed(let message) = images[image.id] { throw AppError.message(message) }
                    throw AppError.message("系统镜像没有下载完成。")
                }
                provisioning[device.id] = SetupProgress(title: "正在创建设备", detail: image.fullTitle, fraction: nil)
                try await services.provisioning.create(device)
                provisioning[device.id] = nil
                refreshDiskUsage(of: device.id)
                if startWhenReady { start(device.id) }
            } catch {
                provisioning[device.id] = nil
                if Task.isCancelled { return }
                provisioningFailures[device.id] = error.localizedDescription
            }
        }
    }

    /// Returns true when the change waits for the next start.
    @discardableResult
    func save(_ draft: DeviceDraft, to id: VirtualDevice.ID) -> Bool {
        guard let old = device(id) else { return false }
        let storageChanged = old.performance.storageGB != draft.performance.storageGB
        updateDevice(id) {
            $0.name = draft.trimmedName
            $0.hardware = draft.hardware
            $0.performance = draft.performance
            if storageChanged { $0.eraseOnNextStart = true }
        }
        guard let updated = device(id) else { return false }
        if phase(of: id).isActive { return true }
        do {
            try services.provisioning.applyConfiguration(of: updated)
            sessions[id]?.update(updated)
        } catch {
            errorMessage = error.localizedDescription
        }
        return false
    }

    func rename(_ id: VirtualDevice.ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        updateDevice(id) { $0.name = name }
    }

    func clone(_ id: VirtualDevice.ID) {
        guard let source = device(id), !phase(of: id).isActive else { return }
        var copy = source
        copy.id = UUID()
        copy.name = copyName(of: source.name)
        copy.avdName = VirtualDevice.newAVDName(for: copy.id)
        copy.createdAt = Date()
        copy.lastUsedAt = nil
        copy.resumeOnLaunch = false
        let index = devices.firstIndex { $0.id == id }.map { $0 + 1 } ?? devices.endIndex
        devices.insert(copy, at: index)
        provisioning[copy.id] = SetupProgress(title: "正在克隆", detail: "来自“\(source.name)”", fraction: nil)
        selection = .device(copy.id)
        Task { [copy] in
            do {
                try await services.provisioning.clone(source, to: copy)
                provisioning[copy.id] = nil
                saveDevices()
                refreshDiskUsage(of: copy.id)
            } catch {
                provisioning[copy.id] = nil
                forget(copy.id)
                errorMessage = "无法克隆“\(source.name)”。\n\(error.localizedDescription)"
            }
        }
    }

    func clearSnapshot(_ id: VirtualDevice.ID) {
        guard let device = device(id), !phase(of: id).isActive else { return }
        Task {
            do {
                try await services.provisioning.clearSnapshot(of: device)
                refreshDiskUsage(of: id)
            } catch {
                errorMessage = "无法清理“\(device.name)”的快照。\n\(error.localizedDescription)"
            }
        }
    }

    func resetData(_ id: VirtualDevice.ID) {
        guard let device = device(id), !phase(of: id).isActive else { return }
        Task {
            do {
                try await services.provisioning.resetData(of: device)
                updateDevice(id) {
                    $0.eraseOnNextStart = true
                    $0.lastUsedAt = nil
                }
                if let updated = self.device(id) { sessions[id]?.update(updated) }
                refreshDiskUsage(of: id)
            } catch {
                errorMessage = "无法重置“\(device.name)”的数据。\n\(error.localizedDescription)"
            }
        }
    }

    func delete(_ id: VirtualDevice.ID) {
        guard let device = device(id) else { return }
        let session = sessions[id]
        let pending = provisioningTasks[id]
        pending?.cancel()
        Task {
            await pending?.value
            await session?.stop()
            do {
                try await services.provisioning.delete(device)
                forget(id)
            } catch {
                errorMessage = "无法删除“\(device.name)”。\n\(error.localizedDescription)"
            }
        }
    }

    private func forget(_ id: VirtualDevice.ID) {
        let index = devices.firstIndex { $0.id == id } ?? 0
        devices.removeAll { $0.id == id }
        sessions[id] = nil
        provisioning[id] = nil
        provisioningFailures[id] = nil
        provisioningTasks[id] = nil
        diskUsage[id] = nil
        snapshotUsage[id] = nil
        if selection == .device(id) {
            selection = devices.isEmpty ? .images : .device(devices[min(index, devices.count - 1)].id)
        }
        saveDevices()
    }

    private func copyName(of name: String) -> String {
        let names = Set(devices.map(\.name))
        let first = "\(name) 副本"
        if !names.contains(first) { return first }
        return (2...).lazy.map { "\(first) \($0)" }.first { !names.contains($0) }!
    }

    // MARK: - System images

    func acceptPlayLicense() {
        playLicenseAccepted = true
        var state = InstallStateStore.load()
        state.playLicenseAccepted = true
        InstallStateStore.save(state)
    }

    @discardableResult
    func install(_ image: SystemImage) -> Task<Void, Never> {
        if images[image.id]?.isBusy == true, let existing = imageInstallTasks[image.id] { return existing }
        images[image.id] = .waiting
        let previous = installQueue
        let task = Task {
            await previous?.value
            defer {
                imageInstallTasks[image.id] = nil
                if initialSetupImageID == image.id { initialSetupImageID = nil }
            }
            guard !Task.isCancelled else {
                images[image.id] = .notInstalled
                return
            }
            do {
                try await services.sdk.install(image) { progress in
                    Task { @MainActor in self.report(progress, for: image) }
                }
                images[image.id] = .installed(bytes: nil)
                refreshSize(of: image)
            } catch {
                images[image.id] = Task.isCancelled ? .notInstalled : .failed(error.localizedDescription)
            }
        }
        imageInstallTasks[image.id] = task
        installQueue = task
        return task
    }

    func cancelInstall(_ image: SystemImage) {
        let task = imageInstallTasks[image.id]
        imageInstallTasks[image.id] = nil
        task?.cancel()
        if initialSetupImageID == image.id { initialSetupImageID = nil }
        images[image.id] = .notInstalled
        for device in devices(using: image) where provisioning[device.id] != nil {
            provisioningTasks[device.id]?.cancel()
            provisioningTasks[device.id] = nil
            provisioning[device.id] = nil
            provisioningFailures[device.id] = "已取消下载 \(image.fullTitle)。"
        }
    }

    private func report(_ progress: SetupProgress, for image: SystemImage) {
        guard images[image.id]?.isBusy == true else { return }
        let displayed: SetupProgress
        if initialSetupImageID == image.id {
            let detail = progress.detail.isEmpty ? image.fullTitle : "\(image.fullTitle) · \(progress.detail)"
            displayed = SetupProgress(title: "下载系统镜像（2/2）", detail: detail, fraction: progress.fraction)
        } else {
            displayed = progress
        }
        images[image.id] = .installing(displayed)
        for device in devices(using: image) where provisioning[device.id] != nil {
            provisioning[device.id] = displayed
        }
    }

    func remove(_ image: SystemImage) {
        guard devices(using: image).isEmpty else { return }
        Task {
            do {
                try await services.sdk.remove(image)
                images[image.id] = .notInstalled
            } catch {
                errorMessage = "无法移除 \(image.fullTitle)。\n\(error.localizedDescription)"
            }
        }
    }

    // MARK: - Storage

    private func refreshSizes() {
        for image in SystemImage.catalog where images[image.id]?.isInstalled == true { refreshSize(of: image) }
        for device in devices { refreshDiskUsage(of: device.id) }
    }

    private func refreshSize(of image: SystemImage) {
        Task {
            let bytes = await services.sdk.installedSize(of: image)
            if images[image.id]?.isInstalled == true { images[image.id] = .installed(bytes: bytes) }
        }
    }

    private func refreshDiskUsage(of id: VirtualDevice.ID) {
        guard let device = device(id) else { return }
        Task {
            diskUsage[id] = await services.provisioning.diskUsage(of: device)
            snapshotUsage[id] = await services.provisioning.snapshotUsage(of: device)
        }
    }

    private func updateDevice(_ id: VirtualDevice.ID, _ change: (inout VirtualDevice) -> Void) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        change(&devices[index])
        saveDevices()
    }

    private func updateDevices(_ change: (inout VirtualDevice) -> Void) {
        for index in devices.indices { change(&devices[index]) }
        saveDevices()
    }

    private func saveDevices() {
        do {
            try services.devices.save(devices)
        } catch {
            errorMessage = "无法保存设备列表。\n\(error.localizedDescription)"
        }
    }
}

enum SidebarItem: Hashable {
    case device(VirtualDevice.ID)
    case images
}
