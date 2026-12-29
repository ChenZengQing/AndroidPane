import Foundation

enum LicenseText {
    static let sdkTermsURL = URL(string: "https://developer.android.com/studio/terms")!

    static let androidSDKSummary = """
    AndroidPane 不包含模拟器和 Android 系统。它们由你的 Mac 直接从 Google 下载，受 Android SDK 许可协议约束。

    要点：
    • SDK 仅授权用于开发 Android App。
    • Google 保留 SDK 的权利，你开发的 App 仍归你所有。
    • SDK 按“现状”提供，不附带担保。
    • 你需要遵守适用的出口管制法律。

    如果这台 Mac 没有 Java 17 或更高版本，还会从 Eclipse Adoptium 下载 Temurin JRE 21（GPL-2.0 with Classpath Exception），仅用于运行 Google 的下载工具。

    所有文件都放在 ~/Library/Application Support/AndroidPane/。
    """

    static let playSummary = """
    Google Play 镜像在 Android SDK 许可之外，还有一条关于 Arm 知识产权的条款：其中的软件只能用于 App 的开发和调试。
    """
}
