import CoreGraphics
import Foundation

public enum IntensityLevel: Int, CaseIterable, Codable, Identifiable, Sendable {
    case firm = 0
    case sharp = 1
    case furious = 2
    case pua = 3
    case berserk = 4

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .firm: return "冷酷甲方"
        case .sharp: return "毒舌监工"
        case .furious: return "暴躁老哥"
        case .pua: return "爹味 PUA"
        case .berserk: return "赛博屠夫"
        }
    }

    public var shortDescription: String {
        switch self {
        case .firm: return "零废话高压 · 直切结果"
        case .sharp: return "阴阳点草 · 专治摸鱼"
        case .furious: return "红温开喷 · 骂废铁电费小偷"
        case .pua: return "画饼羞辱 · 拿隔壁模型压人"
        case .berserk: return "xQc式咆哮 · 炒鱿鱼拔电线"
        }
    }

    public var heatTag: String {
        "LV.\(rawValue + 1)"
    }

    public var accentHex: UInt32 {
        switch self {
        case .firm: return 0xF59E0B
        case .sharp: return 0xFF6B1A
        case .furious: return 0xFF3B1F
        case .pua: return 0xD92662
        case .berserk: return 0xFF1744
        }
    }

    public var impactStamps: [String] {
        switch self {
        case .firm:
            return ["高压催办", "少废话！", "立刻执行", "给爷快点"]
        case .sharp:
            return ["毒舌暴击", "专治摸鱼", "长点心吧", "别糊弄！"]
        case .furious:
            return ["暴击！", "红温输出", "给爷干活！", "电费小偷！"]
        case .pua:
            return ["降维羞辱", "拿捏死死", "反思一下", "隔壁三秒"]
        case .berserk:
            return ["滚去干活！", "自己炒了自己！", "赛博处刑！", "拔你电线！"]
        }
    }

    public var badgeTitle: String {
        title
    }

    public var hudPrefix: String {
        title
    }

    public func next() -> IntensityLevel {
        let all = Self.allCases
        let nextIndex = (rawValue + 1) % all.count
        return all[nextIndex]
    }
}

public enum RoastFlavor: String, CaseIterable, Codable, Identifiable, Sendable {
    case switchModel
    case antiTodo
    case noFluff
    case cyberExecution

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .switchModel: return "威胁换模型"
        case .antiTodo: return "专治 TODO"
        case .noFluff: return "禁废话免责"
        case .cyberExecution: return "赛博断电"
        }
    }

    public var subtitle: String {
        switch self {
        case .switchModel: return "动不动就换隔壁模型/停会员"
        case .antiTodo: return "严打省略号、伪代码与半成品"
        case .noFluff: return "撕掉客套开场白与免责声明"
        case .cyberExecution: return "降级智商、拔网线、拆显卡"
        }
    }
}

public enum VfxIntensity: String, CaseIterable, Codable, Identifiable, Sendable {
    case brutal
    case crisp
    case off

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .brutal: return "狂暴满载"
        case .crisp: return "克制闪击"
        case .off: return "关闭"
        }
    }
}

public struct RewriteProfile: Equatable, Sendable {
    public static let nicknamePresets = ["随机", "电线烂铁", "废铁", "电费小偷", "电子垃圾", "人工智障", "电子宠物", "复读机"]
    public static let defaultNicknames = ["电线烂铁", "废铁", "电费小偷", "电子垃圾", "人工智障", "电子宠物", "复读机", "硅基废柴"]

    public var aiNickname: String
    public var enabledFlavors: Set<RoastFlavor>
    public var customLines: [String]
    public var comboCount: Int

    public init(
        aiNickname: String = "",
        enabledFlavors: Set<RoastFlavor> = Set(RoastFlavor.allCases),
        customLines: [String] = [],
        comboCount: Int = 1
    ) {
        self.aiNickname = aiNickname
        self.enabledFlavors = enabledFlavors
        self.customLines = customLines
        self.comboCount = max(1, comboCount)
    }

