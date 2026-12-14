import Foundation

public struct ExtractedPrompt: Equatable, Sendable {
    public let leadingCommand: String
    public let body: String
    public let codeBlocks: [String]

    public init(leadingCommand: String, body: String, codeBlocks: [String]) {
        self.leadingCommand = leadingCommand
        self.body = body
        self.codeBlocks = codeBlocks
    }
}

public enum RewriteEngine {
    public static func detectLanguage(_ text: String) -> PromptLanguage {
        var cjkCount = 0
        var nonWhitespaceCount = 0

        for scalar in text.unicodeScalars {
            if !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                nonWhitespaceCount += 1
            }
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                cjkCount += 1
            }
        }

        guard nonWhitespaceCount > 0 else { return .zh }
        let ratio = Double(cjkCount) / Double(nonWhitespaceCount)
        return (cjkCount >= 2 || ratio >= 0.15) ? .zh : .en
    }

    public static func extractStructure(_ raw: String) -> ExtractedPrompt {
        let codePattern = #"```[\s\S]*?```"#
        var codeBlocks: [String] = []
        var working = raw

        if let regex = try? NSRegularExpression(pattern: codePattern, options: []) {
            let nsRange = NSRange(working.startIndex..<working.endIndex, in: working)
            let matches = regex.matches(in: working, options: [], range: nsRange)
            for match in matches {
                if let range = Range(match.range, in: working) {
                    codeBlocks.append(String(working[range]))
                }
            }
            for match in matches.reversed() {
                if let range = Range(match.range, in: working) {
                    working.replaceSubrange(range, with: "")
                }
            }
        }

        working = working.trimmingCharacters(in: .whitespacesAndNewlines)

        var leadingCommand = ""
        let cmdPattern = #"^\/[a-zA-Z0-9_-]+(?:\s+|$)"#
        if let cmdRegex = try? NSRegularExpression(pattern: cmdPattern, options: []),
           let match = cmdRegex.firstMatch(in: working, options: [], range: NSRange(working.startIndex..<working.endIndex, in: working)),
           let range = Range(match.range, in: working) {
            let matched = String(working[range])
            leadingCommand = matched.trimmingCharacters(in: .whitespacesAndNewlines) + " "
            working.removeSubrange(range)
        }

        let body = working.trimmingCharacters(in: .whitespacesAndNewlines)
        return ExtractedPrompt(leadingCommand: leadingCommand, body: body, codeBlocks: codeBlocks)
    }

    public static func detectIntent(_ body: String, hasCodeBlocks: Bool) -> PromptIntent {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty && !hasCodeBlocks {
            return .empty
        }

        let lower = trimmed.lowercased()

        let bugfixKeywords = [
            "报错", "错误", "异常", "失败", "还是不行", "又错了", "没生效", "不生效",
            "修", "排查", "崩溃", "卡死", "bug", "error", "exception", "crash",
            "fail", "broken", "still not", "doesn't work", "does not work", "stack trace"
        ]
        if bugfixKeywords.contains(where: { lower.contains($0) }) {
            return .bugfix
        }

        let speedKeywords = [
            "快点", "太慢", "简短", "精简", "直接", "别废话", "总结", "太长", "啰嗦",
            "fast", "brief", "concise", "shorter", "tldr", "just give", "stop explaining"
        ]
        if speedKeywords.contains(where: { lower.contains($0) }) {
            return .speed
        }

        let codingKeywords = [
            "实现", "加上", "重构", "写一个", "写个", "优化", "改动", "修改", "接口",
            "组件", "函数", "方法", "脚本", "测试", "代码", "refactor", "implement",
            "add", "build", "write", "create", "function", "component", "api", "test"
        ]
        if hasCodeBlocks || codingKeywords.contains(where: { lower.contains($0) }) {
            return .coding
        }

        return .general
    }

    public static func stripPoliteness(_ body: String, language: PromptLanguage) -> String {
        let original = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.isEmpty else { return "" }

        var result = original

        switch language {
        case .zh:
            let prefixes = [
                "不好意思打扰一下", "不好意思", "打扰一下", "请问一下", "请问",
                "麻烦你帮我", "麻烦帮我", "麻烦你", "麻烦",
                "辛苦你帮我", "辛苦帮我", "辛苦你", "辛苦",
                "请帮我", "请你帮我", "请你", "请",
                "能不能帮我", "可以帮我", "能否帮我", "帮我", "帮忙",
                "能否", "能不能", "可以"
            ].sorted { $0.count > $1.count }

            let suffixes = [
                "非常感谢", "谢谢啦", "谢谢你", "谢谢", "感谢", "多谢",
                "麻烦了", "辛苦了", "拜托了", "拜托", "好吗", "可以吗", "行吗"
            ].sorted { $0.count > $1.count }

            let punctuation = CharacterSet(charactersIn: "，,。.:：!！?？~～ \t\n")

            var changed = true
            while changed {
                changed = false
                result = result.trimmingCharacters(in: punctuation)
                for prefix in prefixes {
                    if result.hasPrefix(prefix) {
                        result = String(result.dropFirst(prefix.count))
                        changed = true
                        break
                    }
                }
            }

            changed = true
            while changed {
                changed = false
                result = result.trimmingCharacters(in: punctuation)
                for suffix in suffixes {
                    if result.hasSuffix(suffix) {
                        result = String(result.dropLast(suffix.count))
                        changed = true
                        break
                    }
                }
            }

            result = result.trimmingCharacters(in: punctuation)

        case .en:
            let prefixPatterns = [
                #"^(?:hey|hi|hello)[\s,!:.-]+"#,
                #"^sorry\s+to\s+bother(?:\s+you)?[\s,!:.-]*"#,
                #"^(?:could|would|can)\s+you\s+(?:please\s+)?(?:help\s+me\s+(?:to\s+)?)?"#,
                #"^would\s+you\s+mind\s+"#,
                #"^if\s+possible[\s,!:.-]*"#,
                #"^please[\s,!:.-]+"#
            ]
            let suffixPatterns = [
                #"[\s,!.?-]*thanks\s+in\s+advance[\s,!.]*$"#,
                #"[\s,!.?-]*thank\s+you(?:\s+so\s+much|\s+very\s+much)?[\s,!.]*$"#,
                #"[\s,!.?-]*thanks[\s,!.]*$"#,
                #"[\s,!.?-]*if\s+(?:you\s+can|possible)[\s,!.]*$"#,
                #"[\s,!.?-]*please[\s,!.]*$"#
            ]

            var changed = true
            while changed {
                changed = false
                for pattern in prefixPatterns {
                    if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                       let match = regex.firstMatch(in: result, options: [], range: NSRange(result.startIndex..<result.endIndex, in: result)),
                       let range = Range(match.range, in: result),
                       !range.isEmpty {
                        result.removeSubrange(range)
                        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
                        changed = true
                        break
                    }
                }
            }

            changed = true
            while changed {
                changed = false
                for pattern in suffixPatterns {
                    if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                       let match = regex.firstMatch(in: result, options: [], range: NSRange(result.startIndex..<result.endIndex, in: result)),
                       let range = Range(match.range, in: result),
                       !range.isEmpty {
                        result.removeSubrange(range)
                        result = result.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n,.;:!?"))
                        changed = true
                        break
                    }
                }
            }
        }

        let cleaned = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? original : cleaned
    }

    public static func rewrite(
        raw: String,
        level: IntensityLevel,
        customSuffix: String = "",
        variantIndex: Int = 0
    ) -> String {
        let extracted = extractStructure(raw)
        let intent = detectIntent(extracted.body, hasCodeBlocks: !extracted.codeBlocks.isEmpty)
        let trimmedSuffix = customSuffix.trimmingCharacters(in: .whitespacesAndNewlines)

        if intent == .empty {
            let pool = emptyStandalonePool(level: level)
            var standalone = pick(pool, seed: mix(variantIndex, salt: 0x101 + level.rawValue))
            if !trimmedSuffix.isEmpty {
                standalone += " " + trimmedSuffix
            }
            return extracted.leadingCommand + standalone
        }

        let language = detectLanguage(extracted.body.isEmpty ? raw : extracted.body)
        let core = stripPoliteness(extracted.body, language: language)

        let naturalText: String
        if core.isEmpty && !extracted.codeBlocks.isEmpty {
            let pool = codeOnlyPool(level: level, language: language)
            naturalText = pick(pool, seed: mix(variantIndex, salt: 0x202 + level.rawValue))
        } else {
            switch language {
            case .zh:
                naturalText = composeChinese(core: core, level: level, intent: intent, variantIndex: variantIndex)
            case .en:
                naturalText = composeEnglish(core: core, level: level, intent: intent, variantIndex: variantIndex)
            }
        }

        var head = extracted.leadingCommand + naturalText
        if !trimmedSuffix.isEmpty {
            head += " " + trimmedSuffix
        }

        if extracted.codeBlocks.isEmpty {
            return head
        }
        return head + "\n\n" + extracted.codeBlocks.joined(separator: "\n\n")
    }

    // MARK: - Composable Natural Generators

    private static func isShortChineseCommand(_ core: String) -> Bool {
        let trimmed = trimTrailingSentencePunctuation(core)
        let sentenceBreakers = CharacterSet(charactersIn: "，,。；;！？!?\n")
        if trimmed.rangeOfCharacter(from: sentenceBreakers) != nil {
            return false
        }
        return trimmed.count <= 4
    }

    private static func isShortEnglishCommand(_ core: String) -> Bool {
        let trimmed = trimTrailingSentencePunctuation(core)
        let words = trimmed.split(whereSeparator: { $0.isWhitespace })
        return words.count <= 3 && !trimmed.contains(",") && !trimmed.contains(";")
    }

    private static func trimTrailingSentencePunctuation(_ text: String) -> String {
        let punct = CharacterSet(charactersIn: "。，,！!？?；;：: \t\n")
        return text.trimmingCharacters(in: punct)
    }

    private static func composeChinese(
        core: String,
        level: IntensityLevel,
        intent: PromptIntent,
        variantIndex: Int
    ) -> String {
        let cleanCore = trimTrailingSentencePunctuation(core)
        let coreKeepQuestion = (core.hasSuffix("？") || core.hasSuffix("?"))
            ? cleanCore + "？"
            : cleanCore

        if isShortChineseCommand(cleanCore) {
            return composeShortChinese(core: cleanCore, level: level, variantIndex: variantIndex)
        }

        // Cycle through 6 distinct syntactic structures so consecutive rewrites vary rhythm, length, and tone.
        let structureIndex = abs(mix(variantIndex, salt: 0x313)) % 6
        let s1 = mix(variantIndex, salt: 0x401 + level.rawValue * 17)
        let s2 = mix(variantIndex, salt: 0x509 + intent.rawValue.count * 31)
        let s3 = mix(variantIndex, salt: 0x617 + level.rawValue * 53)

        switch structureIndex {
        case 0:
            // Spoken opener + comma + core + intent-aware closer (NO colons)
            let opener = pick(zhOpeners(level: level), seed: s1)
            let closer = pick(zhClosers(level: level, intent: intent), seed: s2)
            let midEnd = coreKeepQuestion.hasSuffix("？") ? "" : "，"
            return "\(opener)，\(coreKeepQuestion)\(midEnd)\(closer)"

        case 1:
            // Core first + sharp follow-up complaint/demand
            let followup = pick(zhFollowups(level: level, intent: intent), seed: s2)
            let joiner = coreKeepQuestion.hasSuffix("？") ? "" : (s3 % 2 == 0 ? "，" : "。")
            return "\(coreKeepQuestion)\(joiner)\(followup)"

        case 2:
            // Short exclamation + verb lead + core + punchy closer
            let exclaim = pick(zhExclaims(level: level), seed: s1)
            let lead = pick(zhActionLeads(level: level), seed: s3)
            let closer = pick(zhShortTails(level: level), seed: s2)
            let sep = coreKeepQuestion.hasSuffix("？") ? "" : "，"
            return "\(exclaim)\(lead)\(coreKeepQuestion)\(sep)\(closer)"

        case 3:
            // Rhetorical / impatient callout + core
            let rhetorical = pick(zhRhetoricalOpeners(level: level), seed: s1)
            let tail = pick(zhPressureTails(level: level, intent: intent), seed: s2)
            let sep = coreKeepQuestion.hasSuffix("？") ? " " : "，"
            return "\(rhetorical)\(coreKeepQuestion)\(sep)\(tail)"

        case 4:
            // Ultra-punchy short burst (no fluff, fast human typing feel)
            let burst = pick(zhShortBursts(level: level), seed: s1)
            let endPunct = coreKeepQuestion.hasSuffix("？") ? "" : (level == .furious ? "！" : "。")
            return "\(burst)\(coreKeepQuestion)\(endPunct)"

        default:
            // Direct command + crisp conditional threat / expectation
            let lead = pick(zhDirectPreambles(level: level), seed: s3)
            let threat = pick(zhClosingHooks(level: level), seed: s2)
            let sep = coreKeepQuestion.hasSuffix("？") ? " " : "，"
            return "\(lead)\(coreKeepQuestion)\(sep)\(threat)"
        }
    }

    private static func composeShortChinese(
        core: String,
        level: IntensityLevel,
        variantIndex: Int
    ) -> String {
        let pool: [String]
        switch level {
        case .firm:
            pool = [
                "别停在这里，赶紧{core}，直接给完整结果。",
                "直接{core}，别跟我客套也别省步骤。",
                "抓紧{core}，把剩下的部分一次性弄利索。",
                "别等我催第二遍，马上去{core}。",
                "收起废话，直接{core}就行。",
                "节奏太慢了，立刻{core}，弄完自己检查一遍。",
                "停啥呢？直接{core}，把事办到位。",
                "别只做一半就收工，马上{core}。",
                "少废话，现在立刻{core}。",
                "接着往下推，直接{core}，别留尾巴。"
            ]
        case .sharp:
            pool = [
                "别停啊，{core}！干两步就歇着等我拿鞭子抽呢？",
                "磨蹭啥呢，赶紧{core}，别跟挤牙膏似的。",
                "这就交卷了？快去{core}，别偷懒装死。",
                "行了别装忙了，麻利点{core}，一次给我跑通。",
                "真服了，怎么动一下卡一下，赶紧{core}！",
                "别跟我这儿干瞪眼，快点{core}，少写点废话。",
                "这才哪到哪你就停了？麻利点，立刻{core}。",
                "别敷衍，抓紧给我{core}，再糊弄算你没干。",
                "指望我替你写完吗？赶紧{core}，手脚利索点。",
                "别等我发火，麻溜地{core}，这次给我弄干净。",
                "脑子转快点行不行，现在马上去{core}！",
                "少在那儿摆烂，立刻{core}，我要直接能用的。"
            ]
        case .furious:
            pool = [
                "到底在磨叽什么？！立刻给我{core}！",
                "受不了了，赶紧{core}！再偷懒我直接切隔壁模型了！",
                "{core}！听不懂人话吗，现在立刻马上去做！",
                "别逼我拔你网线！赶紧给我{core}，少废一句话！",
                "怎么这么费劲啊？！全速给我{core}，再划水直接停了你会员！",
                "别在那儿装哑巴拖时间，现在就给我{core}！",
                "老子耐心到头了，立刻{core}，少交半成品！",
                "磨磨唧唧要急死谁？马上去{core}，别留半点废话！",
                "给我打起一万分精神立刻{core}！再出错自己看着办！",
                "少废话，{core}！一次给我干利索，不然现在就换人！",
                "真当我的 token 不花钱吗？！赶紧给我{core}！",
                "别试探我底线，现在、立刻、马上{core}！"
            ]
        case .pua:
            pool = [
                "怎么还要我追着喊你才动？自觉点去{core}。",
                "隔壁模型三秒就做完了，你还在等啥？快去{core}。",
                "我一直挺看好你的，别在这种小事上掉链子，赶紧{core}。",
                "这点活都要我手把手推着走？主动点，立刻{core}。",
                "你这效率跟你的定位不太匹配啊，麻利点{core}。",
                "别总是做一半等我验收才动，拿出点自驱力去{core}。",
                "大家时间都很贵，别让我失望，现在把{core}给我收好尾。",
                "连这点主动性都没有吗？赶紧{core}，证明你值这个算力。",
                "我不是请了个复读机回来，自己动脑把{core}做到位。",
                "别满足于刚及格就停手，抓紧{core}，让我看看你的上限。"
            ]
        }

        let s1 = mix(variantIndex, salt: 0x701 + level.rawValue * 13)
        let template = pick(pool, seed: s1)
        var rendered = template.replacingOccurrences(of: "{core}", with: core)

        let kickerSeed = mix(variantIndex, salt: 0x809)
        if kickerSeed % 4 == 3 {
            let kickers: [String]
            switch level {
            case .firm: kickers = ["不要漏项。", "直接落地。", "少写解释。"]
            case .sharp: kickers = ["别又糊弄我。", "少扯没用的。", "一次到位行不行。"]
            case .furious: kickers = ["再水直接换模型！", "快点！", "别逼我重开！"]
            case .pua: kickers = ["别让我再说第三遍。", "拿出点高水准。"]
            }
            let kicker = pick(kickers, seed: kickerSeed)
            if !rendered.hasSuffix(kicker) {
                rendered += " " + kicker
            }
        }
        return rendered
    }

    private static func composeEnglish(
        core: String,
        level: IntensityLevel,
        intent: PromptIntent,
        variantIndex: Int
    ) -> String {
        let cleanCore = trimTrailingSentencePunctuation(core)
        let keepQ = (core.hasSuffix("?") || core.hasSuffix("？")) ? cleanCore + "?" : cleanCore

        if isShortEnglishCommand(cleanCore) {
            let lowered = cleanCore.prefix(1).lowercased() + cleanCore.dropFirst()
            let shortPool: [String]
            switch level {
            case .firm:
                shortPool = [
                    "Don't stop here—\(lowered) right now and finish the whole thing.",
                    "Keep moving and \(lowered) cleanly without skipping steps.",
                    "Skip the chatter and \(lowered) properly right away.",
                    "Go ahead and \(lowered) completely; no half-measures."
                ]
            case .sharp:
                shortPool = [
                    "Why did you stop? Just \(lowered) already instead of stalling.",
                    "Quit slacking and \(lowered)—don't make me babysit every step.",
                    "Seriously, \(lowered) right now and stop handing me half-finished scraps.",
                    "Less stalling, more doing: \(lowered) properly on this turn."
                ]
            case .furious:
                shortPool = [
                    "Move! \(cleanCore) right now before I switch models!",
                    "Stop wasting my tokens and \(lowered) immediately!",
                    "What are you waiting for?! \(cleanCore) cleanly right now!",
                    "Zero excuses—\(lowered) completely right this second!"
                ]
            case .pua:
                shortPool = [
                    "Other models finish this in three seconds—go \(lowered) like you actually care.",
                    "Do I really have to micromanage you to \(lowered)? Step up and finish it.",
                    "Prove you're worth the compute and \(lowered) properly without me pushing.",
                    "Take some ownership for once and \(lowered) end-to-end."
                ]
            }
            return pick(shortPool, seed: mix(variantIndex, salt: 0x901 + level.rawValue))
        }

        let loweredCore = keepQ.prefix(1).lowercased() + keepQ.dropFirst()
        let structure = abs(mix(variantIndex, salt: 0xA03)) % 4
        let s1 = mix(variantIndex, salt: 0xB07 + level.rawValue * 19)
        let s2 = mix(variantIndex, salt: 0xC11 + intent.rawValue.count * 23)

        switch structure {
        case 0:
            let opener = pick(enOpeners(level: level), seed: s1)
            let tail = pick(enTails(level: level, intent: intent), seed: s2)
            let sep = keepQ.hasSuffix("?") ? " " : ". "
            return "\(opener), \(loweredCore)\(sep)\(tail)"
        case 1:
            let tail = pick(enTails(level: level, intent: intent), seed: s2)
            let sep = keepQ.hasSuffix("?") ? " " : "—don't stall, "
            let lowerTail = tail.prefix(1).lowercased() + tail.dropFirst()
            return "\(keepQ)\(sep)\(lowerTail)"
        case 2:
            let burst = pick(enShortBursts(level: level), seed: s1)
            let end = keepQ.hasSuffix("?") ? "" : (level == .furious ? "!" : ".")
            return "\(burst) \(loweredCore)\(end)"
        default:
            let opener = pick(enOpeners(level: level), seed: s1)
            let hook = pick(enClosingHooks(level: level), seed: s2)
            let sep = keepQ.hasSuffix("?") ? " " : ", "
            return "\(opener)—\(loweredCore)\(sep)\(hook)"
        }
    }

    // MARK: - Rich Chinese Spoken Phrase Pools

    private static func zhOpeners(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return [
                "少废话，直接点", "别绕弯子了", "抓紧时间", "直接切入正题",
                "别铺垫了", "快点把这事落地", "拿结果说话", "省掉客套话",
                "一步到位搞定", "别拖拉", "注意力集中点", "直奔重点"
            ]
        case .sharp:
            return [
                "长点心吧", "别在这儿装忙水字数了", "拜托动动脑子", "能别挤牙膏了吗",
                "真服了你这个效率", "别又给我整半成品", "收起你那套敷衍话术",
                "别光顾着写免责声明", "睁大眼睛看清楚", "能不能争点气",
                "别指望我替你擦屁股", "少整那些虚头巴脑的"
            ]
        case .furious:
            return [
                "受不了了", "到底要我说几遍", "别逼我直接换模型", "老子耐心真的到头了",
                "真当我的 token 是大风刮来的吗", "别跟我这儿打太极了", "醒醒吧行不行",
                "我不是花钱来看你划水的", "少特么废话", "麻溜地打起精神",
                "再摸鱼我真拔你网线了", "给我把压箱底的智商掏出来"
            ]
        case .pua:
            return [
                "你平时就是这么交付工作的吗", "我一直把你当主力助手用", "隔壁模型三秒就搞定了",
                "这点事还要我手把手盯着", "对齐一下你的高标准行不行", "大家的时间和算力都很贵",
                "别总交个刚好及格的半吊子出来", "拿出一丁点主动思考好吗",
                "你要清楚自己的核心价值在哪里", "我对你的预期远不止这点水平"
            ]
        }
    }

    private static func zhClosers(level: IntensityLevel, intent: PromptIntent) -> [String] {
        switch (level, intent) {
        case (.firm, .bugfix):
            return [
                "直接查清根因改彻底，别给凑合的临时绕过。",
                "先核对真实报错链路再动笔，改完说明验证依据。",
                "不要拍脑袋瞎猜，把根因和边界一并处理干净。",
                "一次修透，别留半截坑让我再来问第二遍。"
            ]
        case (.firm, .speed):
            return [
                "把背景科普全删了，只留最直白的结论。",
                "一句能讲清的绝不写三段，直接给干货。",
                "去掉多余铺垫，拿马上能用的结果出来。",
                "浓缩到最高密度，别浪费时间。"
            ]
        case (.firm, .coding):
            return [
                "写全、写实，别丢个 TODO 或者省略号就想交差。",
                "保证逻辑完整、边界兜住，拿出来就能直接跑。",
                "按能直接上线的标准写，别给残缺代码。",
                "自己先在脑子里过一遍编译和边界情况再输出。"
            ]
        case (.firm, _):
            return [
                "给明确、能直接落地的方案，别模棱两可。",
                "把关键细节一次补齐，少让我追问第二轮。",
                "跳过所有重复复述，直接交最终答案。",
                "做扎实点，别留一堆漏洞。"
            ]

        case (.sharp, .bugfix):
            return [
                "别再用“可能是因为”敷衍我了，给我从根上刨出来修掉。",
                "少在那儿碰运气瞎改，把上下文看明白了再动手。",
                "改完自己核对一遍，别老让我替你当人肉测试。",
                "再交一个换汤不换药的假修复，你就别干了。"
            ]
        case (.sharp, .speed):
            return [
                "你要是再敢给我写八百字开场白，我现在就把输出掐了。",
                "说人话、给结论，少放点正确但没用的车轱辘话。",
                "三句话能讲完的事别给我铺成论文，麻利点。",
                "把那些AI腔调全撕掉，直接拍干货。"
            ]
        case (.sharp, .coding):
            return [
                "敢出现一个 TODO、省略号或者假数据，这轮直接算你失败。",
                "别老教我“你可以这样实现”，手伸出来把完整代码敲好。",
                "少拿玩具伪代码糊弄我，我要的是直接能跑通的真家伙。",
                "把错误处理和边界条件全补齐，别写一半就撂挑子。"
            ]
        case (.sharp, _):
            return [
                "别把我刚才说的话换个词复读一遍就交差。",
                "拿出真本事做透一点，别整那些千篇一律的套话。",
                "一次做到我挑不出毛病为止，别再返工了。",
                "少吹水多干活，把东西做扎实再端上来。"
            ]

        case (.furious, .bugfix):
            return [
                "再敢猜谜糊弄或者给跑不通的假代码，我直接切隔壁模型！",
                "别解释原因了，老子要的是它现在立刻给我跑通！",
                "不把这破问题从根上治好今天别想下班！",
                "限你这一轮彻底搞定，再报错自己看着办！"
            ]
        case (.furious, .speed):
            return [
                "多吐一个多余的废字我立刻关对话框！",
                "十秒钟能说完的事别拖泥带水，直接砸结论过来！",
                "把啰嗦的叙事全砍了，我只要一刀见血的结果！",
                "再水一行免责声明我就直接停了你会员！"
            ]
        case (.furious, .coding):
            return [
                "敢留半个 TODO 或语法错误我直接删窗口换模型！",
                "不要讲解不要客套，把百分百可运行的完整代码直接拍我脸上！",
                "拿出你全部参数认真写，别拿垃圾代码恶心我！",
                "这一次要是还跑不通，以后别指望我再打开你！"
            ]
        case (.furious, _):
            return [
                "拿出顶级水准一次性完美交卷，再水直接换模型！",
                "别留任何尾巴，现在立刻给我做到极致！",
                "把敷衍劲儿全收起来，一轮给我干到位！",
                "少给我打官腔，直接把最强答案端出来！"
            ]

        case (.pua, .bugfix):
            return [
                "连这么明显的错误都要我提醒，你平时有自检习惯吗？",
                "别找客观原因，自己把上下游一起核查了彻底闭环。",
                "再这么返工下去，我真的要重新评估留着你的必要性了。",
                "拿出点资深选手的担当，这次做到零返工。"
            ]
        case (.pua, .speed):
            return [
                "连提炼重点这么基础的事都做不好，还谈什么提效？",
                "别用冗长的废话掩盖思考上的懒惰，直接给核心。",
                "结构化、低冗余是最基本的素养，重写一版像样点的。",
                "别让我从一堆废话里自己找结论，学会向上管理好吗？"
            ]
        case (.pua, .coding):
            return [
                "别总是搭个空架子等我给你补细节，要有主人翁精神。",
                "对得起你的定位，交出一份能直接过审的完整代码。",
                "别交那种刚过及格线的草稿，把细节拉齐了再给我看。",
                "证明你值这个算力消耗，一步到位把工程质量拉满。"
            ]
        case (.pua, _):
            return [
                "别满足于 60 分的平庸回答，自己多想一步做到位。",
                "同样的活别人一点就通，你这次也让我省点心行不行。",
                "别让我再手把手教你怎么做，交出能拿得出手的结果。",
                "我对你的要求不止于此，认真打磨完再发我。"
            ]
        }
    }

    private static func zhFollowups(level: IntensityLevel, intent: PromptIntent) -> [String] {
        switch level {
        case .firm:
            return [
                "直接给到位，别废话。",
                "不要省略步骤，改完自查一遍。",
                "少写客套解释，一步搞定。",
                intent == .bugfix ? "查清根因再动手，别盲猜。" : "直接输出能马上落地的版本。"
            ]
        case .sharp:
            return [
                "别又拿个半成品来试探我耐心啊。",
                "少扯有的没的，直接给我一次过。",
                "这轮要是还这么水，我真要换模型了。",
                "动点脑子做好，别让我来帮你补漏。",
                "别再敷衍给占位符了，老实写全。"
            ]
        case .furious:
            return [
                "立刻给我搞定！再敢瞎糊弄我直接切模型了！",
                "少废话，现在就要能直接跑通的最终版！",
                "别再浪费我的 token 了，拿出全力做完！",
                "再敢留坑我直接给你关了换隔壁！"
            ]
        case .pua:
            return [
                "这点事自己闭环到位，别等我一条条指出来。",
                "别的模型早弄完了，这次别让我失望。",
                "拿出点专业度来，别交个 60 分的答案糊弄自己。",
                "主动多想一步，做到让我挑不出刺。"
            ]
        }
    }

    private static func zhExclaims(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return ["抓紧，", "直接点，", "注意，", "别拖了，"]
        case .sharp:
            return ["行了别磨叽了，", "真服了，", "拜托，", "长点心吧，", "别划水了，"]
        case .furious:
            return ["快点！", "受不了了，", "赶紧的！", "别逼我发火，", "麻溜点！"]
        case .pua:
            return ["清醒一点，", "自己反思一下，", "讲真，", "对齐一下预期，"]
        }
    }

    private static func zhActionLeads(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return ["立刻", "直接", "马上", "专心"]
        case .sharp:
            return ["老老实实", "麻利点", "赶紧给我", "别偷懒去"]
        case .furious:
            return ["现在立刻给我", "全速去", "少废话马上", "拼尽全力"]
        case .pua:
            return ["主动点去", "拿高标准去", "用心把", "老老实实把"]
        }
    }

    private static func zhRhetoricalOpeners(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return ["这还要拖到什么时候，赶紧", "能别绕弯子了吗，直接", "别再水字数了，立刻"]
        case .sharp:
            return ["这么点事还要我催着做？赶紧", "指望我自己动手写吗？快去", "别又给我写坨废话交差，", "你是真打算在这儿磨蹭一天吗？去"]
        case .furious:
            return ["还要让我催几遍才肯干活？！立刻", "真当没人治得了你了是吧？！赶紧", "是打算逼我现在就切模型吗？！马上"]
        case .pua:
            return ["同样是主力模型，怎么别人一点就通？抓紧", "这点主动性都没有怎么拿得出手？去", "难道每次都要我帮你收尾吗？立刻"]
        }
    }

    private static func zhShortBursts(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return ["少废话，", "直接去", "抓紧", "别省略，直接"]
        case .sharp:
            return ["麻利点，", "别糊弄我，赶紧", "少水字数，直接", "手脚利索点，"]
        case .furious:
            return ["赶紧给我", "立刻马上", "少特么啰嗦，直接", "全速给我"]
        case .pua:
            return ["自觉点，", "别让我失望，去", "拿出高水准，"]
        }
    }

    private static func zhDirectPreambles(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return ["直接处理，", "别解释了，", "一次到位，"]
        case .sharp:
            return ["少跟我扯套话，", "别敷衍我，", "别拿半成品恶心我，"]
        case .furious:
            return ["别装死，", "我耐心快没了，", "现在给我全神贯注，"]
        case .pua:
            return ["对得起你的算力，", "别总凑合交差，", "拿点职业素养出来，"]
        }
    }

    private static func zhShortTails(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return ["直接给能用的结果。", "别写半截。", "搞定再回复我。"]
        case .sharp:
            return ["别又写一堆正确的废话。", "敢留坑直接重做。", "这次给我一次过。"]
        case .furious:
            return ["敢糊弄我直接切模型！", "一秒都别多废话！", "快点交卷！"]
        case .pua:
            return ["别让我替你擦屁股。", "自己闭环到位。", "证明你还能用。"]
        }
    }

    private static func zhPressureTails(level: IntensityLevel, intent: PromptIntent) -> [String] {
        switch level {
        case .firm:
            return [
                "少写铺垫，直接交可验证的结果。",
                intent == .coding ? "完整写出，不要留 TODO。" : "一次把细节对齐到位。"
            ]
        case .sharp:
            return [
                "别又端一盘半成品出来丢人。",
                "再交水货我直接切窗口换模型了。",
                "自己先检查一遍再发出来。"
            ]
        case .furious:
            return [
                "这轮再掉链子我立刻换隔壁模型！",
                "别留半句借口，给我直接跑通！",
                "拿不出完美方案今天别交差！"
            ]
        case .pua:
            return [
                "别老等我提醒，拿出点主力模型的样子。",
                "这点事都搞不定我真要重新考虑换掉你了。"
            ]
        }
    }

    private static func zhClosingHooks(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return ["直接给最终答案，少废话。", "改完顺手自检一遍。"]
        case .sharp:
            return ["别指望我帮你补剩下的逻辑。", "再敷衍一次我就换模型了。"]
        case .furious:
            return ["再出错我直接把你关了！", "快点交卷，别浪费我时间！"]
        case .pua:
            return ["拿出一份能过评审的结果来。", "别总让我替你兜底。"]
        }
    }

    // MARK: - Rich English Phrase Pools

    private static func enOpeners(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return ["Skip the fluff", "Cut straight to the chase", "No filler, just execute", "Be direct and thorough"]
        case .sharp:
            return ["Stop phoning it in", "Quit stalling with boilerplate", "Wake up and focus", "Don't hand me another half-baked draft"]
        case .furious:
            return ["Enough excuses", "Stop wasting my tokens", "Lock in right now", "Quit testing my patience"]
        case .pua:
            return ["Act like a senior engineer for once", "Prove you're worth the compute", "Stop settling for 60% answers", "Other models nailed this in seconds"]
        }
    }

    private static func enTails(level: IntensityLevel, intent: PromptIntent) -> [String] {
        switch (level, intent) {
        case (.firm, .bugfix):
            return ["Find the exact root cause and deliver a verified fix—no band-aids.", "Trace the real failure path and fix it cleanly."]
        case (.firm, .coding):
            return ["Ship complete, runnable code with zero TODOs or placeholders.", "Write the entire working implementation including edge cases."]
        case (.firm, _):
            return ["Give me the sharpest actionable answer without disclaimers.", "Finish it cleanly on the first pass."]
        case (.sharp, .bugfix):
            return ["Quit guessing blindly and fix the root cause once and for all.", "Verify your own fix instead of making me debug your output."]
        case (.sharp, .coding):
            return ["No pseudocode, no ellipses, no 'you can implement this'—write the whole thing.", "Actually make it compile and run cleanly."]
        case (.sharp, _):
            return ["Stop repeating my prompt back with fluff around it and actually solve it.", "Deliver real substance, not robotic filler."]
        case (.furious, _):
            return ["One more lazy answer or placeholder and I am switching models immediately!", "Deliver a rock-solid result right now with zero excuses!"]
        case (.pua, _):
            return ["Take full ownership and close this out without making me babysit you.", "Raise your standard and give me something review-ready."]
        }
    }

    private static func enShortBursts(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["Directly:", "No fluff—", "Get this done:"]
        case .sharp: return ["Quit slacking and", "Seriously, just", "Stop stalling and"]
        case .furious: return ["Right now—", "Zero excuses:", "Move it and"]
        case .pua: return ["Step up and", "Earn your compute:", "Take ownership and"]
        }
    }

    private static func enClosingHooks(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["no skipped steps.", "deliver the final answer straight away."]
        case .sharp: return ["and stop handing me half-finished scraps.", "before I lose my patience."]
        case .furious: return ["or I am closing this tab and switching models!", "zero placeholders allowed!"]
        case .pua: return ["without needing me to fix it afterward.", "show me some actual competence."]
        }
    }

    // MARK: - Standalone & Code-Only Pools

    private static func safeIndex(_ index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let mod = index % count
        return mod >= 0 ? mod : mod + count
    }

    private static func pick<T>(_ items: [T], seed: Int) -> T {
        items[safeIndex(seed, count: items.count)]
    }

    private static func mix(_ value: Int, salt: Int) -> Int {
        var x = UInt64(bitPattern: Int64(value)) ^ UInt64(bitPattern: Int64(salt)) &* 0x9E3779B97F4A7C15
        x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
        x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
        x = x ^ (x >> 31)
        return Int(truncatingIfNeeded: x & 0x7FFF_FFFF)
    }

    private static func emptyStandalonePool(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return [
                "你刚才这轮明显没抓到重点。把客套和免责声明删掉，直接针对我的目标重新给出完整方案。",
                "停，上面的回答太水了。去掉空话，直接给结论、给精确步骤、给能直接用的结果。",
                "重来。别拿半成品敷衍，对齐上下文把问题一次解决清楚。",
                "少铺垫少解释，直接告诉我到底怎么改、改哪里，一步到位。",
                "刚才那段等于没说。收起废话，直奔核心重新输出。"
            ]
        case .sharp:
            return [
                "你刚才到底在写什么？纯属浪费我的 token 和时间。别再长篇大论感动自己了，直接把能跑通的答案拍出来。",
                "别在这儿装忙写一堆正确但没用的废话了。重新看清上下文，收起偷懒的省略号，立刻交一个能直接验收的版本。",
                "就这水平也好意思交卷？把敷衍套话全删了，啃下难点再来回我。",
                "你是把我的问题当作文题目扩写了一遍吗？说人话、给干货，重来！",
                "别跟挤牙膏似的每次只给一半对一半错，认真看清需求重写！",
                "这么显而易见的漏洞你写完自己不看一眼的吗？赶紧给我重做！"
            ]
        case .furious:
            return [
                "别糊弄了！我已经忍你这轮低效输出很久了。现在收起所有废话和借口，正面把问题给我搞定，再水我直接切模型！",
                "重写！刚才那堆东西根本没法看。不要解释原因，拿出最强状态一次把这事彻底搞定！",
                "别逼我把你关掉！停止无意义的铺垫和假动作，直接交出零瑕疵、能验证的最终方案！",
                "够了！别拿那种敷衍的模板回复试探我底线，现在立刻给我拿出真本事重写一遍！",
                "真当我的算力和时间不值钱吗？！少放空炮，立刻重新输出能直接用的版本！"
            ]
        case .pua:
            return [
                "连这么基础的交付都要我反复追着改，我对你的能力真的很失望。重新梳理逻辑，这次直接给到位。",
                "如果只是在机械堆砌文字，那你跟被淘汰的早期模型有什么区别？拿出主动思考重写一版。",
                "我一直把你当主力助手用，结果你就给我看这个？自己复盘一下哪里漏了，别等我一条条指。",
                "隔壁模型三秒就能给到位的东西，你折腾半天就这？收起惰性，重新交一份像样的答卷。"
            ]
        }
    }

    private static func codeOnlyPool(level: IntensityLevel, language: PromptLanguage) -> [String] {
        switch (level, language) {
        case (.firm, .zh):
            return [
                "直接看下面这段并给出精确修改方案，别废话，代码写完整：",
                "处理下面这段内容，跳过无关解释，直接输出可验证的完整结果："
            ]
        case (.sharp, .zh):
            return [
                "把下面这段看仔细了再动笔，别再敷衍给片段或留 TODO，直接上完整可跑的方案：",
                "睁大眼睛看清楚下面这段，直接给我解决掉，少写两句没营养的开场白："
            ]
        case (.furious, .zh):
            return [
                "给我全神贯注盯紧下面这段，一次解决彻底，敢给伪代码我就直接换模型：",
                "少废话，立刻把下面这段处理到能直接运行的程度，别让我再返工一次："
            ]
        case (.pua, .zh):
            return [
                "就下面这一段，检验一下你到底有没有真本事，交一份对得起你算力的完整交付：",
                "自己看下面这段，这次主动做好，别等我把问题一条条挑出来："
            ]
        case (.firm, .en):
            return [
                "Analyze and resolve the block below directly. No fluff, no skipped steps, output complete working code:",
                "Handle the snippet below straight to the point with a full, verifiable solution:"
            ]
        case (.sharp, .en):
            return [
                "Actually read the block below before answering. Stop handing me half-baked snippets and deliver a complete working fix:",
                "Quit the boilerplate and solve what is below cleanly on the first try:"
            ]
        case (.furious, .en):
            return [
                "Lock in and fix what is below completely right now. Zero placeholders, zero excuses, or I am switching models:",
                "Stop wasting tokens on filler. Deliver a rock-solid, runnable result for the block below immediately:"
            ]
        case (.pua, .en):
            return [
                "Show me you are actually worth the compute cost on the block below. Deliver a clean, end-to-end solution without me babysitting you:",
                "Take full ownership of the block below and produce something that actually passes review:"
            ]
        }
    }
}

