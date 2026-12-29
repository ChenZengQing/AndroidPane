import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum DevicePanel: Hashable {
    case files, scan
}

/// What the menu bar can do to the front device window.
struct DeviceWindowActions {
    let acceptsInput: Bool
    let press: (String) -> Void
    let rotate: () -> Void
    let takeScreenshot: () -> Void
    let triggerFingerprint: () -> Void
    let toggle: (DevicePanel) -> Void
    let showSettings: () -> Void
}

struct DeviceWindow: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let id: VirtualDevice.ID?

    var body: some View {
        if let id, let device = app.device(id), let session = app.session(for: id) {
            DeviceWindowContent(device: device, session: session)
        } else {
            Color.clear
                .frame(width: 320, height: 480)
                .onAppear { dismiss() }
        }
    }
}

private struct DeviceWindowContent: View {
    private static let panelWidth: CGFloat = 310
    private static let panelTotalWidth: CGFloat = panelWidth + 1

    @Environment(AppState.self) private var app
    let device: VirtualDevice
    let session: DeviceSession
    @State private var panel: DevicePanel?
    @State private var lockedScreenWidth: CGFloat?
    @State private var editing: VirtualDevice?
    @State private var windowController = DeviceWindowController()
    @AppStorage(Preferences.showNavigationBar) private var showNavigationBar = true

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                DeviceScreen(session: session)
                if showNavigationBar {
                    NavigationBar(session: session)
                }
            }
            .frame(
                minWidth: lockedScreenWidth ?? 280,
                idealWidth: lockedScreenWidth ?? idealSize.width,
                maxWidth: lockedScreenWidth ?? .infinity,
                minHeight: 480, idealHeight: idealSize.height, maxHeight: .infinity
            )
            .background(.black)

            if let activePanel = panel {
                Divider()
                Group {
                    switch activePanel {
                    case .files: FilePanel(session: session)
                    case .scan: ScanPanel(session: session)
                    }
                }
                .frame(width: Self.panelWidth)
                .frame(maxHeight: .infinity)
                .background(.windowBackground)
            }
        }
        .navigationTitle(device.name)
        .navigationSubtitle(session.phase == .ready ? (device.image?.title ?? "") : session.phase.title)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                ControlGroup {
                    Button("截屏", systemImage: "camera") { session.takeScreenshot() }
                        .disabled(!session.hasFrame)
                        .help("截屏（⇧⌘S）")
                    Button(
                        session.isLandscape ? "切回竖屏" : "切到横屏",
                        systemImage: session.isLandscape ? "rotate.left" : "rotate.right"
                    ) { session.rotate() }
                        .disabled(!session.phase.acceptsInput)
                        .help(session.isLandscape ? "切回竖屏（⇧⌘L）" : "切到横屏（⇧⌘L）")
                    Button("指纹验证", systemImage: "touchid") { session.triggerFingerprint() }
                        .disabled(!session.phase.acceptsInput)
                        .help("指纹验证 / Touch ID（⇧⌘T）")
                }
                .labelStyle(.iconOnly)
                panelButton("文件传输", systemImage: "arrow.up.arrow.down", panel: .files)
                panelButton("扫描二维码图片", systemImage: "qrcode.viewfinder", panel: .scan)
                Button("设备设置", systemImage: "slider.horizontal.3") { editing = device }
                    .labelStyle(.iconOnly)
                    .help("设备设置")
            }
        }
        .sheet(item: $editing) { DeviceSettingsSheet(device: $0) }
        .background(DeviceWindowAnchor(controller: windowController) { screen in
            Self.idealSize(for: device.hardware.aspectRatio, screen: screen, showNavigationBar: showNavigationBar)
        })
        .onChange(of: showNavigationBar) { wasShown, isShown in
            guard wasShown != isShown else { return }
            windowController.adjustHeight(
                by: isShown ? NavigationBar.height : -NavigationBar.height,
                ratio: currentAspectRatio,
                showNavigationBar: isShown,
                lockAspectRatio: panel == nil
            )
        }
        .onChange(of: session.frameSize) { oldSize, newSize in
            guard oldSize.width > 0, oldSize.height > 0, newSize.width > 0, newSize.height > 0 else { return }
            let wasPortrait = oldSize.width < oldSize.height
            let isPortrait = newSize.width < newSize.height
            guard wasPortrait != isPortrait else { return }
            let ratio = newSize.width / newSize.height
            let panelWidth: CGFloat = panel != nil ? Self.panelTotalWidth : 0
            let fitted = windowController.resizeForOrientation(ratio: ratio, showNavigationBar: showNavigationBar, panelWidth: panelWidth)
            if panel != nil {
                lockedScreenWidth = fitted
            }
        }
        .background(WindowCloseObserver { app.deviceWindowClosed(device.id) })
        .focusedSceneValue(\.deviceWindow, DeviceWindowActions(
            acceptsInput: session.phase.acceptsInput,
            press: { session.press($0) },
            rotate: { session.rotate() },
            takeScreenshot: { session.takeScreenshot() },
            triggerFingerprint: { session.triggerFingerprint() },
            toggle: { toggle($0) },
            showSettings: { editing = device }
        ))
    }

    private var currentAspectRatio: CGFloat {
        if session.frameSize.width > 0, session.frameSize.height > 0 {
            return session.frameSize.width / session.frameSize.height
        }
        return device.hardware.aspectRatio
    }

    private var idealSize: CGSize {
        Self.idealSize(for: currentAspectRatio, screen: NSScreen.main, showNavigationBar: showNavigationBar)
    }

    static func idealSize(for ratio: CGFloat, screen: NSScreen?, showNavigationBar: Bool) -> CGSize {
        let safeRatio = ratio > 0 ? ratio : 9.0 / 20.0
        let navHeight: CGFloat = showNavigationBar ? NavigationBar.height : 0
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        // Reserve room for the title bar / toolbar and a small vertical margin.
        let maxScreenHeight = max(480, visible.height - 56 - navHeight - 40)
        let maxScreenWidth = max(280, visible.width * 0.85)
        if safeRatio < 1 {
            let height = min(1000, maxScreenHeight, maxScreenWidth / safeRatio)
            return CGSize(width: round(height * safeRatio), height: round(height + navHeight))
        } else {
            let width = min(1080, maxScreenWidth, maxScreenHeight * safeRatio)
            return CGSize(width: round(width), height: round(width / safeRatio + navHeight))
        }
    }

    private func panelButton(_ title: String, systemImage: String, panel target: DevicePanel) -> some View {
        Toggle(title, systemImage: systemImage, isOn: Binding(
            get: { panel == target },
            set: { _ in toggle(target) }
        ))
        .labelStyle(.iconOnly)
        .help(title)
    }

    private func toggle(_ target: DevicePanel) {
        let wasOpen = panel != nil
        let next: DevicePanel? = panel == target ? nil : target
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if !wasOpen && next != nil {
                lockedScreenWidth = windowController.expandForPanel(width: Self.panelTotalWidth)
                panel = next
            } else if wasOpen && next == nil {
                lockedScreenWidth = nil
                panel = nil
                windowController.collapsePanel(ratio: currentAspectRatio, showNavigationBar: showNavigationBar)
            } else {
                panel = next
            }
        }
    }
}

