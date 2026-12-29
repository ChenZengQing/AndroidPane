import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Points the emulator's back camera at one PNG per device and swaps that PNG's contents.
struct ImageFileCamera: CameraInjecting {
    /// Matches the 4:3 sensor the emulated camera reports, so the picture is not cropped.
    private static let canvas = CGSize(width: 1280, height: 960)

    func cameraArgument(for device: VirtualDevice) throws -> String {
        let file = Self.file(for: device)
        if !FileManager.default.fileExists(atPath: file.path) {
            try Self.write(Self.compose(nil), to: file)
        }
        return "imagefile:\(file.path)"
    }

    func inject(_ image: CGImage, into device: VirtualDevice) async throws -> CameraInjectionOutcome {
        try Self.write(Self.compose(image), to: Self.file(for: device))
        return .live
    }

    func clear(_ device: VirtualDevice) async throws -> CameraInjectionOutcome {
        try Self.write(Self.compose(nil), to: Self.file(for: device))
        return .live
    }

    static func file(for device: VirtualDevice) -> URL {
        // The emulator treats a space in -camera-back as the end of the path.
        var directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("AndroidPane/camera", isDirectory: true)
        if directory.path.contains(" ") {
            directory = URL(fileURLWithPath: "/tmp/AndroidPane-camera", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(device.avdName).png")
        let legacy = AppPaths.avdDirectory(device.avdName).appendingPathComponent("camera-image.png")
        if !FileManager.default.fileExists(atPath: url.path),
           FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.copyItem(at: legacy, to: url)
        }
        return url
    }

    /// Places the picture on white, because scanners need a quiet zone around the code.
    private static func compose(_ image: CGImage?) -> CGImage? {
        guard let context = CGContext(
            data: nil,
            width: Int(canvas.width),
            height: Int(canvas.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: image == nil ? 0.85 : 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: canvas))
        if let image {
            // The back camera preview crops the right side of this 4:3 frame, so keep the picture in the left half.
            let side = min(canvas.width, canvas.height) * 0.32
            let scale = min(side / CGFloat(image.width), side / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            context.interpolationQuality = scale > 1 ? .none : .high
            context.draw(image, in: CGRect(
                x: canvas.width * 0.08,
                y: (canvas.height - size.height) / 2,
                width: size.width,
                height: size.height
            ))
        }
        return context.makeImage()
    }

    private static func write(_ image: CGImage?, to url: URL) throws {
        let data = NSMutableData()
        guard let image,
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw AppError.message("无法处理这张图片。请换一张再试。")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw AppError.message("无法处理这张图片。请换一张再试。")
        }
        try (data as Data).write(to: url, options: .atomic)
    }
}

enum QRCode {
    /// Reads the code on the Mac first, so the user knows whether Android will be able to.
    static func contents(of image: CGImage) async -> String? {
        await Task.detached {
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr, .microQR, .aztec, .dataMatrix]
            try? VNImageRequestHandler(cgImage: image).perform([request])
            return request.results?.lazy.compactMap(\.payloadStringValue).first
        }.value
    }
}

/// macOS's own crosshair, so capture looks and works like ⇧⌘4.
struct SystemScreenCapture: ScreenCapturing {
    func captureRegion() async throws -> CGImage? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("qr-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = try await ProcessRunner.runAsync(
            executable: URL(fileURLWithPath: "/usr/sbin/screencapture"),
            arguments: ["-i", "-x", "-o", file.path]
        )
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return CGImage.load(from: file)
    }

    static var isPermitted: Bool { CGPreflightScreenCaptureAccess() }

    @discardableResult
    static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }
}

extension CGImage {
    static func load(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
