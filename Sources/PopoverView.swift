import AppKit
import ServiceManagement
import SwiftUI

private enum MinimalPalette {
    static let bg = Color(red: 0.067, green: 0.071, blue: 0.086)
    static let glass = Color.white.opacity(0.045)
    static let glassElevated = Color.white.opacity(0.08)
    static let hairline = Color.white.opacity(0.09)
    static let ember = Color(red: 1.0, green: 0.30, blue: 0.16)
    static let textMuted = Color.white.opacity(0.56)
    static let textSubtle = Color.white.opacity(0.36)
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
    public let onDynamicIslandToggled: (Bool) -> Void
    public let onQuit: () -> Void

    public init(
        settings: AppSettings,
        isAccessibilityTrusted: Bool,
        onHotkeyPresetChanged: @escaping (HotkeyPreset) -> Void,
        onRequestPermission: @escaping () -> Void,
        onRefreshPermission: @escaping () -> Void,
        onTestVfx: @escaping (IntensityLevel) -> Void,
        onDynamicIslandToggled: @escaping (Bool) -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.settings = settings
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.launchAtLogin = Self.readLaunchAtLoginStatus()
        self.onHotkeyPresetChanged = onHotkeyPresetChanged
        self.onRequestPermission = onRequestPermission
        self.onRefreshPermission = onRefreshPermission
        self.onTestVfx = onTestVfx
        self.onDynamicIslandToggled = onDynamicIslandToggled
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

    @State private var showingSettings: Bool = false
    @State private var sampleOutput: String = ""
    @State private var sampleVariant: Int = Int.random(in: 0..<10_000)
    @State private var advancedExpanded: Bool = false

    public init(controller: AppController) {
        self.controller = controller
        self.settings = controller.settings
    }

    public var body: some View {
        let activeAccent = color(for: settings.level)

        ZStack {
            MinimalPalette.bg.ignoresSafeArea()

            RadialGradient(
                colors: [activeAccent.opacity(0.14), Color.clear],
                center: .top,
                startRadius: 8,
                endRadius: 280
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.25), value: settings.level)

            VStack(spacing: 0) {
                topNavStrip
                    .padding(.horizontal, 18)
                    .padding(.top, 30)
                    .padding(.bottom, 10)

                if showingSettings {
                    settingsView
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else {
                    mainHomeView
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                }
            }
        }
        .frame(width: 368, height: 420)
        .preferredColorScheme(.dark)
        .onAppear {
            if sampleOutput.isEmpty {
                refreshSample()
            }
        }
    }

    // MARK: - Top Nav Strip

    private var topNavStrip: some View {
        HStack {
            if showingSettings {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showingSettings = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("返回")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.85))
                }
                .buttonStyle(.plain)

                Spacer()

                Text("调教与设置")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))

                Spacer()

                Color.clear.frame(width: 44, height: 18)
            } else {
                HStack(spacing: 7) {
                    Circle()
                        .fill(controller.isAccessibilityTrusted ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text("催AI")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                }

                Spacer()

                HStack(spacing: 12) {
                    if settings.todayCount > 0 {
                        Text("今日 \(settings.todayCount) 次")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(MinimalPalette.textSubtle)
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showingSettings = true
                        }
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(MinimalPalette.textMuted)
                            .frame(width: 26, height: 26)
                            .background(MinimalPalette.glass, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("个性化调教与设置")
                }
            }
        }
    }

    // MARK: - Main Home View (Zero Scroll, Generous Whitespace)

    private var mainHomeView: some View {
        let accent = color(for: settings.level)

        return VStack(spacing: 0) {
            if !controller.isAccessibilityTrusted {
                compactPermissionBar
                    .padding(.horizontal, 18)
                    .padding(.top, 2)
            }

            Spacer(minLength: 10)

            // Hero Persona Display
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: iconName(for: settings.level))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(accent)

                    Text(settings.level.title)
                        .font(.system(size: 25, weight: .heavy))
                        .foregroundStyle(.white)
                }

                Text(settings.level.shortDescription)
                    .font(.system(size: 12))
                    .foregroundStyle(MinimalPalette.textMuted)
            }
            .multilineTextAlignment(.center)

            Spacer(minLength: 14)

            // 5-Step Tactile Intensity Track
            HStack(spacing: 3) {
                ForEach(IntensityLevel.allCases) { level in
                    let isSelected = settings.level == level
                    let itemAccent = color(for: level)
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            settings.level = level
                        }
                        sampleVariant += 1
                        refreshSample()
                    } label: {
                        Text(shortTierLabel(for: level))
                            .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? .white : MinimalPalette.textMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isSelected ? itemAccent.opacity(0.24) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(isSelected ? itemAccent.opacity(0.85) : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(MinimalPalette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(MinimalPalette.hairline, lineWidth: 0.8)
            )
            .padding(.horizontal, 18)

            Spacer(minLength: 14)

            // Single Clean Live Quote Card
            VStack(alignment: .leading, spacing: 12) {
                Text(sampleOutput)
                    .font(.system(size: 13))
                    .lineSpacing(4)
                    .foregroundStyle(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)

                HStack(spacing: 14) {
                    Spacer()

                    Button {
                        sampleVariant += 1
                        refreshSample()
                    } label: {
                        Label("换一句", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(MinimalPalette.textMuted)
                    }
                    .buttonStyle(.plain)

                    Button {
                        controller.onTestVfx(settings.level)
                    } label: {
                        Label("试动效", systemImage: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(MinimalPalette.glass, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(MinimalPalette.hairline, lineWidth: 0.8)
            )
            .padding(.horizontal, 18)

            Spacer(minLength: 12)

            // Single Quiet Footer Line
            Text(
                settings.hotkeyPreset.usesSingleKeyTap
                    ? "单按 右⌥ 原地转译 · ⇧右⌥ 升级"
                    : "按 \(settings.hotkeyPreset.displayLabel) 原地转译 · \(settings.hotkeyPreset.escalateDisplayLabel) 升级"
            )
            .font(.system(size: 11))
            .foregroundStyle(MinimalPalette.textSubtle)
            .padding(.bottom, 14)
        }
    }

    private var compactPermissionBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(Color.orange)

            Text("需辅助功能权限")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))

            Spacer()

            Button {
                controller.onRequestPermission()
            } label: {
                Text("去授权")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(Color.orange, in: Capsule())
            }
            .buttonStyle(.plain)

            Button {
                controller.onRefreshPermission()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 22, height: 22)
                    .background(Color.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("若系统设置看似已开启但未生效，请先点「-」移除旧记录再重新添加勾选")
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(Color.orange.opacity(0.11), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.8))
    }

    // MARK: - Settings & Personalization View

    private var settingsView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if !controller.isAccessibilityTrusted {
                    Text("提示：更新重装后若系统设置开关看似开启却未生效，请在「辅助功能」里选中「催AI」点「-」移除后重新添加勾选。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.orange.opacity(0.9))
                        .padding(10)
                        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                // 1. Personalization
                VStack(alignment: .leading, spacing: 10) {
                    Text("个性化人设")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(MinimalPalette.textMuted)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("AI 蔑称")
                            .font(.system(size: 11))
                            .foregroundStyle(MinimalPalette.textSubtle)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 6)], spacing: 6) {
                            ForEach(RewriteProfile.nicknamePresets, id: \.self) { preset in
                                let current = settings.aiNickname.trimmingCharacters(in: .whitespacesAndNewlines)
                                let active = (preset == "随机" && (current.isEmpty || current == "随机")) || (current == preset)
                                Button {
                                    settings.aiNickname = (preset == "随机") ? "" : preset
                                    refreshSample()
                                } label: {
                                    Text(preset)
                                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                                        .foregroundStyle(active ? .white : MinimalPalette.textMuted)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(active ? MinimalPalette.ember.opacity(0.24) : Color.black.opacity(0.24))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .strokeBorder(active ? MinimalPalette.ember.opacity(0.75) : MinimalPalette.hairline, lineWidth: 0.8)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        TextField("自定义蔑称（如：电子砖头）", text: $settings.aiNickname)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(MinimalPalette.hairline, lineWidth: 0.8))

                        Text("狠话模块")
                            .font(.system(size: 11))
                            .foregroundStyle(MinimalPalette.textSubtle)
                            .padding(.top, 2)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                            ForEach(RoastFlavor.allCases) { flavor in
                                let enabled = settings.enabledFlavors.contains(flavor)
                                Button {
                                    if enabled {
                                        settings.enabledFlavors.remove(flavor)
                                    } else {
                                        settings.enabledFlavors.insert(flavor)
                                    }
                                    refreshSample()
                                } label: {
                                    HStack {
                                        Text(flavor.title)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(.white.opacity(enabled ? 0.95 : 0.6))
                                        Spacer()
                                        Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 11))
                                            .foregroundStyle(enabled ? MinimalPalette.ember : MinimalPalette.textSubtle)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(enabled ? MinimalPalette.ember.opacity(0.14) : Color.black.opacity(0.22))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(enabled ? MinimalPalette.ember.opacity(0.5) : MinimalPalette.hairline, lineWidth: 0.8)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Text("专属狠话（每行一条，可选）")
                            .font(.system(size: 11))
                            .foregroundStyle(MinimalPalette.textSubtle)
                            .padding(.top, 2)

                        TextEditor(text: $settings.customSuffix)
                            .font(.system(size: 11.5))
                            .scrollContentBackground(.hidden)
                            .frame(height: 52)
                            .padding(6)
                            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(MinimalPalette.hairline, lineWidth: 0.8))
                    }
                    .padding(11)
                    .background(MinimalPalette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(MinimalPalette.hairline, lineWidth: 0.8))
                }

                // 2. Interaction & VFX
                VStack(alignment: .leading, spacing: 8) {
                    Text("交互与动效")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(MinimalPalette.textMuted)

                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text("快捷键")
                                .font(.system(size: 12))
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

                        HStack {
                            Text("输入动效")
                                .font(.system(size: 12))
                            Spacer()
                            Picker("", selection: $settings.vfxIntensity) {
                                ForEach(VfxIntensity.allCases) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 196)
                        }

                        Toggle("仅在 AI 工具中生效", isOn: $settings.onlyInAITools)
                            .font(.system(size: 12))
                            .toggleStyle(.switch)
                            .controlSize(.small)

                        if settings.onlyInAITools {
                            TextField("额外允许的应用或网页词（逗号分隔，可选）", text: $settings.customAllowedApps)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(MinimalPalette.hairline, lineWidth: 0.8))
                        }

                        Toggle("收起为顶部灵动岛", isOn: Binding(
                            get: { settings.dynamicIslandEnabled },
                            set: { newValue in
                                settings.dynamicIslandEnabled = newValue
                                controller.onDynamicIslandToggled(newValue)
                            }
                        ))
                        .font(.system(size: 12))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                        Toggle("打击音效", isOn: $settings.soundEnabled)
                            .font(.system(size: 12))
                            .toggleStyle(.switch)
                            .controlSize(.small)

                        Toggle("转译后自动发送", isOn: $settings.autoSend)
                            .font(.system(size: 12))
                            .toggleStyle(.switch)
                            .controlSize(.small)

                        Toggle("开机自动启动", isOn: Binding(
                            get: { controller.launchAtLogin },
                            set: { controller.setLaunchAtLogin($0) }
                        ))
                        .font(.system(size: 12))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(11)
                    .background(MinimalPalette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(MinimalPalette.hairline, lineWidth: 0.8))
                }

                // 3. Advanced LLM (Collapsed)
                DisclosureGroup("大模型深度改写（可选）", isExpanded: $advancedExpanded) {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("启用模型改写（超时自动回退本地）", isOn: $settings.llmConfig.enabled)
                            .font(.system(size: 11.5))
                            .toggleStyle(.switch)
                            .controlSize(.small)

                        if settings.llmConfig.enabled {
                            TextField("Base URL", text: $settings.llmConfig.baseURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11))
                            SecureField("API Key", text: $settings.llmConfig.apiKey)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11))
                            TextField("Model", text: $settings.llmConfig.model)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11))
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.system(size: 11.5, weight: .medium))
                .padding(11)
                .background(MinimalPalette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(MinimalPalette.hairline, lineWidth: 0.8))

                HStack {
                    Spacer()
                    Button("退出 催AI") {
                        controller.onQuit()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(MinimalPalette.textSubtle)
                    Spacer()
                }
                .padding(.top, 2)
                .padding(.bottom, 8)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
        }
    }

    // MARK: - Helpers

    private func refreshSample() {
        sampleOutput = RewriteEngine.rewrite(
            raw: "继续干",
            level: settings.level,
            profile: settings.makeProfile(combo: 1),
            variantIndex: sampleVariant
        )
    }

    private func shortTierLabel(for level: IntensityLevel) -> String {
        switch level {
        case .firm: return "甲方"
        case .sharp: return "监工"
        case .furious: return "老哥"
        case .pua: return "PUA"
        case .berserk: return "屠夫"
        }
    }

    private func iconName(for level: IntensityLevel) -> String {
        switch level {
        case .firm: return "bolt.horizontal.fill"
        case .sharp: return "quote.bubble.fill"
        case .furious: return "flame.fill"
        case .pua: return "crown.fill"
        case .berserk: return "bolt.shield.fill"
        }
    }

    private func color(for level: IntensityLevel) -> Color {
        let hex = level.accentHex
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