@MainActor
private final class DeviceWindowController {
    weak var window: NSWindow?
    private var expandedDeltaWidth: CGFloat?
    private var shiftedLeftBy: CGFloat = 0

    func applyAspectRatio(ratio: CGFloat, showNavigationBar: Bool) {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        let content = DeviceWindowContent.idealSize(for: ratio, screen: window.screen ?? NSScreen.main, showNavigationBar: showNavigationBar)
        let chromeHeight = max(0, (window.contentView?.bounds.height ?? 0) - window.contentLayoutRect.height)
        window.contentAspectRatio = CGSize(width: content.width, height: content.height + chromeHeight)
    }

    func releaseAspectRatio() {
        guard let window else { return }
        window.contentAspectRatio = .zero
        window.contentResizeIncrements = NSSize(width: 1, height: 1)
    }

    @discardableResult
    func expandForPanel(width: CGFloat) -> CGFloat? {
        guard let window, !window.styleMask.contains(.fullScreen) else { return nil }
        releaseAspectRatio()
        let oldFrame = window.frame
        var newFrame = oldFrame
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame
        let maxWidth = visible.map { max(oldFrame.width, $0.width) } ?? (oldFrame.width + width)
        newFrame.size.width = min(maxWidth, oldFrame.width + width)
        if let visible, newFrame.maxX > visible.maxX {
            let shift = min(newFrame.maxX - visible.maxX, newFrame.origin.x - visible.minX)
            newFrame.origin.x -= shift
        }
        expandedDeltaWidth = newFrame.width - oldFrame.width
        shiftedLeftBy = oldFrame.origin.x - newFrame.origin.x
        // Defer display until the next CA commit so the window resize and SwiftUI panel render atomically.
        window.setFrame(newFrame, display: false, animate: false)
        return max(280, newFrame.width - width)
    }

