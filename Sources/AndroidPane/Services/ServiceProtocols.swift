import CoreGraphics
import Foundation

// The UI talks only to these protocols. Replace a member of `AppServices` to change a backend without touching a view.

typealias ProgressHandler = @Sendable (SetupProgress) -> Void

/// Where the list of devices is kept.
protocol DeviceRepository: Sendable {
    func load() throws -> [VirtualDevice]
    func save(_ devices: [VirtualDevice]) throws
}

/// The Google tools and system images on disk.
protocol SDKProviding: Sendable {
    var toolsAreInstalled: Bool { get }
    func installTools(progress: @escaping ProgressHandler) async throws
    func isInstalled(_ image: SystemImage) -> Bool
    func installedSize(of image: SystemImage) async -> Int64?
    func install(_ image: SystemImage, progress: @escaping ProgressHandler) async throws
    func remove(_ image: SystemImage) async throws
}

/// The emulator's per-device files. Every device has its own AVD folder, so devices never share a disk or a snapshot.
protocol DeviceProvisioning: Sendable {
    func exists(_ device: VirtualDevice) -> Bool
    func create(_ device: VirtualDevice) async throws
    func applyConfiguration(of device: VirtualDevice) throws
    func clone(_ source: VirtualDevice, to copy: VirtualDevice) async throws
    func delete(_ device: VirtualDevice) async throws
    func clearSnapshot(of device: VirtualDevice) async throws
    func resetData(of device: VirtualDevice) async throws
    func diskUsage(of device: VirtualDevice) async -> Int64?
    func snapshotUsage(of device: VirtualDevice) async -> Int64?
}

/// Console and gRPC ports for one running emulator.
struct PortLease: Hashable, Sendable {
    /// Even; adb uses the next port up.
    let console: UInt16
    let grpc: UInt16
}

protocol PortAllocating: Sendable {
    func lease() throws -> PortLease
    func release(_ lease: PortLease)
}

struct RemoteFile: Identifiable, Hashable, Sendable {
    var id: String { path }
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64
    let modified: Date
}

/// Files and apps on one running device, addressed by its adb serial.
protocol FileTransferring: Sendable {
    func list(_ path: String, serial: String) async throws -> [RemoteFile]
    func push(_ file: URL, to directory: String, serial: String) async throws
    func pull(_ file: RemoteFile, to directory: URL, serial: String) async throws -> URL
    func installApp(_ apk: URL, serial: String) async throws
    func openLink(_ url: URL, serial: String) async throws
}

enum CameraInjectionOutcome: Equatable, Sendable {
    /// The camera shows the new image the next time an app opens it.
    case live
    /// The image is stored, and the camera shows it after the device restarts.
    case needsRestart
}

/// Feeds a still image to the emulated back camera. The Mac's own camera is never used.
protocol CameraInjecting: Sendable {
    /// The `-camera-back` value for this device. Called right before each start.
    func cameraArgument(for device: VirtualDevice) throws -> String
    func inject(_ image: CGImage, into device: VirtualDevice) async throws -> CameraInjectionOutcome
    func clear(_ device: VirtualDevice) async throws -> CameraInjectionOutcome
}

/// Lets the user grab part of the Mac's screen.
protocol ScreenCapturing: Sendable {
    /// Returns nil when the user cancels.
    func captureRegion() async throws -> CGImage?
}

struct AppServices: Sendable {
    var devices: any DeviceRepository
    var sdk: any SDKProviding
    var provisioning: any DeviceProvisioning
    var ports: any PortAllocating
    var files: any FileTransferring
    var camera: any CameraInjecting
    var screenCapture: any ScreenCapturing

    static let live = AppServices(
        devices: JSONDeviceRepository(),
        sdk: SDKInstaller(),
        provisioning: AVDProvisioner(),
        ports: PortAllocator(),
        files: ADBFileTransfer(),
        camera: ImageFileCamera(),
        screenCapture: SystemScreenCapture()
    )
}
