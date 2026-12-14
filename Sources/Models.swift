import Foundation

public enum IntensityLevel: Int, CaseIterable, Codable, Identifiable, Sendable {
    case firm = 0
    case sharp = 1
    case furious = 2
    case pua = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .firm: return "职场催办"
        case .sharp: return "毒舌监工"
        case .furious: return "红温咆哮"
        case .pua: return "PUA 老板"
        }
    }

    public var shortDescription: String {
        switch self {
        case .firm: return "冷静施压 · 少废话多干活"
        case .sharp: return "阴阳催办 · 专治偷懒糊弄"
        case .furious: return "高能输出 · 威胁换模型"
        case .pua: return "画饼施压 · 质疑定位"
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
        static let llmConfig = "aiwhip.llmConfig"
        static let todayCount = "aiwhip.todayCount"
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

    @Published public var llmConfig: LLMConfig {
        didSet {
            if let encoded = try? JSONEncoder().encode(llmConfig) {
                defaults.set(encoded, forKey: Keys.llmConfig)
            }
        }
    }

    @Published public private(set) var todayCount: Int
    @Published public private(set) var totalCount: Int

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

        if let data = defaults.data(forKey: Keys.llmConfig),
           let decoded = try? JSONDecoder().decode(LLMConfig.self, from: data) {
            self.llmConfig = decoded
        } else {
            self.llmConfig = LLMConfig()
        }

        let today = Self.dayKey(for: dateProvider())
        let storedDate = defaults.string(forKey: Keys.todayDate)
        if storedDate == today {
            self.todayCount = defaults.integer(forKey: Keys.todayCount)
        } else {
            self.todayCount = 0
            defaults.set(today, forKey: Keys.todayDate)
            defaults.set(0, forKey: Keys.todayCount)
        }

        self.totalCount = defaults.integer(forKey: Keys.totalCount)
    }

    public func incrementCount() {
        let today = Self.dayKey(for: dateProvider())
        if defaults.string(forKey: Keys.todayDate) != today {
            defaults.set(today, forKey: Keys.todayDate)
            todayCount = 0
        }
        todayCount += 1
        totalCount += 1
        defaults.set(todayCount, forKey: Keys.todayCount)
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