    func collapsePanel(ratio: CGFloat, showNavigationBar: Bool) {
        guard let window, !window.styleMask.contains(.fullScreen), let delta = expandedDeltaWidth else { return }
        var frame = window.frame
        frame.size.width = max(280, frame.width - delta)
        frame.origin.x += shiftedLeftBy
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            if frame.maxX > visible.maxX { frame.origin.x = visible.maxX - frame.width }
            if frame.origin.x < visible.minX { frame.origin.x = visible.minX }
        }
        expandedDeltaWidth = nil
        shiftedLeftBy = 0
        window.setFrame(frame, display: false, animate: false)
        applyAspectRatio(ratio: ratio, showNavigationBar: showNavigationBar)
    }

    func adjustHeight(by delta: CGFloat, ratio: CGFloat, showNavigationBar: Bool, lockAspectRatio: Bool) {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        releaseAspectRatio()
        var frame = window.frame
        let newHeight = max(480, frame.height + delta)
        let appliedDelta = newHeight - frame.height
        if abs(appliedDelta) > 0.5 {
            frame.origin.y -= appliedDelta
            frame.size.height = newHeight
            if let visible = (window.screen ?? NSScreen.main)?.visibleFrame, frame.origin.y < visible.minY {
                frame.origin.y = visible.minY
            }
            window.setFrame(frame, display: true, animate: true)
        }
        if lockAspectRatio {
            applyAspectRatio(ratio: ratio, showNavigationBar: showNavigationBar)
        }
    }

    func resizeForOrientation(ratio: CGFloat, showNavigationBar: Bool, panelWidth: CGFloat) -> CGFloat? {
        guard let window, !window.styleMask.contains(.fullScreen) else { return nil }
        releaseAspectRatio()
        let screen = window.screen ?? NSScreen.main
        let content = DeviceWindowContent.idealSize(for: ratio, screen: screen, showNavigationBar: showNavigationBar)
        let chromeHeight = max(0, (window.contentView?.bounds.height ?? 0) - window.contentLayoutRect.height)
        let visible = screen?.visibleFrame
        let maxTotalWidth = visible.map { $0.width * 0.92 } ?? (content.width + panelWidth)
        let screenWidth = min(content.width, max(280, maxTotalWidth - panelWidth))
        let totalWidth = screenWidth + panelWidth
        let totalHeight = content.height + chromeHeight
        let oldFrame = window.frame
        var newFrame = CGRect(
            x: round(oldFrame.midX - totalWidth / 2),
            y: round(oldFrame.midY - totalHeight / 2),
            width: round(totalWidth),
            height: round(totalHeight)
        )
        if let visible {
            newFrame.origin.x = min(max(newFrame.origin.x, visible.minX), visible.maxX - newFrame.width)
            newFrame.origin.y = min(max(newFrame.origin.y, visible.minY), visible.maxY - newFrame.height)
        }
        if panelWidth > 0 {
            expandedDeltaWidth = panelWidth
            shiftedLeftBy = 0
        }
        window.setFrame(newFrame, display: true, animate: false)
        if panelWidth == 0 {
            window.contentAspectRatio = CGSize(width: content.width, height: content.height + chromeHeight)
        }
        return screenWidth
    }
}

private struct DeviceWindowAnchor: NSViewRepresentable {
    let controller: DeviceWindowController
    let targetSize: (NSScreen?) -> CGSize

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.controller = controller
        view.targetSize = targetSize
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.controller = controller
        view.targetSize = targetSize
        if view.controller?.window == nil {
            view.controller?.window = view.window
        }
    }

    final class AnchorView: NSView {
        weak var controller: DeviceWindowController?
        var targetSize: ((NSScreen?) -> CGSize)?
        private var didApply = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            controller?.window = window
            guard !didApply, let window else { return }
            didApply = true
            DispatchQueue.main.async { [weak self, weak window] in
                guard let window, let target = self?.targetSize?(window.screen ?? NSScreen.main) else { return }
                let chromeHeight = max(0, (window.contentView?.bounds.height ?? 0) - window.contentLayoutRect.height)
                let contentSize = CGSize(width: target.width, height: target.height + chromeHeight)
                window.setContentSize(contentSize)
                window.contentAspectRatio = contentSize
                window.center()
            }
        }
    }
}

private struct NavigationBar: View {
    static let height: CGFloat = 44
    let session: DeviceSession

    var body: some View {
        HStack(spacing: 0) {
            button("返回", systemImage: "chevron.backward", key: KeyMapping.back)
            button("主屏幕", systemImage: "circle", key: KeyMapping.home)
            button("最近任务", systemImage: "square", key: KeyMapping.recents)
        }
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background(.bar)
        .disabled(!session.phase.acceptsInput)
    }

