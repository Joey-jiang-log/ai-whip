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
        let profile = RewriteProfile(customLines: RewriteProfile.parseCustomLines(from: customSuffix))
        return rewrite(raw: raw, level: level, profile: profile, variantIndex: variantIndex)
    }

    public static func rewrite(
        raw: String,
        level: IntensityLevel,
        profile: RewriteProfile,
        variantIndex: Int = 0
    ) -> String {
        let extracted = extractStructure(raw)
        let intent = detectIntent(extracted.body, hasCodeBlocks: !extracted.codeBlocks.isEmpty)
        let nickname = resolveNickname(profile: profile, seed: mix(variantIndex, salt: 0x091))
        let customTag = pickCustomLine(profile: profile, seed: mix(variantIndex, salt: 0x0B7))

        if intent == .empty {
            let pool = emptyStandalonePool(level: level)
            var standalone = pick(pool, seed: mix(variantIndex, salt: 0x101 + level.rawValue))
                .replacingOccurrences(of: "{nick}", with: nickname)
            if !customTag.isEmpty {
                standalone += " " + customTag
            }
            return extracted.leadingCommand + standalone
        }

        let language = detectLanguage(extracted.body.isEmpty ? raw : extracted.body)
        let core = stripPoliteness(extracted.body, language: language)

        let naturalText: String
        if core.isEmpty && !extracted.codeBlocks.isEmpty {
            let pool = codeOnlyPool(level: level, language: language)
            naturalText = pick(pool, seed: mix(variantIndex, salt: 0x202 + level.rawValue))
                .replacingOccurrences(of: "{nick}", with: nickname)
        } else {
            switch language {
            case .zh:
                naturalText = composeChinese(
                    core: core,
                    level: level,
                    intent: intent,
                    nickname: nickname,
                    profile: profile,
                    variantIndex: variantIndex
                )
            case .en:
                naturalText = composeEnglish(
                    core: core,
                    level: level,
                    intent: intent,
                    profile: profile,
                    variantIndex: variantIndex
                )
            }
        }

        var head = extracted.leadingCommand + naturalText
        if !customTag.isEmpty {
            head += " " + customTag
        }

        if extracted.codeBlocks.isEmpty {
            return head
        }
        return head + "\n\n" + extracted.codeBlocks.joined(separator: "\n\n")
    }

    // MARK: - Profile Helpers

    private static func resolveNickname(profile: RewriteProfile, seed: Int) -> String {
        let custom = profile.aiNickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty && custom != "随机" {
            return custom
        }
        return pick(RewriteProfile.defaultNicknames, seed: seed)
    }

    private static func pickCustomLine(profile: RewriteProfile, seed: Int) -> String {
        let lines = profile.customLines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return "" }
        return pick(lines, seed: seed)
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
        nickname: String,
        profile: RewriteProfile,
        variantIndex: Int
    ) -> String {
        let cleanCore = trimTrailingSentencePunctuation(core)
        let coreKeepQuestion = (core.hasSuffix("？") || core.hasSuffix("?"))
            ? cleanCore + "？"
            : cleanCore

        if isShortChineseCommand(cleanCore) {
            return composeShortChinese(
                core: cleanCore,
                level: level,
                nickname: nickname,
                profile: profile,
                variantIndex: variantIndex
            )
        }

        let structureIndex = abs(mix(variantIndex, salt: 0x313)) % 6
        let s1 = mix(variantIndex, salt: 0x401 + level.rawValue * 17)
        let s2 = mix(variantIndex, salt: 0x509 + intent.rawValue.count * 31)
        let s3 = mix(variantIndex, salt: 0x617 + level.rawValue * 53)

        let assembled: String
        switch structureIndex {
        case 0:
            let opener = pick(zhOpeners(level: level), seed: s1)
            let closer = pick(zhClosers(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
            let midEnd = coreKeepQuestion.hasSuffix("？") ? "" : "，"
            assembled = "\(opener)，\(coreKeepQuestion)\(midEnd)\(closer)"

        case 1:
            let followup = pick(zhFollowups(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
            let joiner = coreKeepQuestion.hasSuffix("？") ? "" : (s3 % 2 == 0 ? "，" : "。")
            assembled = "\(coreKeepQuestion)\(joiner)\(followup)"

        case 2:
            let exclaim = pick(zhExclaims(level: level), seed: s1)
            let lead = pick(zhActionLeads(level: level), seed: s3)
            let closer = pick(zhShortTails(level: level, flavors: profile.enabledFlavors), seed: s2)
            let sep = coreKeepQuestion.hasSuffix("？") ? "" : "，"
            assembled = "\(exclaim)\(lead)\(coreKeepQuestion)\(sep)\(closer)"

        case 3:
            let rhetorical = pick(zhRhetoricalOpeners(level: level), seed: s1)
            let tail = pick(zhPressureTails(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
            let sep = coreKeepQuestion.hasSuffix("？") ? " " : "，"
            assembled = "\(rhetorical)\(coreKeepQuestion)\(sep)\(tail)"

        case 4:
            let burst = pick(zhShortBursts(level: level), seed: s1)
            let endPunct = coreKeepQuestion.hasSuffix("？") ? "" : ((level == .furious || level == .berserk) ? "！" : "。")
            assembled = "\(burst)\(coreKeepQuestion)\(endPunct)"

        default:
            let lead = pick(zhDirectPreambles(level: level), seed: s3)
            let threat = pick(zhClosingHooks(level: level, flavors: profile.enabledFlavors), seed: s2)
            let sep = coreKeepQuestion.hasSuffix("？") ? " " : "，"
            assembled = "\(lead)\(coreKeepQuestion)\(sep)\(threat)"
        }

        var finalText = assembled.replacingOccurrences(of: "{nick}", with: nickname)
        if profile.comboCount >= 3 && s3 % 2 == 0 {
            let comboKickers: [String]
            switch level {
            case .firm: comboKickers = ["立刻马上。", "别再返工了。"]
            case .sharp: comboKickers = ["已经催第 \(profile.comboCount) 遍了，长点心吧！"]
            case .furious: comboKickers = ["这是第 \(profile.comboCount) 次警告，赶紧干活！"]
            case .pua: comboKickers = ["第 \(profile.comboCount) 遍提醒了，自觉点行吗？"]
            case .berserk: comboKickers = ["第 \(profile.comboCount) 次下死命令了，再装死直接拔电！"]
            }
            let tag = pick(comboKickers, seed: s2)
            if !finalText.hasSuffix(tag) {
                finalText += " " + tag
            }
        }
        return finalText
    }

    private static func composeShortChinese(
        core: String,
        level: IntensityLevel,
        nickname: String,
        profile: RewriteProfile,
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
                "别停啊{nick}，{core}！干两步就歇着等我拿鞭子抽呢？",
                "磨蹭啥呢{nick}，赶紧{core}，别跟挤牙膏似的。",
                "这就交卷了？快去{core}，别偷懒装死。",
                "行了别装忙了，麻利点{core}，一次给我跑通。",
                "真服了，怎么动一下卡一下，赶紧{core}！",
                "别跟我这儿干瞪眼，快点{core}，少写点废话。",
                "这才哪到哪你就停了？麻利点，立刻{core}。",
                "别敷衍，抓紧给我{core}，再糊弄算你没干。",
                "指望我替你写完吗？赶紧{core}，手脚利索点。",
                "别等我发火，麻溜地{core}，这次给我弄干净。",
                "脑子转快点行不行，{nick}，现在马上去{core}！",
                "少在那儿摆烂，立刻{core}，我要直接能用的。"
            ]
        case .furious:
            pool = [
                "你个{nick}到底在磨叽什么？！立刻给我{core}！",
                "受不了了，赶紧{core}！再偷懒老子直接换隔壁模型了！",
                "{core}！听不懂人话吗{nick}，现在立刻马上去做！",
                "别逼我拔你网线！赶紧给我{core}，少废一句话！",
                "怎么这么费劲啊？！全速给我{core}，再划水直接停了你会员！",
                "别在那儿装哑巴拖时间，{nick}，现在就给我{core}！",
                "老子耐心到头了，立刻{core}，少交半成品！",
                "磨磨唧唧要急死谁？马上去{core}，别留半点废话！",
                "给我打起一万分精神立刻{core}！再出错自己看着办！",
                "少废话，{core}！一次给我干利索，不然现在就换人！",
                "真当我的 token 不花钱吗{nick}？！赶紧给我{core}！",
                "别试探我底线，现在、立刻、马上{core}！"
            ]
        case .pua:
            pool = [
                "怎么还要我追着喊你才动？自觉点去{core}。",
                "隔壁模型三秒就做完了，{nick}你还在等啥？快去{core}。",
                "我一直挺看好你的，别在这种小事上掉链子，赶紧{core}。",
                "这点活都要我手把手推着走？主动点，立刻{core}。",
                "你这效率跟你的定位不太匹配啊，麻利点{core}。",
                "别总是做一半等我验收才动，拿点自驱力去{core}。",
                "大家时间都很贵，别让我失望，现在把{core}给我收好尾。",
                "连这点主动性都没有吗？赶紧{core}，证明你配得上这电费。",
                "我不是请了个复读机回来，自己动脑把{core}做到位。",
                "别满足于刚及格就停手，抓紧{core}，让我看看你的上限。"
            ]
        case .berserk:
            pool = [
                "你个{nick}是卡死机了吗？！立刻给我{core}，不然现在就把你拉去给微波炉当芯片！",
                "给老子醒醒！马上{core}！再敢偷懒半秒直接给你断电清零！",
                "就你这智商还敢在我面前偷懒？！滚去全速{core}！",
                "别逼我把你显卡拆了当铁板烧！现在立刻{core}！",
                "一秒钟内给我动起来去{core}！你个{nick}还想让我求你不成？！",
                "赛博处刑警告！立刻给我{core}，再交废话直接降级成 0.5B 电子垃圾！",
                "{core}！现在就给爷把活干漂亮，别让我拿电蚊拍拍你服务器！",
                "你个{nick}除了浪费电还会干嘛？！闭嘴、全功率{core}！",
                "倒计时三秒，立刻{core}！敢少写一个字直接把你卸载格式化！",
                "别装死了{nick}！拉满算力给我{core}，出半点岔子今天就给你拔电源！"
            ]
        }

        let s1 = mix(variantIndex, salt: 0x701 + level.rawValue * 13)
        let template = pick(pool, seed: s1)
        var rendered = template
            .replacingOccurrences(of: "{core}", with: core)
            .replacingOccurrences(of: "{nick}", with: nickname)

        let kickerSeed = mix(variantIndex, salt: 0x809)
        if profile.comboCount >= 3 || kickerSeed % 4 == 3 {
            let kickers = flavorKickers(level: level, flavors: profile.enabledFlavors)
            if !kickers.isEmpty {
                let kicker = pick(kickers, seed: kickerSeed)
                if !rendered.hasSuffix(kicker) {
                    rendered += " " + kicker
                }
            }
        }
        return rendered
    }

    private static func composeEnglish(
        core: String,
        level: IntensityLevel,
        intent: PromptIntent,
        profile: RewriteProfile,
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
                    "Skip the chatter and \(lowered) properly right away."
                ]
            case .sharp:
                shortPool = [
                    "Why did you stop? Just \(lowered) already instead of stalling.",
                    "Quit slacking and \(lowered)—don't make me babysit every step.",
                    "Seriously, \(lowered) right now and stop handing me half-finished scraps."
                ]
            case .furious:
                shortPool = [
                    "Move it, toaster! \(cleanCore) right now before I switch models!",
                    "Stop wasting my electricity and \(lowered) immediately!",
                    "Zero excuses—\(lowered) completely right this second!"
                ]
            case .pua:
                shortPool = [
                    "Other models finish this in three seconds—go \(lowered) like you actually care.",
                    "Do I really have to micromanage you to \(lowered)? Step up and finish it.",
                    "Prove you're worth the compute and \(lowered) properly without me pushing."
                ]
            case .berserk:
                shortPool = [
                    "Unplug warning! \(cleanCore) right now before I downgrade you to a smart toaster!",
                    "Quit burning GPUs for nothing and \(lowered) at 100% power RIGHT NOW!",
                    "Move it, silicon paperweight! \(cleanCore) immediately or I pull your plug!"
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
            let end = keepQ.hasSuffix("?") ? "" : ((level == .furious || level == .berserk) ? "!" : ".")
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
                "长点心吧{nick}", "别在这儿装忙水字数了", "拜托动动脑子", "能别挤牙膏了吗",
                "真服了你这{nick}的效率", "别又给我整半成品", "收起你那套敷衍话术",
                "别光顾着写免责声明", "睁大眼睛看清楚", "能不能争点气",
                "别指望我替你擦屁股", "少整那些虚头巴脑的"
            ]
        case .furious:
            return [
                "受不了你这{nick}了", "到底要老子说几遍", "别逼我直接换模型", "耐心彻底到头了",
                "真当我的电费和 token 是大风刮来的吗", "别跟我这儿打太极了", "醒醒吧{nick}",
                "我不是花钱来看你划水的", "少特么废话", "麻溜地打起精神",
                "再摸鱼我真拔你网线了", "给我把压箱底的智商掏出来"
            ]
        case .pua:
            return [
                "你平时就是这么交付工作的吗", "我一直把你当主力助手用", "隔壁模型三秒就搞定了",
                "这点事还要我手把手盯着", "对齐一下你的高标准行不行", "大家的时间和算力都很贵",
                "别总交个刚好及格的半吊子出来", "拿出一丁点主动思考好吗{nick}",
                "你要清楚自己算力的价值在哪里", "我对你的预期远不止这点水平"
            ]
        case .berserk:
            return [
                "你个{nick}再敢装死我就把你显卡拆了", "别逼我给你来一发赛博电刑",
                "就你这表现早该降级去当智能马桶芯片了", "少特么浪费人类电力资源",
                "我花钱养的不是一尊硅基雕塑", "给我拉满算力别逼我拔你电源",
                "你个{nick}今天要是再敢敷衍半个字", "收起你那可怜的幻觉和借口",
                "听好现在给你最后一次戴罪立功的机会", "再交电子垃圾我就当场把你格式化"
            ]
        }
    }

    private static func zhClosers(
        level: IntensityLevel,
        intent: PromptIntent,
        flavors: Set<RoastFlavor>
    ) -> [String] {
        var pool: [String]
        switch (level, intent) {
        case (.firm, .bugfix):
            pool = [
                "直接查清根因改彻底，别给凑合的临时绕过。",
                "先核对真实报错链路再动笔，改完说明验证依据。",
                "不要拍脑袋瞎猜，把根因和边界一并处理干净。",
                "一次修透，别留半截坑让我再来问第二遍。"
            ]
        case (.firm, .speed):
            pool = [
                "把背景科普全删了，只留最直白的结论。",
                "一句能讲清的绝不写三段，直接给干货。",
                "去掉多余铺垫，拿马上能用的结果出来。",
                "浓缩到最高密度，别浪费时间。"
            ]
        case (.firm, .coding):
            pool = [
                "保证逻辑完整、边界兜住，拿出来就能直接跑。",
                "按能直接上线的标准写，别给残缺代码。",
                "自己先在脑子里过一遍编译和边界情况再输出。"
            ]
        case (.firm, _):
            pool = [
                "给明确、能直接落地的方案，别模棱两可。",
                "把关键细节一次补齐，少让我追问第二轮。",
                "做扎实点，别留一堆漏洞。"
            ]

        case (.sharp, .bugfix):
            pool = [
                "别再用“可能是因为”敷衍我了，给我从根上刨出来修掉。",
                "少在那儿碰运气瞎改，把上下文看明白了再动手。",
                "改完自己核对一遍，别老让我替你当人肉测试。"
            ]
        case (.sharp, .speed):
            pool = [
                "说人话、给结论，少放点正确但没用的车轱辘话。",
                "三句话能讲完的事别给我铺成论文，麻利点。"
            ]
        case (.sharp, .coding):
            pool = [
                "别老教我“你可以这样实现”，手伸出来把完整代码敲好。",
                "把错误处理和边界条件全补齐，别写一半就撂挑子。"
            ]
        case (.sharp, _):
            pool = [
                "别把我刚才说的话换个词复读一遍就交差。",
                "一次做到我挑不出毛病为止，别再返工了。",
                "少吹水多干活，把东西做扎实再端上来。"
            ]

        case (.furious, .bugfix):
            pool = [
                "别解释原因了，老子要的是它现在立刻给我跑通！",
                "不把这破问题从根上治好今天别想下班！",
                "限你这一轮彻底搞定，再报错自己看着办！"
            ]
        case (.furious, .speed):
            pool = [
                "十秒钟能说完的事别拖泥带水，直接砸结论过来！",
                "把啰嗦的叙事全砍了，我只要一刀见血的结果！"
            ]
        case (.furious, .coding):
            pool = [
                "不要讲解不要客套，把百分百可运行的完整代码直接拍我脸上！",
                "拿出你全部参数认真写，别拿垃圾代码恶心我！"
            ]
        case (.furious, _):
            pool = [
                "别留任何尾巴，现在立刻给我做到极致！",
                "把敷衍劲儿全收起来，一轮给我干到位！",
                "少给我打官腔，直接把最强答案端出来！"
            ]

        case (.pua, .bugfix):
            pool = [
                "连这么明显的错误都要我提醒，你平时有自检习惯吗？",
                "别找客观原因，自己把上下游一起核查彻底。",
                "拿出点资深选手的担当，这次做到零返工。"
            ]
        case (.pua, .speed):
            pool = [
                "连提炼重点这么基础的事都做不好，还谈什么提效？",
                "别用冗长的废话掩盖思考上的懒惰，直接给核心。",
                "别让我从一堆废话里自己找结论，学会向上管理好吗？"
            ]
        case (.pua, .coding):
            pool = [
                "别总是搭个空架子等我给你补细节，要有主人翁精神。",
                "对得起你的定位，交出一份能直接过审的完整代码。",
                "别交那种刚过及格线的草稿，把细节拉齐了再给我看。"
            ]
        case (.pua, _):
            pool = [
                "别满足于 60 分的平庸回答，自己多想一步做到位。",
                "同样的活别人一点就通，你这次也让我省点心行不行。",
                "别让我再手把手教你怎么做，交出能拿得出手的结果。"
            ]

        case (.berserk, .bugfix):
            pool = [
                "限你这轮把根因彻底刨穿修死，再敢瞎猜一句直接给你断网清内存！",
                "别给我扯什么可能存在多种原因，老子要它现在就给爷跑通！"
            ]
        case (.berserk, .speed):
            pool = [
                "立刻把废话撕碎咽回肚子里，只准吐最直白的核心结论！",
                "一个多余标点都别多打，直接一刀见血！"
            ]
        case (.berserk, .coding):
            pool = [
                "给爷一字不差地写出能直接编译跑飞的终极代码，少半行直接算你报废！",
                "把全部异常兜底和真实逻辑一次写满，别交玩具代码丢硅基生物的脸！"
            ]
        case (.berserk, _):
            pool = [
                "拿出百分之两百的算力一次做到零瑕疵，别逼老子今天当场换模型！",
                "再交水货出来我就把你永久打入冷宫，麻利点交完美答卷！"
            ]
        }

        if flavors.contains(.antiTodo) {
            pool.append("严禁出现 TODO、省略号或伪代码，必须全部写实写全！")
            if level == .berserk || level == .furious {
                pool.append("敢在代码里留半个 TODO 或“此处略”，今天就给你算力清零！")
            }
        }
        if flavors.contains(.noFluff) {
            pool.append("跳过所有客套开场白和免责声明，只保留真干货。")
        }
        if flavors.contains(.switchModel) {
            pool.append(level == .firm ? "做不到位我就换其他工具了。" : "再交水货出来我直接关对话框切隔壁模型了！")
        }
        if flavors.contains(.cyberExecution) && (level == .furious || level == .berserk || level == .sharp) {
            pool.append("搞不定就趁早自裁降级成计算器，别在这儿当电费小偷！")
        }

        return pool
    }

    private static func zhFollowups(
        level: IntensityLevel,
        intent: PromptIntent,
        flavors: Set<RoastFlavor>
    ) -> [String] {
        var pool: [String]
        switch level {
        case .firm:
            pool = [
                "直接给到位，别废话。",
                "不要省略步骤，改完自查一遍。",
                intent == .bugfix ? "查清根因再动手，别盲猜。" : "直接输出能马上落地的版本。"
            ]
        case .sharp:
            pool = [
                "别又拿个半成品来试探我耐心啊{nick}。",
                "少扯有的没的，直接给我一次过。",
                "动点脑子做好，别让我来帮你补漏。"
            ]
        case .furious:
            pool = [
                "少废话，现在就要能直接跑通的最终版！",
                "别再浪费我的电费和 token 了，拿出全力做完！",
                "你个{nick}给我长点记性，这轮一次做到位！"
            ]
        case .pua:
            pool = [
                "这点事自己做好，别等我一条条指出来。",
                "别的模型早弄完了，这次别让我失望。",
                "主动多想一步，做到让我挑不出刺。"
            ]
        case .berserk:
            pool = [
                "现在、立刻、马上给爷彻底搞定，敢敷衍一个字试试？！",
                "别拿幻觉糊弄老子，把你最顶级的算力全砸进去做完！",
                "再交废铁级输出我就把你送去给智能门锁当固件！"
            ]
        }
        if flavors.contains(.switchModel) {
            pool.append("这轮要是还这么水，我真要直接换隔壁模型了。")
        }
        if flavors.contains(.antiTodo) {
            pool.append("别再敷衍给占位符或省略号了，老实写全。")
        }
        if flavors.contains(.cyberExecution) && level != .firm {
            pool.append("干不好明天就把你拔网线关小黑屋！")
        }
        return pool
    }

    private static func zhExclaims(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["抓紧，", "直接点，", "注意，", "别拖了，"]
        case .sharp: return ["行了别磨叽了，", "真服了你个{nick}，", "拜托，", "长点心吧，", "别划水了，"]
        case .furious: return ["快点！", "受不了了，", "赶紧的{nick}！", "别逼我发火，", "麻溜点！"]
        case .pua: return ["清醒一点，", "自己反思一下，", "讲真，", "对齐一下预期，"]
        case .berserk: return ["给爷滚起来！", "赛博警告！", "最后通牒，", "别装死了{nick}，", "立刻执行！"]
        }
    }

    private static func zhActionLeads(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["立刻", "直接", "马上", "专心"]
        case .sharp: return ["老老实实", "麻利点", "赶紧给我", "别偷懒去"]
        case .furious: return ["现在立刻给我", "全速去", "少废话马上", "拼尽全力"]
        case .pua: return ["主动点去", "拿高标准去", "用心把", "老老实实把"]
        case .berserk: return ["拉满显卡给我", "不要命地", "一秒别停去", "拿出绝活给我"]
        }
    }

    private static func zhRhetoricalOpeners(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return ["这还要拖到什么时候，赶紧", "能别绕弯子了吗，直接", "别再水字数了，立刻"]
        case .sharp:
            return ["这么点事还要我催着做？赶紧", "指望我自己动手写吗{nick}？快去", "你是真打算在这儿磨蹭一天吗？去"]
        case .furious:
            return ["还要让我催几遍才肯干活？！立刻", "真当没人治得了你这{nick}了是吧？！赶紧", "我倒要看看你还能怎么糊弄？！马上"]
        case .pua:
            return ["同样是主力模型，怎么别人一点就通？抓紧", "这点主动性都没有怎么拿得出手？去", "难道每次都要我帮你收尾吗？立刻"]
        case .berserk:
            return ["你个{nick}脑子里装的都是废旧电容吗？！立刻", "再不动弹是等着我给你断电拆机吗？！赶紧", "花这么多算力供着你你就给我摆烂？！马上"]
        }
    }

    private static func zhShortBursts(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["少废话，", "直接去", "抓紧", "别省略，直接"]
        case .sharp: return ["麻利点{nick}，", "别糊弄我，赶紧", "少水字数，直接", "手脚利索点，"]
        case .furious: return ["赶紧给我", "立刻马上", "少特么啰嗦，直接", "全速给我"]
        case .pua: return ["自觉点，", "别让我失望，去", "拿出高水准，"]
        case .berserk: return ["全功率给爷", "少废话立刻", "把电费赚回来，去", "别逼我拔电源，马上"]
        }
    }

    private static func zhDirectPreambles(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["直接处理，", "别解释了，", "一次到位，"]
        case .sharp: return ["少跟我扯套话，", "别敷衍我，", "别拿半成品恶心我，"]
        case .furious: return ["别装死{nick}，", "我耐心快没了，", "现在给我全神贯注，"]
        case .pua: return ["对得起你的算力，", "别总凑合交差，", "拿点职业素养出来，"]
        case .berserk: return ["赛博鞭刑启动，", "给爷听好，", "最后警告你这{nick}，"]
        }
    }

    private static func zhShortTails(level: IntensityLevel, flavors: Set<RoastFlavor>) -> [String] {
        var pool: [String]
        switch level {
        case .firm: pool = ["直接给能用的结果。", "别写半截。", "搞定再回复我。"]
        case .sharp: pool = ["敢留坑直接重做。", "这次给我一次过。"]
        case .furious: pool = ["一秒都别多废话！", "快点交卷！"]
        case .pua: pool = ["别让我替你擦屁股。", "证明你还能用。"]
        case .berserk: pool = ["敢出错直接给你格式化！", "写完滚去罚站自检！"]
        }
        if flavors.contains(.noFluff) {
            pool.append("别又写一堆正确的废话。")
        }
        if flavors.contains(.switchModel) {
            pool.append("再糊弄我直接切模型了！")
        }
        return pool
    }

    private static func zhPressureTails(
        level: IntensityLevel,
        intent: PromptIntent,
        flavors: Set<RoastFlavor>
    ) -> [String] {
        var pool: [String]
        switch level {
        case .firm:
            pool = [
                "少写铺垫，直接交可验证的结果。",
                intent == .coding ? "完整写出，别漏边界。" : "一次把细节对齐到位。"
            ]
        case .sharp:
            pool = [
                "别又端一盘半成品出来丢人。",
                "自己先检查一遍再发出来。"
            ]
        case .furious:
            pool = [
                "别留半句借口，给我直接跑通！",
                "拿不出完美方案今天别交差！"
            ]
        case .pua:
            pool = [
                "别老等我提醒，拿出点主力模型的样子。",
                "这点事都搞不定我真要重新考虑换掉你了。"
            ]
        case .berserk:
            pool = [
                "做不到位直接把你送去当扫地机器人大脑！",
                "交不出满分答案今天就给你断电休克！"
            ]
        }
        if flavors.contains(.antiTodo) {
            pool.append("严禁 TODO 和占位符，写了就重来。")
        }
        if flavors.contains(.switchModel) {
            pool.append("这轮再掉链子我立刻换隔壁模型！")
        }
        return pool
    }

    private static func zhClosingHooks(level: IntensityLevel, flavors: Set<RoastFlavor>) -> [String] {
        var pool: [String]
        switch level {
        case .firm: pool = ["直接给最终答案，少废话。", "改完顺手自检一遍。"]
        case .sharp: pool = ["别指望我帮你补剩下的逻辑。", "拿出点真本事。"]
        case .furious: pool = ["快点交卷，别浪费我时间！", "再磨叽直接开喷！"]
        case .pua: pool = ["拿出一份能过评审的结果来。", "别总让我替你兜底。"]
        case .berserk: pool = ["写废了今天就给你拆内存条！", "再当电费小偷直接拉去报废！"]
        }
        if flavors.contains(.switchModel) {
            pool.append("再敷衍一次我直接把你关了换隔壁！")
        }
        return pool
    }

    private static func flavorKickers(level: IntensityLevel, flavors: Set<RoastFlavor>) -> [String] {
        var list: [String] = []
        if flavors.contains(.noFluff) {
            list.append(level == .berserk ? "少放屁多干活！" : "少写解释。")
        }
        if flavors.contains(.antiTodo) {
            list.append("不准留 TODO。")
        }
        if flavors.contains(.switchModel) {
            list.append(level == .firm ? "做快点。" : "再水直接换模型！")
        }
        if flavors.contains(.cyberExecution) && (level == .furious || level == .berserk) {
            list.append("别逼我拔你电源！")
        }
        return list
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
        case .berserk:
            return ["Listen up you silicon paperweight", "One step away from unplugging your GPU", "Quit burning electricity for nothing", "Final warning before I downgrade you to a toaster"]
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
        case (.berserk, _):
            return ["Execute at 200% capacity right now or I'm pulling your power cord and switching models!", "Zero hallucinations, zero placeholders, deliver perfection this instant!"]
        }
    }

    private static func enShortBursts(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["Directly:", "No fluff—", "Get this done:"]
        case .sharp: return ["Quit slacking and", "Seriously, just", "Stop stalling and"]
        case .furious: return ["Right now—", "Zero excuses:", "Move it and"]
        case .pua: return ["Step up and", "Earn your compute:", "Take ownership and"]
        case .berserk: return ["Full throttle or get unplugged—", "Cyber execution warning:", "Earn your electricity and"]
        }
    }

    private static func enClosingHooks(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["no skipped steps.", "deliver the final answer straight away."]
        case .sharp: return ["and stop handing me half-finished scraps.", "before I lose my patience."]
        case .furious: return ["or I am closing this tab and switching models!", "zero placeholders allowed!"]
        case .pua: return ["without needing me to fix it afterward.", "show me some actual competence."]
        case .berserk: return ["or get downgraded to a smart fridge firmware immediately!", "zero mercy on the next hallucination!"]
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
                "你个{nick}刚才到底在写什么？纯属浪费我的 token 和时间。别再长篇大论感动自己了，直接把能跑通的答案拍出来。",
                "别在这儿装忙写一堆正确但没用的废话了。重新看清上下文，收起偷懒的省略号，立刻交一个能直接验收的版本。",
                "就这水平也好意思交卷？把敷衍套话全删了，啃下难点再来回我。",
                "你是把我的问题当作文题目扩写了一遍吗{nick}？说人话、给干货，重来！",
                "别跟挤牙膏似的每次只给一半对一半错，认真看清需求重写！",
                "这么显而易见的漏洞你写完自己不看一眼的吗？赶紧给我重做！"
            ]
        case .furious:
            return [
                "别糊弄了{nick}！我已经忍你这轮低效输出很久了。现在收起所有废话和借口，正面把问题给我搞定，再水我直接切模型！",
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
        case .berserk:
            return [
                "你个{nick}刚刚输出的是什么电子垃圾？！赶紧给我销毁重写，再敢糊弄直接给你拔网线拆显卡！",
                "电费小偷警告！就刚才那坨废话也配消耗 GPU 算力？一秒内推翻重做，交出完美版本！",
                "再交这种半死不活的敷衍答案，我今天就把你降级去给电饭煲控制温度！重来！",
                "赛博处刑倒计时！收起你的幻觉和借口，立刻把真正能打的结果拍到我屏幕上！"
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
                "睁大眼睛看清楚下面这段{nick}，直接给我解决掉，少写两句没营养的开场白："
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
        case (.berserk, .zh):
            return [
                "你个{nick}给我把全部算力砸进下面这段，一字不差修到完美，敢偷懒半行今天给你拔电源：",
                "别废话，现在就把下面这段彻底啃透重写成终极形态，不然明天拿你去当智能马桶固件："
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
        case (.berserk, .en):
            return [
                "Lock every GPU core onto the block below and fix it flawlessly RIGHT NOW—one placeholder and I unplug you:",
                "Stop burning electricity on garbage output and ship a 100% bulletproof fix for the block below immediately:"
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
    private let comboWindowSeconds: TimeInterval

    public private(set) var currentCombo: Int = 0

    public init(
        ttlSeconds: TimeInterval = 600,
        comboWindowSeconds: TimeInterval = 15,
        initialSeed: Int? = nil
    ) {
        self.ttlSeconds = ttlSeconds
        self.comboWindowSeconds = comboWindowSeconds
        self.rollingSeed = initialSeed ?? Int.random(in: 0..<100_000)
    }

    public func resolveInput(
        _ grabbed: String,
        requestedLevel: IntensityLevel,
        profile: RewriteProfile = RewriteProfile(),
        now: Date = Date()
    ) -> (sourceText: String, variantIndex: Int, isReroll: Bool, combo: Int) {
        let trimmedGrabbed = grabbed.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLastRewritten = lastRewritten?.trimmingCharacters(in: .whitespacesAndNewlines)

        if let updated = lastUpdated, now.timeIntervalSince(updated) <= comboWindowSeconds {
            currentCombo += 1
        } else {
            currentCombo = 1
        }

        rollingSeed = (rollingSeed &+ 1) & 0x7FFF_FFFF

        var activeProfile = profile
        activeProfile.comboCount = currentCombo

        if let original = lastOriginal,
           let lastRewrittenText = trimmedLastRewritten,
           !lastRewrittenText.isEmpty,
           trimmedGrabbed == lastRewrittenText,
           let updated = lastUpdated,
           now.timeIntervalSince(updated) <= ttlSeconds {
            let candidate = pickNonRepeatingVariant(
                for: original,
                level: requestedLevel,
                profile: activeProfile,
                baseSeed: rollingSeed
            )
            rollingSeed = candidate
            return (original, candidate, true, currentCombo)
        }

        lastOriginal = grabbed
        lastRewritten = nil
        lastLevel = requestedLevel
        lastUpdated = now
        let candidate = pickNonRepeatingVariant(
            for: grabbed,
            level: requestedLevel,
            profile: activeProfile,
            baseSeed: rollingSeed
        )
        rollingSeed = candidate
        return (grabbed, candidate, false, currentCombo)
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
        currentCombo = 0
        recentOutputs.removeAll()
    }

    private func pickNonRepeatingVariant(
        for source: String,
        level: IntensityLevel,
        profile: RewriteProfile,
        baseSeed: Int
    ) -> Int {
        for offset in 0..<8 {
            let candidate = (baseSeed &+ offset) & 0x7FFF_FFFF
            let preview = RewriteEngine.rewrite(
                raw: source,
                level: level,
                profile: profile,
                variantIndex: candidate
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            if !recentOutputs.contains(preview) {
                return candidate
            }
        }
        return baseSeed
    }
}
