import AppKit
import ServiceManagement
import SwiftUI

@MainActor
public final class AppController: ObservableObject {
    public let settings: AppSettings
    @Published public var isAccessibilityTrusted: Bool
    @Published public var launchAtLogin: Bool

    public let onHotkeyPresetChanged: (HotkeyPreset) -> Void
    public let onRequestPermission: () -> Void
    public let onRefreshPermission: () -> Void
    public let onQuit: () -> Void

    public init(
        settings: AppSettings,
        isAccessibilityTrusted: Bool,
        onHotkeyPresetChanged: @escaping (HotkeyPreset) -> Void,
        onRequestPermission: @escaping () -> Void,
        onRefreshPermission: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.settings = settings
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.launchAtLogin = Self.readLaunchAtLoginStatus()
        self.onHotkeyPresetChanged = onHotkeyPresetChanged
        self.onRequestPermission = onRequestPermission
        self.onRefreshPermission = onRefreshPermission
        self.onQuit = onQuit
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Keep UI synchronized with actual OS state if registration is rejected (e.g. ad-hoc build outside /Applications).
            }
            launchAtLogin = Self.readLaunchAtLoginStatus()
        } else {
            launchAtLogin = false
        }
    }

    private static func readLaunchAtLoginStatus() -> Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }
}

