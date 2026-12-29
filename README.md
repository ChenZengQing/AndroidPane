# AndroidPane

English | [简体中文](README.zh-CN.md) | [Website](https://chenzengqing.github.io/AndroidPane/)

AndroidPane is a lightweight, open-source Android emulator GUI for Apple Silicon Macs built natively with SwiftUI and Metal. It downloads Google's official Android Emulator on first launch, runs each device headless (`-no-window`), and renders the guest screen in a native Metal window.

> **Status:** Personal open-source project licensed under Apache-2.0, provided as-is.

## Features

- **Native & lightweight** — Pure SwiftUI + Metal (~10 MB zipped), low idle CPU, no Electron or JVM shell.
- **No-terminal setup** — Guided installation of the emulator engine and ARM64 system images with progress display, cancellation, and full error logs.
- **Adaptive device window** — Proportional resizing, integrated **文件传输** and **扫描二维码** side panels, and an optional bottom navigation bar.
- **Orientation toggle (`⇧⌘L`)** — Switches cleanly between portrait and landscape with automatic window reshaping and touch coordinate mapping.
- **Screenshots (`⇧⌘S`)** — Captures the native guest frame directly to the Desktop and clipboard.
- **Clipboard & shortcuts** — Bidirectional Mac ↔ Android text clipboard sync with `⌘V / ⌘C / ⌘X / ⌘A` support.
- **Touch ID fingerprint (`⇧⌘T`)** — Gates emulator virtual fingerprint touches behind macOS Touch ID (toggleable in Settings).
- **Storage management (`管理 ⌄`)** — Clear saved Quick Boot snapshots while keeping apps and files, or factory-reset a device to reclaim disk space.

## What first launch downloads

After you accept the license screen, AndroidPane downloads these components into `~/Library/Application Support/AndroidPane/`:

| Component | Source | License |
| --- | --- | --- |
| Android SDK Command-line Tools (`commandlinetools-mac_arm64_latest.zip`) | Google | [Android SDK License](https://developer.android.com/studio/terms) |
| Android Emulator | Google SDK | Android SDK License; emulator sources are largely Apache-2.0 |
| platform-tools (`adb`) | Google SDK | Android SDK License |
| Selected ARM64 system image | Google SDK | Android SDK License (Google Play images also require the Arm DBT license shown in the app) |
| Eclipse Temurin JRE 21 (only if Java 17+ is not installed) | Adoptium | GPL-2.0 with Classpath Exception |

Initial choices are AOSP (`system-images;android-35;default;arm64-v8a`) and Google Play (`system-images;android-35;google_apis_playstore;arm64-v8a`). Android 16 images are available under **系统镜像**.

AndroidPane does not redistribute the SDK, system images, or JRE.

## Requirements

- Apple Silicon Mac (`arm64`)
- macOS 15 or later
- **Full Xcode** (Xcode 16+; Command Line Tools alone does not ship `SwiftUIMacros`): only needed when building from source, not when using the prebuilt app
- Network access on first launch
- ~8 GB free disk space (more for Google Play images)

Hardware virtualization (`kern.hv_support = 1`) is used when available; otherwise the emulator falls back to software emulation.

## Download and install

Download the `macos-arm64.zip` file from [GitHub Releases](https://github.com/ChenZengQing/AndroidPane/releases/latest), unzip it, and drag `AndroidPane.app` into Applications. The prebuilt app does not require Xcode. If macOS blocks it on first launch, open **System Settings → Privacy & Security** and choose **Open Anyway**.

## Build & Install

```bash
./Scripts/build-app.sh
```

The built app is written to `dist/AndroidPane.app`. Move it into `/Applications/` to install. If macOS blocks an ad-hoc build, open **System Settings → Privacy & Security** and choose **Open Anyway**.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘[` | Back |
| `⇧⌘H` | Home |
| `⇧⌘R` | Recents |
| `⇧⌘S` | Screenshot |
| `⇧⌘L` | Toggle portrait / landscape |
| `⇧⌘T` | Touch ID → virtual fingerprint |
| `⇧⌘F` | Toggle **文件传输** panel |
| `⇧⌘K` | Toggle **扫描二维码** panel |
| `⇧⌘,` | Device settings |
| `⌘V / ⌘C / ⌘X / ⌘A` | Paste / Copy / Cut / Select all in Android |

## Architecture notes

- Uses the official emulator with `-no-window`, streaming RGBA8888 frames over local gRPC `EmulatorController` (`streamScreenshot`).
- Input and clipboard go through `sendTouch`, `sendKey`, `setClipboard`, and `streamClipboard`.
- APK installation, file transfer, rotation, and virtual fingerprint touches use `adb`.
- Virtual camera uses the emulator's `imagefile:` backend without accessing the Mac's camera.
- Clean shutdown saves the `default_boot` snapshot before stopping the VM.

## Security note

Touch ID acts only as a local gate before sending `adb emu finger touch 1` to the emulator; real biometric data never leaves macOS. Emulator virtual fingerprints are not hardware-backed and should not be relied on for sensitive transactions.

## License

- Source code: [Apache License 2.0](LICENSE) (see [NOTICE](NOTICE) for third-party notices).
- App icon: incorporates a modified Android robot silhouette from Google under the Creative Commons 3.0 Attribution License (see [NOTICE](NOTICE)).