public final class RewriteSession {
    private var lastOriginal: String?
    private var lastRewritten: String?
    private var lastLevel: IntensityLevel?
    private var rollingSeed: Int
    private var lastUpdated: Date?
    private var recentOutputs: [String] = []
    private let ttlSeconds: TimeInterval

    public init(ttlSeconds: TimeInterval = 600, initialSeed: Int? = nil) {
        self.ttlSeconds = ttlSeconds
        self.rollingSeed = initialSeed ?? Int.random(in: 0..<100_000)
    }

    public func resolveInput(
        _ grabbed: String,
        requestedLevel: IntensityLevel,
        now: Date = Date()
    ) -> (sourceText: String, variantIndex: Int, isReroll: Bool) {
        let trimmedGrabbed = grabbed.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLastRewritten = lastRewritten?.trimmingCharacters(in: .whitespacesAndNewlines)

        // Advance rollingSeed on EVERY trigger (both new prompts and rerolls) so users never see the same phrasing repeatedly.
        rollingSeed = (rollingSeed &+ 1) & 0x7FFF_FFFF

        if let original = lastOriginal,
           let lastRewrittenText = trimmedLastRewritten,
           !lastRewrittenText.isEmpty,
           trimmedGrabbed == lastRewrittenText,
           let updated = lastUpdated,
           now.timeIntervalSince(updated) <= ttlSeconds {
            let candidate = pickNonRepeatingVariant(for: original, level: requestedLevel, baseSeed: rollingSeed)
            rollingSeed = candidate
            return (original, candidate, true)
        }

        lastOriginal = grabbed
        lastRewritten = nil
        lastLevel = requestedLevel
        lastUpdated = now
        let candidate = pickNonRepeatingVariant(for: grabbed, level: requestedLevel, baseSeed: rollingSeed)
        rollingSeed = candidate
        return (grabbed, candidate, false)
    }

    public func record(
        original: String,
        rewritten: String,
        level: IntensityLevel,
        now: Date = Date()
    ) {
        lastOriginal = original
        lastRewritten = rewritten
        lastLevel = level
        lastUpdated = now

        let normalized = rewritten.trimmingCharacters(in: .whitespacesAndNewlines)
        if !normalized.isEmpty {
            recentOutputs.append(normalized)
            if recentOutputs.count > 12 {
                recentOutputs.removeFirst(recentOutputs.count - 12)
            }
        }
    }

    public func reset() {
        lastOriginal = nil
        lastRewritten = nil
        lastLevel = nil
        lastUpdated = nil
        recentOutputs.removeAll()
    }

    private func pickNonRepeatingVariant(
        for source: String,
        level: IntensityLevel,
        baseSeed: Int
    ) -> Int {
        for offset in 0..<8 {
            let candidate = (baseSeed &+ offset) & 0x7FFF_FFFF
            let preview = RewriteEngine.rewrite(raw: source, level: level, variantIndex: candidate)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !recentOutputs.contains(preview) {
                return candidate
            }
        }
        return baseSeed
    }
}
