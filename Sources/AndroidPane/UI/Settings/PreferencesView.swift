import AppKit
import SwiftUI

struct PreferencesView: View {
    @AppStorage(Preferences.stopWhenWindowCloses) private var stopWhenWindowCloses = true
    @AppStorage(Preferences.resumeOnLaunch) private var resumeOnLaunch = true
    @AppStorage(Preferences.showNavigationBar) private var showNavigationBar = true
    @AppStorage(Preferences.requireTouchIDForFingerprint) private var requireTouchIDForFingerprint = true

    var body: some View {
        Form {
            Picker("关闭设备窗口时", selection: $stopWhenWindowCloses) {
                Text("保存并停止设备").tag(true)
                Text("让设备继续运行").tag(false)
            }
            .pickerStyle(.radioGroup)
            Toggle("打开 AndroidPane 时恢复上次运行的设备", isOn: $resumeOnLaunch)
            Toggle("在设备窗口底部显示虚拟导航键", isOn: $showNavigationBar)
            Toggle(isOn: $requireTouchIDForFingerprint) {
                Text("触发虚拟指纹前验证 Mac Touch ID")
                Text("关闭后直接发送虚拟指纹 ID 1，方便录入或调试。")
            }
            LabeledContent("数据位置") {
                Button("在访达中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([AppPaths.root])
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