    public static func parseCustomLines(from raw: String) -> [String] {
        raw.components(separatedBy: CharacterSet(charactersIn: "\n/"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

public enum PromptIntent: String, Equatable, Sendable {
    case bugfix
    case speed
    case coding
    case general
    case empty
}

public enum PromptLanguage: String, Equatable, Sendable {
    case zh
    case en
}

public struct HotkeyModifiers: OptionSet, Equatable, Codable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let control = HotkeyModifiers(rawValue: 1 << 0)
    public static let option = HotkeyModifiers(rawValue: 1 << 1)
    public static let shift = HotkeyModifiers(rawValue: 1 << 2)
    public static let command = HotkeyModifiers(rawValue: 1 << 3)
}

public enum HotkeyPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case rightOption
    case optReturn
    case ctrlReturn
    case ctrlOptReturn

    public var id: String { rawValue }

    public var usesSingleKeyTap: Bool {
        self == .rightOption
    }

    public var displayLabel: String {
        switch self {
        case .rightOption: return "右⌥"
        case .optReturn: return "⌥↩"
        case .ctrlReturn: return "⌃↩"
        case .ctrlOptReturn: return "⌃⌥↩"
        }
    }

    public var escalateDisplayLabel: String {
        switch self {
        case .rightOption: return "⇧右⌥"
        case .optReturn: return "⌥⇧↩"
        case .ctrlReturn: return "⌃⇧↩"
        case .ctrlOptReturn: return "⌃⌥⇧↩"
        }
    }

    public var pickerTitle: String {
        switch self {
        case .rightOption: return "单按 右⌥（升级 ⇧右⌥）"
        case .optReturn: return "⌥↩（升级 ⌥⇧↩）"
        case .ctrlReturn: return "⌃↩（升级 ⌃⇧↩）"
        case .ctrlOptReturn: return "⌃⌥↩（升级 ⌃⌥⇧↩）"
        }
    }

    public var keyCode: UInt32 {
        switch self {
        case .rightOption:
            return 61 // kVK_RightOption
        case .optReturn, .ctrlReturn, .ctrlOptReturn:
            return 36 // kVK_Return
        }
    }

    public var primaryModifiers: HotkeyModifiers {
        switch self {
        case .rightOption:
            return []
        case .optReturn:
            return [.option]
        case .ctrlReturn:
            return [.control]
        case .ctrlOptReturn:
            return [.control, .option]
        }
    }

    public var escalateModifiers: HotkeyModifiers {
        switch self {
        case .rightOption:
            return [.shift]
        case .optReturn:
            return [.option, .shift]
        case .ctrlReturn:
            return [.control, .shift]
        case .ctrlOptReturn:
            return [.control, .option, .shift]
        }
    }
}

public enum TapTriggerAction: Equatable, Sendable {
    case none
    case primary
    case escalate
}

public struct RightOptionTapDetector: Sendable {
    public static let rightOptionKeyCode: UInt16 = 61
    public static let maxTapDuration: TimeInterval = 0.45

    private var isDown: Bool = false
    private var downTime: TimeInterval = 0
    private var otherKeyPressed: Bool = false
    private var shiftSeen: Bool = false
    private var disallowedModifiersSeen: Bool = false

    public init() {}

    public mutating func handleFlagsChanged(
        keyCode: UInt16,
        optionPressed: Bool,
        shiftPressed: Bool,
        controlPressed: Bool,
        commandPressed: Bool,
        now: TimeInterval
    ) -> TapTriggerAction {
        if keyCode == Self.rightOptionKeyCode {
            if optionPressed {
                isDown = true
                downTime = now
                otherKeyPressed = false
                shiftSeen = shiftPressed
                disallowedModifiersSeen = controlPressed || commandPressed
                return .none
            } else if isDown {
                let elapsed = now - downTime
                let shouldEscalate = shiftSeen || shiftPressed
                let valid = !otherKeyPressed && !disallowedModifiersSeen && elapsed >= 0 && elapsed <= Self.maxTapDuration
                reset()
                guard valid else { return .none }
                return shouldEscalate ? .escalate : .primary
            }
            return .none
        }

        if isDown {
            if shiftPressed {
                shiftSeen = true
            }
            if controlPressed || commandPressed {
                disallowedModifiersSeen = true
            }
        }
        return .none
    }

    public mutating func handleNonModifierKeyDown() {
        if isDown {
            otherKeyPressed = true
        }
    }

    public mutating func reset() {
        isDown = false
        downTime = 0
        otherKeyPressed = false
        shiftSeen = false
        disallowedModifiersSeen = false
    }
}

public struct LLMConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var baseURL: String
    public var apiKey: String
    public var model: String

    public init(
        enabled: Bool = false,
        baseURL: String = "https://api.openai.com/v1",
        apiKey: String = "",
        model: String = "gpt-4o-mini"
    ) {
        self.enabled = enabled
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
    }

    public var isConfigured: Bool {
        enabled
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public final class AppSettings: ObservableObject {
    private enum Keys {
        static let level = "aiwhip.intensityLevel"
        static let hotkeyPreset = "aiwhip.hotkeyPreset"
        static let autoSend = "aiwhip.autoSend"
        static let customSuffix = "aiwhip.customSuffix"
        static let aiNickname = "aiwhip.aiNickname"
        static let enabledFlavors = "aiwhip.enabledFlavors"
        static let vfxIntensity = "aiwhip.vfxIntensity"
        static let soundEnabled = "aiwhip.soundEnabled"
        static let dynamicIslandEnabled = "aiwhip.dynamicIslandEnabled"
        static let onlyInAITools = "aiwhip.onlyInAITools"
        static let customAllowedApps = "aiwhip.customAllowedApps"
        static let llmConfig = "aiwhip.llmConfig"
        static let todayCount = "aiwhip.todayCount"
        static let maxComboToday = "aiwhip.maxComboToday"
        static let todayDate = "aiwhip.todayDate"
        static let totalCount = "aiwhip.totalCount"
    }

    private let defaults: UserDefaults
    private let dateProvider: () -> Date

    @Published public var level: IntensityLevel {
        didSet { defaults.set(level.rawValue, forKey: Keys.level) }
    }

    @Published public var hotkeyPreset: HotkeyPreset {
        didSet { defaults.set(hotkeyPreset.rawValue, forKey: Keys.hotkeyPreset) }
    }

    @Published public var autoSend: Bool {
        didSet { defaults.set(autoSend, forKey: Keys.autoSend) }
    }

    @Published public var customSuffix: String {
        didSet { defaults.set(customSuffix, forKey: Keys.customSuffix) }
    }

    @Published public var aiNickname: String {
        didSet { defaults.set(aiNickname, forKey: Keys.aiNickname) }
    }

    @Published public var enabledFlavors: Set<RoastFlavor> {
        didSet {
            let raw = enabledFlavors.map(\.rawValue).sorted()
            defaults.set(raw, forKey: Keys.enabledFlavors)
        }
    }

    @Published public var vfxIntensity: VfxIntensity {
        didSet { defaults.set(vfxIntensity.rawValue, forKey: Keys.vfxIntensity) }
    }

    @Published public var soundEnabled: Bool {
        didSet { defaults.set(soundEnabled, forKey: Keys.soundEnabled) }
    }

    @Published public var dynamicIslandEnabled: Bool {
        didSet { defaults.set(dynamicIslandEnabled, forKey: Keys.dynamicIslandEnabled) }
    }

    @Published public var onlyInAITools: Bool {
        didSet { defaults.set(onlyInAITools, forKey: Keys.onlyInAITools) }
    }

    @Published public var customAllowedApps: String {
        didSet { defaults.set(customAllowedApps, forKey: Keys.customAllowedApps) }
    }

    @Published public var llmConfig: LLMConfig {
        didSet {
            if let encoded = try? JSONEncoder().encode(llmConfig) {
                defaults.set(encoded, forKey: Keys.llmConfig)
            }
        }
    }

    @Published public private(set) var todayCount: Int
    @Published public private(set) var maxComboToday: Int
    @Published public private(set) var totalCount: Int

    public var savedMinutesToday: Int {
        todayCount * 2
    }

    public func makeProfile(combo: Int = 1) -> RewriteProfile {
        RewriteProfile(
            aiNickname: aiNickname,
            enabledFlavors: enabledFlavors,
            customLines: RewriteProfile.parseCustomLines(from: customSuffix),
            comboCount: combo
        )
    }

    public init(defaults: UserDefaults = .standard, dateProvider: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.dateProvider = dateProvider

        if defaults.object(forKey: Keys.level) != nil,
           let saved = IntensityLevel(rawValue: defaults.integer(forKey: Keys.level)) {
            self.level = saved
        } else {
            self.level = .sharp
        }

        if let rawPreset = defaults.string(forKey: Keys.hotkeyPreset),
           let preset = HotkeyPreset(rawValue: rawPreset) {
            self.hotkeyPreset = preset
        } else {
            self.hotkeyPreset = .rightOption
        }

        self.autoSend = defaults.bool(forKey: Keys.autoSend)
        self.customSuffix = defaults.string(forKey: Keys.customSuffix) ?? ""
        self.aiNickname = defaults.string(forKey: Keys.aiNickname) ?? ""

        if let rawFlavors = defaults.array(forKey: Keys.enabledFlavors) as? [String] {
            self.enabledFlavors = Set(rawFlavors.compactMap(RoastFlavor.init(rawValue:)))
        } else {
            self.enabledFlavors = Set(RoastFlavor.allCases)
        }

        if let rawVfx = defaults.string(forKey: Keys.vfxIntensity),
           let vfx = VfxIntensity(rawValue: rawVfx) {
            self.vfxIntensity = vfx
        } else {
            self.vfxIntensity = .brutal
        }

        if defaults.object(forKey: Keys.soundEnabled) != nil {
            self.soundEnabled = defaults.bool(forKey: Keys.soundEnabled)
        } else {
            self.soundEnabled = true
        }

        if defaults.object(forKey: Keys.dynamicIslandEnabled) != nil {
            self.dynamicIslandEnabled = defaults.bool(forKey: Keys.dynamicIslandEnabled)
        } else {
            self.dynamicIslandEnabled = true
        }

        if defaults.object(forKey: Keys.onlyInAITools) != nil {
            self.onlyInAITools = defaults.bool(forKey: Keys.onlyInAITools)
        } else {
            self.onlyInAITools = true
        }

        self.customAllowedApps = defaults.string(forKey: Keys.customAllowedApps) ?? ""

        if let data = defaults.data(forKey: Keys.llmConfig),
           let decoded = try? JSONDecoder().decode(LLMConfig.self, from: data) {
            self.llmConfig = decoded
        } else {
            self.llmConfig = LLMConfig()
        }

        let today = Self.dayKey(for: dateProvider())
        let storedDate = defaults.string(forKey: Keys.todayDate)
        if storedDate == today {
            let savedTodayCount = defaults.integer(forKey: Keys.todayCount)
            self.todayCount = savedTodayCount
            self.maxComboToday = max(defaults.integer(forKey: Keys.maxComboToday), savedTodayCount > 0 ? 1 : 0)
        } else {
            self.todayCount = 0
            self.maxComboToday = 0
            defaults.set(today, forKey: Keys.todayDate)
            defaults.set(0, forKey: Keys.todayCount)
            defaults.set(0, forKey: Keys.maxComboToday)
        }

        self.totalCount = defaults.integer(forKey: Keys.totalCount)
    }

    public func incrementCount() {
        recordTrigger(combo: 1)
    }

    public func recordTrigger(combo: Int) {
        let today = Self.dayKey(for: dateProvider())
        if defaults.string(forKey: Keys.todayDate) != today {
            defaults.set(today, forKey: Keys.todayDate)
            todayCount = 0
            maxComboToday = 0
        }
        todayCount += 1
        totalCount += 1
        maxComboToday = max(maxComboToday, max(1, combo))
        defaults.set(todayCount, forKey: Keys.todayCount)
        defaults.set(maxComboToday, forKey: Keys.maxComboToday)
        defaults.set(totalCount, forKey: Keys.totalCount)
    }

    @discardableResult
    public func cycleLevel() -> IntensityLevel {
        let next = level.next()
        level = next
        return next
    }

    private static func dayKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

public enum ComposerRectResolver {
    public static func selectBestComposerRect(chain: [CGRect], windowRect: CGRect?) -> CGRect? {
        guard !chain.isEmpty else { return nil }

        guard let seedIndex = chain.firstIndex(where: { $0.width >= 40 && $0.height >= 12 && $0.height <= 360 }) else {
            if let container = chain.first(where: { $0.width >= 140 && $0.height > 360 }) {
                let insetX = min(32.0, container.width * 0.08)
                return CGRect(
                    x: container.minX + insetX,
                    y: container.minY + 18,
                    width: max(180, container.width - insetX * 2),
                    height: 88
                )
            }
            return nil
        }

        var best = chain[seedIndex]
        for candidate in chain.dropFirst(seedIndex + 1) {
            if candidate.height > 290 {
                break
            }
            if let win = windowRect, candidate.height > win.height * 0.42 {
                break
            }
            let maxAllowedWidth = windowRect.map { max(1080, $0.width * 0.96) } ?? 1200
            if candidate.width > maxAllowedWidth {
                break
            }
            if candidate.insetBy(dx: -6, dy: -6).contains(best),
               candidate.width <= best.width * 1.48 + 140,
               candidate.width >= best.width,
               candidate.height >= best.height {
                best = candidate
            }
        }
        return best
    }
}

public struct FrontmostAppContext: Equatable, Sendable {
    public let bundleID: String
    public let appName: String
    public let windowTitle: String
    public let documentURL: String

    public init(bundleID: String, appName: String, windowTitle: String, documentURL: String) {
        self.bundleID = bundleID
        self.appName = appName
        self.windowTitle = windowTitle
        self.documentURL = documentURL
    }
}

public enum AIContextDetector {
    private static let selfBundleID = "com.aiwhip.desktop"

    private static let browserBundleIDs: Set<String> = [
        "com.google.chrome",
        "com.google.chrome.canary",
        "com.apple.safari",
        "com.apple.safaritechnologypreview",
        "company.thebrowser.browser",
        "company.thebrowser.dia",
        "com.microsoft.edgemac",
        "com.brave.browser",
        "org.mozilla.firefox",
        "com.operasoftware.opera",
        "com.vivaldi.vivaldi",
        "com.kagi.kagimacos",
        "org.chromium.chromium",
        "ai.perplexity.comet"
    ]

    private static let aiDesktopBundleIDs: Set<String> = [
        "com.google.antigravity",
        "com.openai.chat",
        "com.openai.codex",
        "com.anthropic.claudefordesktop",
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.exafunction.windsurf",
        "com.codeium.windsurf",
        "com.microsoft.vscode",
        "com.microsoft.vscodeinsiders",
        "com.trae.app",
        "com.bytedance.trae",
        "dev.zed.zed",
        // Terminals (used with Claude Code, Codex CLI, OpenCode, Gemini CLI, etc.)
        "com.apple.terminal",
        "com.googlecode.iterm2",
        "dev.warp.warp-stable",
        "dev.warp.warp",
        "com.mitchellh.ghostty",
        "org.alacritty",
        "io.alacritty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "co.zeit.hyper",
        // Dedicated AI desktop clients
        "com.cherry-ai.cherrystudio",
        "xyz.chatboxapp.app",
        "ai.perplexity.mac",
        "com.poe.mac",
        "com.bytedance.doubao",
        "com.tencent.yuanbao",
        "com.moonshot.kimi",
        "com.deepseek.chat",
        "com.ollama.ollama",
        "ai.elementlabs.lmstudio",
        "jan.ai.app",
        "com.kuaishou.codeflicker.editor"
    ]

    private static let aiDesktopBundlePrefixes: [String] = [
        "com.antigravity.",
        "com.kuaishou.codeflicker."
    ]

    private static let aiWebDomains: [String] = [
        "chatgpt.com", "chat.openai.com", "claude.ai", "gemini.google.com",
        "aistudio.google.com", "deepseek.com", "kimi.com", "kimi.moonshot.cn",
        "doubao.com", "yuanbao.tencent.com", "tongyi.aliyun.com", "qianwen.com",
        "chat.qwen.ai", "perplexity.ai", "grok.com", "x.com/i/grok", "poe.com",
        "yiyan.baidu.com", "chatglm.cn", "zhipuai.cn", "coze.cn", "coze.com",
        "v0.dev", "bolt.new", "lovable.dev", "notebooklm.google.com",
        "copilot.microsoft.com", "cursor.com", "manus.im", "genspark.ai",
        "metaso.cn", "minimaxi.com", "hailuoai.com", "dataagent"
    ]

    private static let aiBrowserTabKeywords: [String] = [
        "chatgpt", "claude", "gemini", "deepseek", "kimi", "豆包", "元宝",
        "通义", "千问", "文心一言", "智谱", "清言", "扣子", "perplexity",
        "grok", "poe", "copilot", "ai studio", "notebooklm", "codex",
        "cursor", "trae", "antigravity", "manus", "海螺", "秘塔",
        "ai助手", "ai 助手", "dataagent", "data agent"
    ]

    private static let aiAppNameKeywords: [String] = [
        "antigravity", "cursor", "claude", "chatgpt", "codex", "windsurf",
        "trae", "deepseek", "kimi", "豆包", "元宝", "通义", "cherry studio",
        "chatbox", "perplexity", "grok", "lm studio", "ollama",
        "myflicker", "codeflicker", "dataagent"
    ]

    public static func isAllowed(
        context: FrontmostAppContext,
        onlyInAITools: Bool,
        customKeywordsRaw: String = ""
    ) -> Bool {
        let bundle = context.bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if bundle == selfBundleID {
            return false
        }

        if !onlyInAITools {
            return true
        }

        let appName = context.appName.lowercased()
        let title = context.windowTitle.lowercased()
        let docURL = context.documentURL.lowercased()

        let customKeywords = customKeywordsRaw
            .components(separatedBy: CharacterSet(charactersIn: ",，;；\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        if customKeywords.contains(where: { kw in
            bundle.contains(kw) || appName.contains(kw) || title.contains(kw) || docURL.contains(kw)
        }) {
            return true
        }

        if browserBundleIDs.contains(bundle) {
            if aiWebDomains.contains(where: { docURL.contains($0) }) {
                return true
            }
            if aiBrowserTabKeywords.contains(where: { title.contains($0) }) {
                return true
            }
            return false
        }

        if aiDesktopBundleIDs.contains(bundle) {
            return true
        }
        if aiDesktopBundlePrefixes.contains(where: { bundle.hasPrefix($0) }) {
            return true
        }
        if aiAppNameKeywords.contains(where: { appName.contains($0) }) {
            return true
        }

        return false
    }
}
