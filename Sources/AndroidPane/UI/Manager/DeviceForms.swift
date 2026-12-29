import AppKit
import SwiftUI

struct NewDeviceSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DeviceDraft?
    @State private var agreesToPlayTerms = false
    @FocusState private var nameIsFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle("新建设备")
            if let binding = Binding($draft) {
                Form {
                    TextField("设备名称", text: binding.name)
                        .focused($nameIsFocused)
                    Section("系统") {
                        LazyVGrid(columns: [GridItem(spacing: 12), GridItem()], spacing: 12) {
                            ForEach(SystemImage.catalog) { image in
                                ImageChoiceCard(
                                    image: image,
                                    state: app.images[image.id] ?? .notInstalled,
                                    isSelected: binding.wrappedValue.imageID == image.id
                                ) {
                                    binding.wrappedValue.imageID = image.id
                                }
                            }
                        }
                        .padding(.vertical, 4)
                        if needsPlayTerms(binding.wrappedValue) {
                            Toggle(isOn: $agreesToPlayTerms) {
                                Text("我同意 Google Play 镜像的附加条款")
                                Text(LicenseText.playSummary)
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                    DeviceFormSections(draft: binding, originalStorage: nil)
                }
                .formStyle(.grouped)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                footer(binding.wrappedValue)
            }
        }
        .frame(width: 600, height: 560)
        .onAppear {
            // Offer what is already downloaded, so a second device can start without waiting.
            let installed = SystemImage.catalog.first { app.images[$0.id]?.isInstalled == true }
            draft = draft ?? DeviceDraft(name: app.suggestedName(), imageID: (installed ?? .standard).id)
            nameIsFocused = true
        }
    }

    private func needsPlayTerms(_ draft: DeviceDraft) -> Bool {
        SystemImage.find(draft.imageID)?.hasPlayStore == true
            && !app.playLicenseAccepted
            && app.images[draft.imageID]?.isInstalled != true
    }

    private func footer(_ draft: DeviceDraft) -> some View {
        let isInstalled = app.images[draft.imageID]?.isInstalled == true
        return SheetFooter(message: draft.problem) {
            Button("取消", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(isInstalled ? "创建" : "下载并创建") {
                if needsPlayTerms(draft) { app.acceptPlayLicense() }
                app.create(draft, startWhenReady: false)
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(draft.problem != nil || (needsPlayTerms(draft) && !agreesToPlayTerms))
        }
    }
}

struct DeviceSettingsSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.showNavigationBar) private var showNavigationBar = true
    let device: VirtualDevice
    @State private var draft: DeviceDraft
    @State private var confirmsErase = false

    init(device: VirtualDevice) {
        self.device = device
        _draft = State(initialValue: DeviceDraft(device))
    }

    private var isRunning: Bool { app.phase(of: device.id).isActive }
    private var needsRestart: Bool {
        isRunning && (draft.hardware != device.hardware || draft.performance != device.performance)
    }
    private var erases: Bool { draft.performance.storageGB != device.performance.storageGB }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle("“\(device.name)”的设置")
            Form {
                TextField("设备名称", text: $draft.name)
                Section("显示") {
                    Toggle(isOn: $showNavigationBar) {
                        Text("显示底部虚拟导航键")
                        Text("立即生效，适用于所有设备窗口。")
                    }
                }
                DeviceFormSections(draft: $draft, originalStorage: device.performance.storageGB)
            }
            .formStyle(.grouped)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            SheetFooter(message: draft.problem ?? (needsRestart ? "重新启动设备后生效。" : nil)) {
                Button("取消", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if needsRestart {
                    Button("储存") { save(restarting: false) }
                        .disabled(draft.problem != nil)
                    Button("储存并重新启动") { attemptSave() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(draft.problem != nil)
                } else {
                    Button("储存") { attemptSave() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(draft.problem != nil || draft == DeviceDraft(device))
                }
            }
        }
        .frame(width: 560, height: 620)
        .navigationTitle("“\(device.name)”的设置")
        .confirmationDialog("更改储存容量会抹掉这台设备", isPresented: $confirmsErase) {
            Button(needsRestart ? "抹掉并重新启动" : "下次启动时抹掉", role: .destructive) { save(restarting: needsRestart) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("设备里的 App 和文件会在下次启动时删除，无法恢复。")
        }
    }

    private func attemptSave() {
        if erases {
            confirmsErase = true
        } else {
            save(restarting: needsRestart)
        }
    }

    private func save(restarting: Bool) {
        app.save(draft, to: device.id)
        if restarting { app.restart(device.id) }
        dismiss()
    }
}

private struct SheetTitle: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.headline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 4)
    }
}

