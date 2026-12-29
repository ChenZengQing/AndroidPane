import AppKit
import Metal
import MetalKit
import SwiftUI

struct FrameImage: @unchecked Sendable {
    var width: Int
    var height: Int
    var rgba: Data
    var uvRotation: UInt32 = 0
}

final class FrameStore: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: FrameImage?
    private var latest: FrameImage?
    private var key: FrameKey?

    struct FrameKey: Equatable {
        var width: Int
        var height: Int
        var rotation: ScreenRotation
    }

    /// Stores the newest frame and returns whether dimensions or rotation changed.
    @discardableResult
    func update(_ frame: FrameImage, rotation: ScreenRotation) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let next = FrameKey(width: frame.width, height: frame.height, rotation: rotation)
        let changed = key != next
        pending = frame
        latest = frame
        key = next
        return changed
    }

    /// Hands out each frame once, so an idle guest costs no texture uploads.
    func takePending() -> FrameImage? {
        lock.lock()
        defer { lock.unlock() }
        let frame = pending
        pending = nil
        return frame
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        pending = nil
        key = nil
        latest = nil
    }

    /// The last frame received, for the still shown while the device is off.
    func latestImage() -> CGImage? {
        lock.lock()
        let frame = latest
        lock.unlock()
        guard let frame, let provider = CGDataProvider(data: frame.rgba as CFData) else { return nil }
        return CGImage(
            width: frame.width,
            height: frame.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: frame.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

final class MetalScreenRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private var pipeline: MTLRenderPipelineState?
    private var texture: MTLTexture?
    private var textureWidth = 0
    private var textureHeight = 0
    private var uvRotation: UInt32 = 0
    let frames = FrameStore()

    init?(device: MTLDevice) {
        self.device = device
        guard let queue = device.makeCommandQueue() else { return nil }
        self.commandQueue = queue
        super.init()
        buildPipeline()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let descriptor = view.currentRenderPassDescriptor,
              let pipeline,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }

        if let frame = frames.takePending() {
            upload(frame)
            uvRotation = frame.uvRotation
        }

        encoder.setRenderPipelineState(pipeline)
        if let texture {
            var rot = uvRotation
            encoder.setVertexBytes(&rot, length: MemoryLayout<UInt32>.size, index: 0)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func upload(_ frame: FrameImage) {
        if texture == nil || textureWidth != frame.width || textureHeight != frame.height {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm,
                width: frame.width,
                height: frame.height,
                mipmapped: false
            )
            descriptor.usage = [.shaderRead]
            texture = device.makeTexture(descriptor: descriptor)
            textureWidth = frame.width
            textureHeight = frame.height
        }
        guard let texture else { return }
        frame.rgba.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, frame.width, frame.height),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: frame.width * 4
            )
        }
    }

    private func buildPipeline() {
        let source = """
        #include <metal_stdlib>
        using namespace metal;

        struct VertexOut {
            float4 position [[position]];
            float2 uv;
        };

        vertex VertexOut vertex_main(uint vid [[vertex_id]], constant uint &rotation [[buffer(0)]]) {
            float2 positions[4] = {
                float2(-1.0, -1.0),
                float2( 1.0, -1.0),
                float2(-1.0,  1.0),
                float2( 1.0,  1.0)
            };
            // The first row is the top of the screen, although the emulator's proto file says otherwise.
            float2 uvs0[4] = { float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0), float2(1.0, 0.0) };
            float2 uvs1[4] = { float2(0.0, 0.0), float2(0.0, 1.0), float2(1.0, 0.0), float2(1.0, 1.0) };
            float2 uvs2[4] = { float2(1.0, 0.0), float2(0.0, 0.0), float2(1.0, 1.0), float2(0.0, 1.0) };
            float2 uvs3[4] = { float2(1.0, 1.0), float2(1.0, 0.0), float2(0.0, 1.0), float2(0.0, 0.0) };
            VertexOut out;
            out.position = float4(positions[vid], 0.0, 1.0);
            if (rotation == 1) {
                out.uv = uvs1[vid];
            } else if (rotation == 2) {
                out.uv = uvs2[vid];
            } else if (rotation == 3) {
                out.uv = uvs3[vid];
            } else {
                out.uv = uvs0[vid];
            }
            return out;
        }

        fragment float4 fragment_main(VertexOut in [[stage_in]], texture2d<float> tex [[texture(0)]]) {
            constexpr sampler s(address::clamp_to_edge, filter::linear);
            return tex.sample(s, in.uv);
        }
        """
        do {
            let library = try device.makeLibrary(source: source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "vertex_main")
            descriptor.fragmentFunction = library.makeFunction(name: "fragment_main")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            NSLog("Metal pipeline error: \(error)")
        }
    }
}

