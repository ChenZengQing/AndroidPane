# AndroidPane

[English](README.md) | 简体中文 | [官网](https://chenzengqing.github.io/AndroidPane/)

AndroidPane 是一款面向 Apple Silicon Mac 的开源轻量 Android 模拟器客户端，使用 **SwiftUI + Metal** 原生开发。首次启动时自动下载 Google 官方 Android Emulator，在后台以 `-no-window` 模式运行每台设备，并通过原生 Metal 窗口渲染画面。

> **状态**：个人开源项目，基于 Apache-2.0 协议按原样（as-is）提供。

## 核心特性

- **原生轻量**：纯 SwiftUI + Metal 开发（压缩后约 10 MB），空载 CPU 占用极低，无 Electron 或 JVM 外壳。
- **免终端安装**：图形化完成模拟器引擎与 ARM64 系统镜像下载，支持进度显示、取消下载和完整错误查看。
- **自适应窗口**：支持等比缩放，内置 **文件传输** 与 **扫描二维码** 侧栏，底部虚拟导航键可随时开关。
- **横竖屏切换（`⇧⌘L`）**：在竖屏与横屏间切换，窗口尺寸与触控坐标自动同步。
- **原生截屏（`⇧⌘S`）**：直接抓取安卓原始高清帧，保存至桌面并复制到剪贴板。
- **剪贴板与快捷键**：Mac 与 Android 文本剪贴板双向同步，支持 `⌘V / ⌘C / ⌘X / ⌘A`。
- **Touch ID 指纹（`⇧⌘T`）**：通过 macOS Touch ID 验证后触发模拟器虚拟指纹（可在设置中切换）。
- **存储管理（`管理 ⌄`）**：支持单独清理开机快照（保留 App 与文件）或重置设备数据以释放磁盘空间。

## 首次启动会下载什么

在许可说明弹窗确认后，AndroidPane 会将以下组件下载到 `~/Library/Application Support/AndroidPane/`：

| 组件 | 来源 | 协议 |
| --- | --- | --- |
| Android SDK Command-line Tools (`commandlinetools-mac_arm64_latest.zip`) | Google | [Android SDK License](https://developer.android.com/studio/terms) |
| Android Emulator | Google SDK | Android SDK License（模拟器源码主体为 Apache-2.0） |
| platform-tools (`adb`) | Google SDK | Android SDK License |
| 所选的 ARM64 系统镜像 | Google SDK | Android SDK License（Google Play 镜像还需接受应用内展示的 Arm DBT 条款） |
| Eclipse Temurin JRE 21（仅本机无 Java 17+ 时下载） | Adoptium | GPL-2.0 with Classpath Exception |

首次启动可选纯 AOSP（`system-images;android-35;default;arm64-v8a`）或带 Google Play（`system-images;android-35;google_apis_playstore;arm64-v8a`）。Android 16 镜像可在 **系统镜像** 页面下载。

AndroidPane 仓库本身不包含也不分发 Google 的 SDK、系统镜像或 JRE。

## 环境要求

- Apple Silicon Mac（`arm64`）
- macOS 15 或更高版本
- **完整版 Xcode**（Xcode 16+；仅安装 Command Line Tools 缺少 `SwiftUIMacros` 插件）：仅从源码编译时需要，使用预编译安装包则不需要
- 首次启动需要网络连接
- 约 8 GB 以上可用磁盘空间（Google Play 镜像需要更多）

系统支持硬件虚拟化（`kern.hv_support = 1`）时自动启用，否则回退到软件模拟。

## 下载安装

从 [GitHub Releases](https://github.com/ChenZengQing/AndroidPane/releases/latest) 下载 `macos-arm64.zip`，解压后把 `AndroidPane.app` 拖入「应用程序」。预编译版无需安装 Xcode。若 macOS 拦截了首次打开，请到 **系统设置 → 隐私与安全性** 点击 **仍要打开**。

## 编译与安装

```bash
./Scripts/build-app.sh
```

编译产物位于 `dist/AndroidPane.app`，拖入 `/Applications/` 即可使用。若 macOS 拦截未公证的本地构建，请到 **系统设置 → 隐私与安全性** 点击 **仍要打开**。

## 快捷键一览

| 快捷键 | 功能 |
| --- | --- |
| `⌘[` | 返回 |
| `⇧⌘H` | 主屏幕 |
| `⇧⌘R` | 最近任务 |
| `⇧⌘S` | 截屏 |
| `⇧⌘L` | 切换横屏 / 竖屏 |
| `⇧⌘T` | Touch ID → 虚拟指纹 |
| `⇧⌘F` | 开关 **文件传输** 面板 |
| `⇧⌘K` | 开关 **扫描二维码** 面板 |
| `⇧⌘,` | 设备设置 |
| `⌘V / ⌘C / ⌘X / ⌘A` | 在安卓内粘贴 / 复制 / 剪切 / 全选 |

## 架构说明

- 以 `-no-window` 启动官方模拟器，通过本地 gRPC `EmulatorController`（`streamScreenshot`）传输 RGBA8888 画面帧。
- 触控、按键与剪贴板通过 `sendTouch`、`sendKey`、`setClipboard`、`streamClipboard` 交互。
- APK 安装、文件传输、屏幕旋转与虚拟指纹使用 `adb`。
- 虚拟摄像头使用模拟器的 `imagefile:` 后端，不调用 Mac 摄像头。
- 正常停止时会先保存 `default_boot` 快照，再关闭虚拟机。

## 安全说明

macOS Touch ID 仅作为本地验证门卫，通过后向模拟器发送 `adb emu finger touch 1`，真实生物识别信息不会离开 macOS。模拟器虚拟指纹不具备硬件安全芯片隔离，不建议用于高敏感交易。

## 开源协议与署名

- 源码：[Apache License 2.0](LICENSE)，第三方声明详见 [NOTICE](NOTICE)。
- 应用图标：Android 小机器人轮廓修改自 Google 创作并共享的作品，遵循 Creative Commons 3.0 Attribution License（详见 [NOTICE](NOTICE)）。
