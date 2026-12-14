import AppKit
import ServiceManagement
import SwiftUI

private enum StudioTab: String, CaseIterable, Identifiable {
    case fire = "开火"
    case persona = "人设"
    case settings = "设置"

    var id: String { rawValue }
}

private enum StudioPalette {
    static let bg = Color(red: 0.08, green: 0.085, blue: 0.10)
    static let surface = Color(red: 0.13, green: 0.135, blue: 0.16)
    static let surfaceElevated = Color(red: 0.17, green: 0.175, blue: 0.205)
    static let border = Color.white.opacity(0.08)
    static let ember = Color(red: 1.0, green: 0.28, blue: 0.16)
    static let emberGold = Color(red: 1.0, green: 0.72, blue: 0.24)
    static let textSecondary = Color.white.opacity(0.62)
}

@MainActor
public final class AppController: ObservableObject {
    public let settings: AppSettings
    @Published public var isAccessibilityTrusted: Bool
    @Published public var launchAtLogin: Bool

    public let onHotkeyPresetChanged: (HotkeyPreset) -> Void
    public let onRequestPermission: () -> Void
    public let onRefreshPermission: () -> Void
    public let onTestVfx: (IntensityLevel) -> Void
    public let onQuit: () -> Void

    public init(
        settings: AppSettings,
        isAccessibilityTrusted: Bool,
        onHotkeyPresetChanged: @escaping (HotkeyPreset) -> Void,
        onRequestPermission: @escaping () -> Void,
        onRefreshPermission: @escaping () -> Void,
        onTestVfx: @escaping (IntensityLevel) -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.settings = settings
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.launchAtLogin = Self.readLaunchAtLoginStatus()
        self.onHotkeyPresetChanged = onHotkeyPresetChanged
        self.onRequestPermission = onRequestPermission
        self.onRefreshPermission = onRefreshPermission
        self.onTestVfx = onTestVfx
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
                // Keep UI synced with actual OS state if registration is rejected.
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

    @State private var selectedTab: StudioTab = .fire
    @State private var sampleInput: String = "继续干"
    @State private var sampleOutput: String = ""
    @State private var sampleVariant: Int = Int.random(in: 0..<10_000)
    @State private var copiedSample: Bool = false
    @State private var advancedExpanded: Bool = false

    private let gridColumns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    public init(controller: AppController) {
        self.controller = controller
        self.settings = controller.settings
    }

    public var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                headerSection
                emotionBar
                tabSwitcher
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Divider().overlay(StudioPalette.border)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch selectedTab {
                    case .fire:
                        fireTabContent
                    case .persona:
                        personaTabContent
                    case .settings:
                        settingsTabContent
                    }
                }
                .padding(14)
            }

            Divider().overlay(StudioPalette.border)

            footerSection
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .frame(width: 364)
        .frame(minHeight: 480, maxHeight: 580)
        .background(StudioPalette.bg)
        .preferredColorScheme(.dark)
        .onAppear {
            if sampleOutput.isEmpty {
                runSampleRewrite()
            }
        }
    }

    // MARK: - Header & Tabs

    private var headerSection: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 1.0, green: 0.42, blue: 0.16), Color(red: 0.84, green: 0.12, blue: 0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 24, height: 24)
                Image(systemName: "bolt.fill")
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(.white)
            }

            Text("催AI")
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(.white)

            HStack(spacing: 5) {
                Circle()
                    .fill(controller.isAccessibilityTrusted ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(controller.isAccessibilityTrusted ? "随时开喷" : "待授权限")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(controller.isAccessibilityTrusted ? Color.green.opacity(0.95) : Color.orange)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                (controller.isAccessibilityTrusted ? Color.green : Color.orange).opacity(0.14),
                in: Capsule()
            )

            Spacer()

            Text(settings.hotkeyPreset.usesSingleKeyTap ? "1键 \(settings.hotkeyPreset.displayLabel)" : settings.hotkeyPreset.displayLabel)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(StudioPalette.ember.opacity(0.18), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(StudioPalette.ember.opacity(0.42), lineWidth: 1)
                )
                .foregroundStyle(Color(red: 1.0, green: 0.62, blue: 0.42))
        }
    }

    private var emotionBar: some View {
        HStack(spacing: 10) {
            statPill(label: "今日出气", value: "\(settings.todayCount) 次", highlight: StudioPalette.ember)
            statPill(label: "少生闷气", value: "\(settings.savedMinutesToday) 分钟", highlight: StudioPalette.emberGold)
            if settings.maxComboToday >= 2 {
                statPill(label: "最高连击", value: "×\(settings.maxComboToday)", highlight: Color.pink)
            } else {
                statPill(label: "当前火力", value: settings.level.heatTag, highlight: color(for: settings.level))
            }
        }
    }

    private func statPill(label: String, value: String, highlight: Color) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(StudioPalette.textSecondary)
            Text(value)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(highlight)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(StudioPalette.border, lineWidth: 1)
        )
    }

    private var tabSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(StudioTab.allCases) { tab in
                let active = (selectedTab == tab)
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 11.5, weight: active ? .bold : .medium))
                        .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(active ? StudioPalette.ember : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(StudioPalette.border, lineWidth: 1)
        )
    }

    // MARK: - Tab 1: Fire Console

    private var fireTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !controller.isAccessibilityTrusted {
                permissionBanner
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("选择火力人格")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Text("按 \(settings.hotkeyPreset.escalateDisplayLabel) 随时升级")
                        .font(.system(size: 10))
                        .foregroundStyle(StudioPalette.textSecondary)
                }

                let firstFour = IntensityLevel.allCases.filter { $0 != .berserk }
                LazyVGrid(columns: gridColumns, spacing: 8) {
                    ForEach(firstFour) { level in
                        intensityCard(level: level, isWide: false)
                    }
                }

                intensityCard(level: .berserk, isWide: true)
            }

            sandboxSection
        }
    }

    private func intensityCard(level: IntensityLevel, isWide: Bool) -> some View {
        let isSelected = settings.level == level
        let accent = color(for: level)

        return Button {
            settings.level = level
            sampleVariant += 1
            runSampleRewrite(keepVariant: true)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(level.heatTag)
                        .font(.system(size: 9.5, weight: .black, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            (isSelected ? Color.white.opacity(0.22) : accent.opacity(0.18)),
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                        )
                        .foregroundStyle(isSelected ? .white : accent)

                    Text(level.title)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)

                    Spacer(minLength: 0)

                    if isSelected {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.95))
                    }
                }

                Text(level.shortDescription)
                    .font(.system(size: 10.5))
                    .foregroundStyle(isSelected ? .white.opacity(0.88) : StudioPalette.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, isWide ? 9 : 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        isSelected
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: [accent, accent.opacity(0.68)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            : AnyShapeStyle(StudioPalette.surface)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isSelected ? Color.white.opacity(0.32) : StudioPalette.border, lineWidth: 1)
            )
            .shadow(color: isSelected ? accent.opacity(0.35) : .clear, radius: 8, x: 0, y: 3)
        }
        .buttonStyle(.plain)
    }

    private var sandboxSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("实时试喷台")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Button {
                    controller.onTestVfx(settings.level)
                } label: {
                    Label("试看暴击动效", systemImage: "sparkles")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.emberGold)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                ForEach(["继续干", "又报错了", "写个接口", "太啰嗦了"], id: \.self) { chip in
                    Button(chip) {
                        sampleInput = chip
                        runSampleRewrite()
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(StudioPalette.surfaceElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(StudioPalette.border, lineWidth: 1))
                    .foregroundStyle(.white.opacity(0.85))
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                TextField("输入你的原话，比如：帮我修下这个报错", text: $sampleInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(StudioPalette.border, lineWidth: 1)
                    )
                    .onSubmit {
                        runSampleRewrite()
                    }

                Button {
                    runSampleRewrite()
                } label: {
                    Text("开喷")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(StudioPalette.ember, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if !sampleOutput.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(sampleOutput)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.95))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button {
                            sampleVariant += 1
                            runSampleRewrite(keepVariant: true)
                        } label: {
                            Label("换一句", systemImage: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                        Spacer()

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(sampleOutput, forType: .string)
                            copiedSample = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                copiedSample = false
                            }
                        } label: {
                            Text(copiedSample ? "已复制" : "复制")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
                .padding(10)
                .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(color(for: settings.level).opacity(0.35), lineWidth: 1)
                )
            }
        }
    }

    // MARK: - Tab 2: Persona Customization

    private var personaTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 7) {
                Text("给 AI 起个蔑称")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 6)], spacing: 6) {
                    ForEach(RewriteProfile.nicknamePresets, id: \.self) { preset in
                        let current = settings.aiNickname.trimmingCharacters(in: .whitespacesAndNewlines)
                        let active = (preset == "随机" && (current.isEmpty || current == "随机")) || (current == preset)
                        Button {
                            settings.aiNickname = (preset == "随机") ? "" : preset
                            runSampleRewrite(keepVariant: true)
                        } label: {
                            Text(preset)
                                .font(.system(size: 11, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(active ? StudioPalette.ember : StudioPalette.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(active ? Color.clear : StudioPalette.border, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                TextField("或者自己起一个（如：草台班子、电子砖头）", text: $settings.aiNickname)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(StudioPalette.border, lineWidth: 1)
                    )
            }

            VStack(alignment: .leading, spacing: 7) {
                Text("狠话火力模块（点选开关）")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))

                LazyVGrid(columns: gridColumns, spacing: 8) {
                    ForEach(RoastFlavor.allCases) { flavor in
                        let enabled = settings.enabledFlavors.contains(flavor)
                        Button {
                            if enabled {
                                settings.enabledFlavors.remove(flavor)
                            } else {
                                settings.enabledFlavors.insert(flavor)
                            }
                            runSampleRewrite(keepVariant: true)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(flavor.title)
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(.white)
                                    Spacer()
                                    Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 11))
                                        .foregroundStyle(enabled ? StudioPalette.ember : StudioPalette.textSecondary)
                                }
                                Text(flavor.subtitle)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(StudioPalette.textSecondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(enabled ? StudioPalette.ember.opacity(0.14) : StudioPalette.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(enabled ? StudioPalette.ember.opacity(0.5) : StudioPalette.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("我的专属狠话库（可选）")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Text("每行一条，随机拼接")
                        .font(.system(size: 10))
                        .foregroundStyle(StudioPalette.textSecondary)
                }

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $settings.customSuffix)
                        .font(.system(size: 11.5))
                        .scrollContentBackground(.hidden)
                        .frame(height: 68)
                        .padding(6)
                        .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(StudioPalette.border, lineWidth: 1)
                        )

                    if settings.customSuffix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("例如：\n再写错我就去用隔壁了\n给我全量写实，别省略！")
                            .font(.system(size: 11))
                            .foregroundStyle(StudioPalette.textSecondary.opacity(0.65))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 10)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: Settings & VFX

    private var settingsTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                Text("全局快捷键")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))

                HStack {
                    Text("触发组合")
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioPalette.textSecondary)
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
                .foregroundStyle(StudioPalette.textSecondary)
            }
            .padding(10)
            .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(StudioPalette.border, lineWidth: 1))

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("暴力美学动效（输入框周边）")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Button("测试动效") {
                        controller.onTestVfx(settings.level)
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                Picker("", selection: $settings.vfxIntensity) {
                    ForEach(VfxIntensity.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Toggle(isOn: $settings.soundEnabled) {
                    Text("打击感音效（清脆鞭响 + 低音重击）")
                        .font(.system(size: 11.5))
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(10)
            .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(StudioPalette.border, lineWidth: 1))

            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $settings.autoSend) {
                    Text("转译后自动回车发送")
                        .font(.system(size: 11.5))
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle(isOn: Binding(
                    get: { controller.launchAtLogin },
                    set: { controller.setLaunchAtLogin($0) }
                )) {
                    Text("开机自动启动")
                        .font(.system(size: 11.5))
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(10)
            .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(StudioPalette.border, lineWidth: 1))

            DisclosureGroup("进阶：接入大模型深度改写（可选）", isExpanded: $advancedExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("不填也能纯离线毫秒级使用。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.textSecondary)

                    Toggle("启用模型改写（超时自动回退本地）", isOn: $settings.llmConfig.enabled)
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
            .font(.system(size: 11.5, weight: .semibold))
            .padding(10)
            .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(StudioPalette.border, lineWidth: 1))
        }
    }

    // MARK: - Permission & Footer

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("还差一步：授予「辅助功能」权限，快捷键与输入框爆裂动效就能原地生效。")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            Text("如果系统设置里开关已经是打开状态，请选中「催AI」点左下角「-」移除后重新添加并勾选。")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    controller.onRequestPermission()
                } label: {
                    Text("打开辅助功能设置")
                        .font(.system(size: 11.5, weight: .bold))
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
        .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.45), lineWidth: 1)
        )
    }

    private var footerSection: some View {
        HStack {
            Text(settings.hotkeyPreset.usesSingleKeyTap ? "单按 右⌥ 换话术 · ⇧右⌥ 升级火力" : "\(settings.hotkeyPreset.displayLabel) 转译 · \(settings.hotkeyPreset.escalateDisplayLabel) 升级")
                .font(.system(size: 10.5))
                .foregroundStyle(StudioPalette.textSecondary)

            Spacer()

            Button("退出") {
                controller.onQuit()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(StudioPalette.textSecondary)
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
            profile: settings.makeProfile(combo: 1),
            variantIndex: sampleVariant
        )
        copiedSample = false
    }

    private func color(for level: IntensityLevel) -> Color {
        let hex = level.accentHex
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
