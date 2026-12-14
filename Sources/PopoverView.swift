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
    static let bg = Color(red: 0.067, green: 0.071, blue: 0.086)
    static let glass = Color.white.opacity(0.042)
    static let glassElevated = Color.white.opacity(0.072)
    static let hairline = Color.white.opacity(0.09)
    static let ember = Color(red: 1.0, green: 0.30, blue: 0.16)
    static let emberGold = Color(red: 1.0, green: 0.74, blue: 0.24)
    static let textMuted = Color.white.opacity(0.55)
    static let textSubtle = Color.white.opacity(0.38)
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
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    public init(controller: AppController) {
        self.controller = controller
        self.settings = controller.settings
    }

    public var body: some View {
        let activeAccent = color(for: settings.level)

        ZStack {
            StudioPalette.bg.ignoresSafeArea()

            // Subtle ambient radial tint keyed to active intensity tier
            RadialGradient(
                colors: [activeAccent.opacity(0.14), Color.clear],
                center: .top,
                startRadius: 10,
                endRadius: 340
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.25), value: settings.level)

            VStack(spacing: 0) {
                // Top area leaving room for macOS unified titlebar traffic lights
                VStack(alignment: .leading, spacing: 11) {
                    headerSection
                    telemetryStrip
                    tabSwitcher
                }
                .padding(.horizontal, 16)
                .padding(.top, 30)
                .padding(.bottom, 12)

                Rectangle()
                    .fill(StudioPalette.hairline)
                    .frame(height: 0.5)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        switch selectedTab {
                        case .fire:
                            fireTabContent
                        case .persona:
                            personaTabContent
                        case .settings:
                            settingsTabContent
                        }
                    }
                    .padding(16)
                }

                Rectangle()
                    .fill(StudioPalette.hairline)
                    .frame(height: 0.5)

                footerSection
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
        }
        .frame(width: 420, height: 630)
        .preferredColorScheme(.dark)
        .onAppear {
            if sampleOutput.isEmpty {
                runSampleRewrite()
            }
        }
    }

    // MARK: - Header, Telemetry & Tabs

    private var headerSection: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 1.0, green: 0.44, blue: 0.18), Color(red: 0.86, green: 0.12, blue: 0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 28, height: 28)
                    .shadow(color: StudioPalette.ember.opacity(0.35), radius: 6, x: 0, y: 2)
                Image(systemName: "bolt.fill")
                    .font(.system(size: 13.5, weight: .black))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 7) {
                    Text("催AI")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(.white)

                    HStack(spacing: 4) {
                        Circle()
                            .fill(controller.isAccessibilityTrusted ? Color.green : Color.orange)
                            .frame(width: 6, height: 6)
                        Text(controller.isAccessibilityTrusted ? "随时开喷" : "待授权限")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(controller.isAccessibilityTrusted ? Color.green.opacity(0.95) : Color.orange)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        (controller.isAccessibilityTrusted ? Color.green : Color.orange).opacity(0.12),
                        in: Capsule()
                    )
                }

                Text("全局一键原地转译 · 关闭窗口后仍在侧边栏常驻")
                    .font(.system(size: 10))
                    .foregroundStyle(StudioPalette.textSubtle)
            }

            Spacer()

            Text(settings.hotkeyPreset.usesSingleKeyTap ? "1键 \(settings.hotkeyPreset.displayLabel)" : settings.hotkeyPreset.displayLabel)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(StudioPalette.glassElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(StudioPalette.hairline, lineWidth: 0.8)
                )
                .foregroundStyle(.white.opacity(0.88))
        }
    }

    private var telemetryStrip: some View {
        HStack(spacing: 0) {
            telemetryCell(label: "今日出气", value: "\(settings.todayCount) 次", tint: StudioPalette.ember)
            dividerLine
            telemetryCell(label: "少生闷气", value: "\(settings.savedMinutesToday) 分钟", tint: StudioPalette.emberGold)
            dividerLine
            if settings.maxComboToday >= 2 {
                telemetryCell(label: "最高连击", value: "×\(settings.maxComboToday)", tint: Color.pink)
            } else {
                telemetryCell(label: "当前档位", value: settings.level.heatTag, tint: color(for: settings.level))
            }
        }
        .padding(.vertical, 7)
        .background(StudioPalette.glass, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(StudioPalette.hairline, lineWidth: 0.8)
        )
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(StudioPalette.hairline)
            .frame(width: 0.8, height: 14)
    }

    private func telemetryCell(label: String, value: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(StudioPalette.textMuted)
            Text(value)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity)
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
                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? .white : StudioPalette.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(active ? Color.white.opacity(0.13) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(active ? Color.white.opacity(0.14) : Color.clear, lineWidth: 0.6)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(StudioPalette.glass, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(StudioPalette.hairline, lineWidth: 0.8)
        )
    }

    // MARK: - Tab 1: Fire Console

    private var fireTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !controller.isAccessibilityTrusted {
                permissionBanner
            }

            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("火力人格")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                    Spacer()
                    Text("按 \(settings.hotkeyPreset.escalateDisplayLabel) 随时升级")
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.textSubtle)
                }

                let firstFour = IntensityLevel.allCases.filter { $0 != .berserk }
                LazyVGrid(columns: gridColumns, spacing: 9) {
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
            withAnimation(.easeInOut(duration: 0.16)) {
                settings.level = level
            }
            sampleVariant += 1
            runSampleRewrite(keepVariant: true)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: iconName(for: level))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(isSelected ? accent : StudioPalette.textMuted)

                    Text(level.title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)

                    Spacer(minLength: 0)

                    Text(level.heatTag)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            (isSelected ? accent.opacity(0.24) : Color.white.opacity(0.06)),
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                        )
                        .foregroundStyle(isSelected ? accent : StudioPalette.textMuted)
                }

                Text(level.shortDescription)
                    .font(.system(size: 10.5))
                    .foregroundStyle(isSelected ? .white.opacity(0.80) : StudioPalette.textMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, isWide ? 10 : 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: [accent.opacity(0.20), accent.opacity(0.08)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            : AnyShapeStyle(StudioPalette.glass)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: [accent.opacity(0.95), accent.opacity(0.45)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            : AnyShapeStyle(StudioPalette.hairline),
                        lineWidth: isSelected ? 1.4 : 0.8
                    )
            )
            .shadow(color: isSelected ? accent.opacity(0.24) : .clear, radius: 10, x: 0, y: 3)
        }
        .buttonStyle(.plain)
    }

    private var sandboxSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("实时试喷台")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                Spacer()
                Button {
                    controller.onTestVfx(settings.level)
                } label: {
                    Label("试看暴击动效", systemImage: "sparkles")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.emberGold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(StudioPalette.emberGold.opacity(0.12), in: Capsule())
                        .overlay(Capsule().strokeBorder(StudioPalette.emberGold.opacity(0.28), lineWidth: 0.7))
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
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(StudioPalette.glassElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(StudioPalette.hairline, lineWidth: 0.7))
                    .foregroundStyle(.white.opacity(0.82))
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                TextField("输入你的原话，比如：帮我修下这个报错", text: $sampleInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(StudioPalette.hairline, lineWidth: 0.8)
                    )
                    .onSubmit {
                        runSampleRewrite()
                    }

                Button {
                    runSampleRewrite()
                } label: {
                    Text("开喷")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            LinearGradient(
                                colors: [color(for: settings.level), color(for: settings.level).opacity(0.75)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }

            if !sampleOutput.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .top, spacing: 9) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(color(for: settings.level))
                            .frame(width: 2.5)

                        Text(sampleOutput)
                            .font(.system(size: 12.5))
                            .lineSpacing(3)
                            .foregroundStyle(.white.opacity(0.94))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 8) {
                        Button {
                            sampleVariant += 1
                            runSampleRewrite(keepVariant: true)
                        } label: {
                            Label("换一句", systemImage: "arrow.triangle.2.circlepath")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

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
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(11)
                .background(StudioPalette.glass, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(StudioPalette.hairline, lineWidth: 0.8)
                )
            }
        }
    }

    // MARK: - Tab 2: Persona Customization

    private var personaTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("给 AI 起个蔑称")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 7)], spacing: 7) {
                    ForEach(RewriteProfile.nicknamePresets, id: \.self) { preset in
                        let current = settings.aiNickname.trimmingCharacters(in: .whitespacesAndNewlines)
                        let active = (preset == "随机" && (current.isEmpty || current == "随机")) || (current == preset)
                        Button {
                            settings.aiNickname = (preset == "随机") ? "" : preset
                            runSampleRewrite(keepVariant: true)
                        } label: {
                            Text(preset)
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? .white : StudioPalette.textMuted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(active ? StudioPalette.ember.opacity(0.24) : StudioPalette.glass)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(active ? StudioPalette.ember.opacity(0.75) : StudioPalette.hairline, lineWidth: 0.9)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                TextField("或者自己起一个（如：草台班子、电子砖头）", text: $settings.aiNickname)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(StudioPalette.hairline, lineWidth: 0.8)
                    )
            }
            .padding(12)
            .background(StudioPalette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 0.8))

            VStack(alignment: .leading, spacing: 8) {
                Text("狠话火力模块（点选开关）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))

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
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.white)
                                    Spacer()
                                    Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 12))
                                        .foregroundStyle(enabled ? StudioPalette.ember : StudioPalette.textSubtle)
                                }
                                Text(flavor.subtitle)
                                    .font(.system(size: 10))
                                    .foregroundStyle(StudioPalette.textMuted)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(enabled ? StudioPalette.ember.opacity(0.14) : Color.black.opacity(0.22))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(enabled ? StudioPalette.ember.opacity(0.55) : StudioPalette.hairline, lineWidth: 0.9)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(12)
            .background(StudioPalette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 0.8))

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("我的专属狠话库（可选）")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                    Spacer()
                    Text("每行一条，随机拼接")
                        .font(.system(size: 10))
                        .foregroundStyle(StudioPalette.textSubtle)
                }

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $settings.customSuffix)
                        .font(.system(size: 12))
                        .scrollContentBackground(.hidden)
                        .frame(height: 76)
                        .padding(8)
                        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(StudioPalette.hairline, lineWidth: 0.8)
                        )

                    if settings.customSuffix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("例如：\n再写错我就去用隔壁了\n给我全量写实，别省略！")
                            .font(.system(size: 11.5))
                            .foregroundStyle(StudioPalette.textSubtle)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 12)
                            .allowsHitTesting(false)
                    }
                }
            }
            .padding(12)
            .background(StudioPalette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 0.8))
        }
    }

    // MARK: - Tab 3: Settings & VFX

    private var settingsTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("全局快捷键")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))

                HStack {
                    Text("触发组合")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textMuted)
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
                .foregroundStyle(StudioPalette.textSubtle)
            }
            .padding(12)
            .background(StudioPalette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 0.8))

            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("暴力美学动效（输入框周边）")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                    Spacer()
                    Button("测试动效") {
                        controller.onTestVfx(settings.level)
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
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
                        .font(.system(size: 12))
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(12)
            .background(StudioPalette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 0.8))

            VStack(alignment: .leading, spacing: 9) {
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
            .padding(12)
            .background(StudioPalette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 0.8))

            DisclosureGroup("进阶：接入大模型深度改写（可选）", isExpanded: $advancedExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("不填也能纯离线毫秒级使用。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.textSubtle)

                    Toggle("启用模型改写（超时自动回退本地）", isOn: $settings.llmConfig.enabled)
                        .font(.system(size: 12))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    if settings.llmConfig.enabled {
                        TextField("Base URL（OpenAI 兼容）", text: $settings.llmConfig.baseURL)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))

                        SecureField("API Key", text: $settings.llmConfig.apiKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))

                        TextField("Model（如 gpt-4o-mini）", text: $settings.llmConfig.model)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                    }
                }
                .padding(.top, 8)
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(12)
            .background(StudioPalette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 0.8))
        }
    }

    // MARK: - Permission & Footer

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.orange)
                Text("需要「辅助功能」权限才能原地替换输入框与触发动效")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
            }

            Text("若系统设置里开关看似已打开，请先选中「催AI」点左下角「-」移除，再重新添加勾选。")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    controller.onRequestPermission()
                } label: {
                    Text("去授权")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(Color.orange, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    controller.onRefreshPermission()
                } label: {
                    Text("刷新状态")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.86))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .overlay(Capsule().strokeBorder(StudioPalette.hairline, lineWidth: 0.7))
                }
                .buttonStyle(.plain)

                Spacer()
            }
        }
        .padding(11)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.9)
        )
    }

    private var footerSection: some View {
        HStack {
            Text(settings.hotkeyPreset.usesSingleKeyTap ? "单按 右⌥ 换话术 · ⇧右⌥ 升级火力" : "\(settings.hotkeyPreset.displayLabel) 转译 · \(settings.hotkeyPreset.escalateDisplayLabel) 升级")
                .font(.system(size: 10.5))
                .foregroundStyle(StudioPalette.textSubtle)

            Spacer()

            Button("退出") {
                controller.onQuit()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(StudioPalette.textMuted)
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