public struct PopoverView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var settings: AppSettings

    @State private var sampleInput: String = ""
    @State private var sampleOutput: String = ""
    @State private var sampleVariant: Int = Int.random(in: 0..<10_000)
    @State private var previewVariant: Int = Int.random(in: 0..<10_000)
    @State private var copiedSample: Bool = false
    @State private var advancedExpanded: Bool = false

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    public init(controller: AppController) {
        self.controller = controller
        self.settings = controller.settings
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                headerSection

                if !controller.isAccessibilityTrusted {
                    permissionBanner
                }

                intensitySection
                shortcutAndBehaviorSection
                sandboxSection
                advancedSection
                footerSection
            }
            .padding(14)
        }
        .frame(width: 318)
        .frame(maxHeight: 590)
    }

    private var headerSection: some View {
        HStack(spacing: 8) {
            Text("催AI")
                .font(.system(size: 16, weight: .bold))

            HStack(spacing: 5) {
                Circle()
                    .fill(controller.isAccessibilityTrusted ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(controller.isAccessibilityTrusted ? "就绪" : "待授权限")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.06), in: Capsule())

            Spacer()

            Text(settings.hotkeyPreset.displayLabel)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color(red: 0.90, green: 0.28, blue: 0.16).opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .foregroundStyle(Color(red: 0.84, green: 0.22, blue: 0.11))
        }
    }

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("还差一步：授予「辅助功能」权限，快捷键就能在任意 AI 输入框里原地生效。")
                .font(.system(size: 11.5))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            Text("如果系统设置里开关已经是打开状态，请选中「催AI」点左下角「-」移除后，再点「+」重新添加 dist/催AI.app 并勾选。")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    controller.onRequestPermission()
                } label: {
                    Text("打开辅助功能设置")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.orange)

                Button {
                    controller.onRefreshPermission()
                } label: {
                    Text("刷新状态")
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.vertical, 5)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.32), lineWidth: 1)
        )
    }

    private var intensitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("火力档位")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(IntensityLevel.allCases) { level in
                    let isSelected = settings.level == level
                    Button {
                        settings.level = level
                        previewVariant += 1
                        if !sampleOutput.isEmpty {
                            runSampleRewrite()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(level.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                            Text(level.shortDescription)
                                .font(.system(size: 10))
                                .foregroundStyle(isSelected ? Color.white.opacity(0.88) : Color.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? Color(red: 0.88, green: 0.27, blue: 0.15) : Color.primary.opacity(0.05))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(isSelected ? Color.clear : Color.primary.opacity(0.08), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(alignment: .top, spacing: 6) {
                Text("预览：" + RewriteEngine.rewrite(raw: "继续干", level: settings.level, customSuffix: settings.customSuffix, variantIndex: previewVariant))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                Spacer(minLength: 4)

                Button("换一条") {
                    previewVariant += 1
                }
                .font(.system(size: 10))
                .buttonStyle(.plain)
                .foregroundStyle(Color(red: 0.84, green: 0.22, blue: 0.11))
            }
            .padding(.top, 2)
        }
    }

    private var shortcutAndBehaviorSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()

            HStack {
                Text("全局快捷键")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: Binding(
                    get: { settings.hotkeyPreset },
                    set: { newValue in
                        settings.hotkeyPreset = newValue
                        controller.onHotkeyPresetChanged(newValue)
                    }
                )) {
                    ForEach(HotkeyPreset.allCases) { preset in
                        Text(preset.pickerTitle).tag(preset)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
            }

            Text(
                settings.hotkeyPreset.usesSingleKeyTap
                    ? "单按 右⌥（1键）原地转译，连按换一句；按 ⇧右⌥（2键）升级火力重译。"
                    : "按 \(settings.hotkeyPreset.displayLabel) 原地转译（连按换一句）；按 \(settings.hotkeyPreset.escalateDisplayLabel) 升级一档重译。"
            )
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)

            Toggle(isOn: $settings.autoSend) {
                Text("转译后自动回车发送")
                    .font(.system(size: 12))
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            Toggle(isOn: Binding(
                get: { controller.launchAtLogin },
                set: { controller.setLaunchAtLogin($0) }
            )) {
                Text("开机自动启动")
                    .font(.system(size: 12))
            }
            .toggleStyle(.switch)
            .controlSize(.small)
        }
    }

    private var sandboxSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider()

            Text("即刻试手感")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                TextField("输入一句试试，比如：帮我修下这个报错", text: $sampleInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
                    .onSubmit {
                        runSampleRewrite()
                    }

                Button("替我骂") {
                    runSampleRewrite()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.88, green: 0.27, blue: 0.15))
            }

            if !sampleOutput.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(sampleOutput)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack {
                        Button("换一句") {
                            sampleVariant += 1
                            runSampleRewrite(keepVariant: true)
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)

                        Spacer()

                        Button(copiedSample ? "已复制" : "复制") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(sampleOutput, forType: .string)
                            copiedSample = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                copiedSample = false
                            }
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                    }
                }
                .padding(8)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()

            DisclosureGroup("进阶：自定义尾句与模型改写（可选）", isExpanded: $advancedExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("不填也能离线毫秒级使用。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)

                    TextField("自定义催促尾句（可选）", text: $settings.customSuffix)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))

                    Toggle("启用模型深度改写（超时自动回退本地）", isOn: $settings.llmConfig.enabled)
                        .font(.system(size: 11.5))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    if settings.llmConfig.enabled {
                        TextField("Base URL（OpenAI 兼容）", text: $settings.llmConfig.baseURL)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))

                        SecureField("API Key", text: $settings.llmConfig.apiKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))

                        TextField("Model（如 gpt-4o-mini）", text: $settings.llmConfig.model)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                    }
                }
                .padding(.top, 6)
            }
            .font(.system(size: 11.5, weight: .medium))
        }
    }

    private var footerSection: some View {
        VStack(spacing: 8) {
            Divider()
            HStack {
                Text("今日已替你骂了 \(settings.todayCount) 次")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("退出") {
                    controller.onQuit()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            }
        }
    }

    private func runSampleRewrite(keepVariant: Bool = false) {
        if !keepVariant {
            sampleVariant += 1
        }
        let seed = sampleInput.trimmingCharacters(in: .whitespacesAndNewlines)
        sampleOutput = RewriteEngine.rewrite(
            raw: seed,
            level: settings.level,
            customSuffix: settings.customSuffix,
            variantIndex: sampleVariant
        )
        copiedSample = false
    }
}