    private func button(_ title: String, systemImage: String, key: String) -> some View {
        Button { session.press(key) } label: {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(NavigationButtonStyle())
        .help(title)
        .accessibilityLabel(title)
    }
}

private struct NavigationButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? .primary : .tertiary)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.primary.opacity(!isEnabled ? 0 : configuration.isPressed ? 0.16 : isHovering ? 0.07 : 0))
                    .padding(.vertical, 5)
            }
            .onHover { isHovering = $0 }
    }
}

// MARK: - Screen

private struct DeviceScreen: View {
    @Environment(AppState.self) private var app
    let session: DeviceSession
    @State private var drop: DropSummary?

    var body: some View {
        ZStack {
            Color.black
            if session.hasFrame {
                MetalScreenView(
                    renderer: session.renderer,
                    framesPerSecond: session.device.performance.frameRate,
                    frameSize: session.naturalFrameSize,
                    touchRotation: session.rotation,
                    onTouch: { session.handleTouch($0, pressed: $1) },
                    onKey: { session.handleKey($0) },
                    onPaste: { session.pasteClipboard() },
                    onCopy: { session.copySelection() },
                    onCut: { session.cutSelection() },
                    onSelectAll: { session.selectAll() }
                )
                .aspectRatio(session.frameSize.width / max(session.frameSize.height, 1), contentMode: .fit)
            }
            if session.phase == .stopping || !session.hasFrame {
                statusCover
            }
            if let drop {
                DropOverlay(summary: drop, isReady: session.phase == .ready)
            }
        }
        .overlay(alignment: .bottom) {
            TransferToasts(session: session)
                .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .environment(\.colorScheme, .dark)
        .onDrop(of: [.fileURL], delegate: FileDropDelegate(session: session, summary: $drop))
        .animation(.easeOut(duration: 0.15), value: drop)
    }

    private var statusCover: some View {
        VStack(spacing: 14) {
            switch session.phase {
            case .stopped:
                Text("设备已停止").font(.headline)
                Button("启动", systemImage: "play.fill") { app.start(session.id) }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
            case .failed(let message):
                Text("无法启动").font(.headline)
                ScrollView {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 180)
                Button("重试") { app.start(session.id) }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
            case .starting, .booting, .ready, .stopping:
                ProgressView().controlSize(.large)
                Text(session.phase.title).font(.headline)
                if !HostInfo.hardwareVirtualizationAvailable && session.phase != .stopping {
                    Text("这台 Mac 没有提供硬件虚拟化，启动会比较慢。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(session.hasFrame ? 0.7 : 1))
    }
}

// MARK: - Drag and drop

struct DropSummary: Equatable {
    var apps: Int
    var files: Int

    init(_ urls: [URL]) {
        apps = urls.count(where: DeviceSession.isApp)
        files = urls.count - apps
    }

    var title: String {
        switch (apps, files) {
        case (0, _): "传到 Android"
        case (_, 0): apps == 1 ? "安装 App" : "安装 \(apps) 个 App"
        default: "安装 App 并传送文件"
        }
    }

    var detail: String {
        switch (apps, files) {
        case (0, _): "\(files) 个项目会放进“下载”文件夹"
        case (_, 0): "松开即可开始"
        default: "\(apps) 个 App，\(files) 个其他项目"
        }
    }

    var systemImage: String { files == 0 ? "arrow.down.app" : "arrow.down.circle" }
}

private struct FileDropDelegate: DropDelegate {
    let session: DeviceSession
    @Binding var summary: DropSummary?

    /// SwiftUI withholds file names until the drop. The drag pasteboard has them already, so the overlay can say what will happen.
    private var draggedFiles: [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }

    func dropEntered(info: DropInfo) { summary = DropSummary(draggedFiles) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: session.phase == .ready ? .copy : .forbidden)
    }

    func dropExited(info: DropInfo) { summary = nil }

    func performDrop(info: DropInfo) -> Bool {
        let files = draggedFiles
        summary = nil
        guard session.phase == .ready, !files.isEmpty else { return false }
        session.receiveFiles(files)
        return true
    }
}

private struct DropOverlay: View {
    let summary: DropSummary
    let isReady: Bool

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: isReady ? summary.systemImage : "hourglass")
                .font(.system(size: 44, weight: .light))
            Text(isReady ? summary.title : "Android 还没准备好")
                .font(.title2.weight(.semibold))
            Text(isReady ? summary.detail : "启动完成后再拖进来")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isReady ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .padding(12)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}
