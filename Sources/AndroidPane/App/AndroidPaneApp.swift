import AppKit
import SwiftUI

enum WindowID {
    static let manager = "manager"
    static let device = "device"
}

@main
struct AndroidPaneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        Preferences.registerDefaults()
    }

    var body: some Scene {
        Window("AndroidPane", id: WindowID.manager) {
            ManagerWindow()
                .environment(appDelegate.app)
        }
        .defaultSize(width: 960, height: 660)
        .defaultLaunchBehavior(.presented)
        .windowToolbarStyle(.unified)
        .commands { AppCommands() }

        WindowGroup(id: WindowID.device, for: VirtualDevice.ID.self) { $id in
            DeviceWindow(id: id)
                .environment(appDelegate.app)
        }
        .windowResizability(.contentMinSize)
        .defaultWindowPlacement { content, context in
            let ideal = content.sizeThatFits(.unspecified)
            let screen = context.defaultDisplay.visibleRect
            // Leave room for the title bar so Back, Home and Recents stay above the Dock.
            let size = CGSize(
                width: min(ideal.width, screen.width * 0.9),
                height: min(ideal.height, screen.height - 36)
            )
            return WindowPlacement(.center, size: size)
        }
        // The app itself decides which devices come back, because each one has to boot.
        .restorationBehavior(.disabled)

        Settings {
            PreferencesView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let app = AppState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await app.prepareToTerminate()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Devices left running in the background keep the app alive so they can be reopened.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        UserDefaults.standard.bool(forKey: Preferences.stopWhenWindowCloses) || app.activeDevices.isEmpty
    }
}

// MARK: - Menus

private struct NewDeviceKey: FocusedValueKey { typealias Value = () -> Void }
private struct DeviceWindowKey: FocusedValueKey { typealias Value = DeviceWindowActions }

extension FocusedValues {
    var newDevice: (() -> Void)? {
        get { self[NewDeviceKey.self] }
        set { self[NewDeviceKey.self] = newValue }
    }

    var deviceWindow: DeviceWindowActions? {
        get { self[DeviceWindowKey.self] }
        set { self[DeviceWindowKey.self] = newValue }
    }
}

struct AppCommands: Commands {
    @FocusedValue(\.newDevice) private var newDevice
    @FocusedValue(\.deviceWindow) private var device
    @AppStorage(Preferences.showNavigationBar) private var showNavigationBar = true

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建设备…") { newDevice?() }
                .keyboardShortcut("n")
                .disabled(newDevice == nil)
        }
        CommandMenu("设备") {
            Group {
                Button("返回") { device?.press(KeyMapping.back) }
                    .keyboardShortcut("[")
                Button("主屏幕") { device?.press(KeyMapping.home) }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Button("最近任务") { device?.press(KeyMapping.recents) }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("旋转屏幕") { device?.rotate() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("截屏") { device?.takeScreenshot() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                Button("指纹验证（Touch ID）") { device?.triggerFingerprint() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
            }
            .disabled(device?.acceptsInput != true)
            Divider()
            Toggle("显示底部虚拟导航键", isOn: $showNavigationBar)
            Divider()
            Group {
                Button("文件传输") { device?.toggle(.files) }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Button("扫描二维码图片") { device?.toggle(.scan) }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                Button("设备设置…") { device?.showSettings() }
                    .keyboardShortcut(",", modifiers: [.command, .shift])
            }
            .disabled(device == nil)
        }
    }
}