private struct SheetFooter<Actions: View>: View {
    let message: String?
    @ViewBuilder let actions: Actions

    var body: some View {
        Divider()
        HStack(spacing: 10) {
            if let message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            actions
        }
        .padding(16)
    }
}

/// Model, performance and storage fields, shared by the create and settings sheets.
struct DeviceFormSections: View {
    @Binding var draft: DeviceDraft
    /// Nil while creating, when any size is free to choose.
    let originalStorage: Int?

    private var displayMaximum: Int { NSScreen.screens.map(\.maximumFramesPerSecond).max() ?? 60 }

    var body: some View {
        Section("机型") {
            Picker("机型", selection: profile) {
                ForEach(HardwareProfile.brands, id: \.self) { brand in
                    Section(brand) {
                        ForEach(HardwareProfile.all.filter { $0.brand == brand }) { Text($0.name).tag($0.id) }
                    }
                }
                Divider()
                Text("自定义").tag(HardwareProfile.customID)
            }
            if draft.hardware.isCustom {
                TextField("品牌", text: $draft.hardware.brand)
                TextField("型号", text: $draft.hardware.model)
                LabeledContent("分辨率") {
                    HStack(spacing: 6) {
                        TextField("宽", value: $draft.hardware.width, format: .number.grouping(.never))
                            .frame(width: 70)
                        Text("×").foregroundStyle(.secondary)
                        TextField("高", value: $draft.hardware.height, format: .number.grouping(.never))
                            .frame(width: 70)
                    }
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                }
                LabeledContent("DPI") {
                    TextField("DPI", value: $draft.hardware.dpi, format: .number.grouping(.never))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 70)
                }
            } else {
                LabeledContent("屏幕", value: "\(draft.hardware.resolutionText)，\(draft.hardware.dpi) DPI")
            }
            Text("机型决定屏幕尺寸和清晰度。App 读到的仍是模拟器的型号。")
                .font(.callout)
                .foregroundStyle(.secondary)
        }

        Section("性能") {
            Picker("预设", selection: preset) {
                ForEach(PerformancePreset.allCases) { Text($0.title).tag(Optional($0)) }
                if preset.wrappedValue == nil {
                    Text("自定义").tag(PerformancePreset?.none)
                }
            }
            .pickerStyle(.segmented)
            Picker("处理器", selection: $draft.performance.cores) {
                ForEach(options(Array(PerformanceConfig.coreRange), including: draft.performance.cores), id: \.self) { cores in
                    Text("\(cores) 核").tag(cores)
                }
            }
            Picker("内存", selection: $draft.performance.memoryMB) {
                ForEach(options(PerformanceConfig.memoryOptions, including: draft.performance.memoryMB), id: \.self) {
                    Text(ByteText.memory($0)).tag($0)
                }
            }
            Picker("帧率上限", selection: $draft.performance.frameRate) {
                ForEach(options(PerformanceConfig.frameRateOptions(displayMaximum: displayMaximum), including: draft.performance.frameRate), id: \.self) {
                    Text("\($0) FPS").tag($0)
                }
            }
            Picker(selection: $draft.performance.graphics) {
                ForEach(GraphicsMode.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("图形")
                Text(draft.performance.graphics.explanation)
            }
            Text("这台 Mac：\(HostInfo.chipName)，\(HostInfo.coreCount) 核，\(ByteText.memory(HostInfo.physicalMemoryMB)) 内存。同时运行多台设备时，内存会相加。")
                .font(.callout)
                .foregroundStyle(.secondary)
        }

        Section("储存") {
            Picker(selection: $draft.performance.storageGB) {
                ForEach(options(PerformanceConfig.storageOptions, including: draft.performance.storageGB), id: \.self) {
                    Text("\($0) GB").tag($0)
                }
            } label: {
                Text("容量")
                Text("按实际使用占用 Mac 的空间。")
            }
            if let originalStorage, originalStorage != draft.performance.storageGB {
                Label("更改容量会抹掉这台设备上的全部数据。", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var profile: Binding<String> {
        Binding {
            draft.hardware.profileID
        } set: { id in
            if let profile = HardwareProfile.find(id) {
                draft.hardware = HardwareConfig(profile: profile)
            } else {
                draft.hardware.profileID = HardwareProfile.customID
            }
        }
    }

    private var preset: Binding<PerformancePreset?> {
        Binding {
            PerformancePreset.matching(draft.performance)
        } set: { preset in
            preset?.apply(to: &draft.performance)
        }
    }

    /// Keeps a value from another Mac or an older version selectable.
    private func options(_ standard: [Int], including current: Int) -> [Int] {
        standard.contains(current) ? standard : (standard + [current]).sorted()
    }
}