final class InteractiveMetalView: MTKView {
    var onTouch: ((CGPoint, Bool) -> Void)?
    var onKey: ((NSEvent) -> Void)?
    var onPaste: (() -> Void)?
    var onCopy: (() -> Void)?
    var onCut: (() -> Void)?
    var onSelectAll: (() -> Void)?
    var guestSize = CGSize.zero
    var touchRotation: ScreenRotation = .portrait

    override var acceptsFirstResponder: Bool { onKey != nil }

    /// The first click on an inactive window reaches Android instead of only activating the window.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { onTouch == nil ? nil : super.hitTest(point) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if acceptsFirstResponder { window?.makeFirstResponder(self) }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        sendTouch(event, pressed: true)
    }

    override func mouseDragged(with event: NSEvent) {
        sendTouch(event, pressed: true)
    }

    override func mouseUp(with event: NSEvent) {
        sendTouch(event, pressed: false)
    }

    override func keyDown(with event: NSEvent) {
        onKey?(event)
    }

    @objc func paste(_ sender: Any?) {
        onPaste?()
    }

    @objc func copy(_ sender: Any?) {
        onCopy?()
    }

    @objc func cut(_ sender: Any?) {
        onCut?()
    }

    override func selectAll(_ sender: Any?) {
        onSelectAll?()
    }

    private func sendTouch(_ event: NSEvent, pressed: Bool) {
        guard let point = guestPoint(from: convert(event.locationInWindow, from: nil)) else { return }
        onTouch?(point, pressed)
    }

    func guestPoint(from viewPoint: CGPoint) -> CGPoint? {
        let size = guestSize
        guard size.width > 0, size.height > 0 else { return nil }
        let viewSize = bounds.size
        guard viewSize.width > 0, viewSize.height > 0 else { return nil }
        let sx = min(max(viewPoint.x / viewSize.width, 0), 1)
        let sy = min(max(1 - viewPoint.y / viewSize.height, 0), 1)
        let nx: CGFloat
        let ny: CGFloat
        switch touchRotation {
        case .portrait:
            nx = sx; ny = sy
        case .landscape:
            nx = 1 - sy; ny = sx
        case .reversePortrait:
            nx = 1 - sx; ny = 1 - sy
        case .reverseLandscape:
            nx = sy; ny = 1 - sx
        }
        return CGPoint(
            x: min(max(nx * size.width, 0), size.width - 1),
            y: min(max(ny * size.height, 0), size.height - 1)
        )
    }
}

/// Without input handlers this is a passive preview that lets clicks through.
struct MetalScreenView: NSViewRepresentable {
    var renderer: MetalScreenRenderer
    var framesPerSecond: Int
    var frameSize = CGSize.zero
    var touchRotation: ScreenRotation = .portrait
    var onTouch: ((CGPoint, Bool) -> Void)?
    var onKey: ((NSEvent) -> Void)?
    var onPaste: (() -> Void)?
    var onCopy: (() -> Void)?
    var onCut: (() -> Void)?
    var onSelectAll: (() -> Void)?

    func makeNSView(context: Context) -> InteractiveMetalView {
        let view = InteractiveMetalView(frame: .zero, device: renderer.device)
        view.delegate = renderer
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        bind(view)
        return view
    }

    func updateNSView(_ nsView: InteractiveMetalView, context: Context) {
        bind(nsView)
    }

    private func bind(_ view: InteractiveMetalView) {
        view.preferredFramesPerSecond = framesPerSecond
        view.guestSize = frameSize
        view.touchRotation = touchRotation
        view.onTouch = onTouch
        view.onKey = onKey
        view.onPaste = onPaste
        view.onCopy = onCopy
        view.onCut = onCut
        view.onSelectAll = onSelectAll
    }
}
