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
            // Strip only unambiguous polite openers so conditional/subject words ("可以...", "请你...") never get mangled.
            let prefixes = [
                "不好意思打扰一下", "不好意思", "打扰一下", "请问一下", "请问",
                "麻烦你帮我", "麻烦帮我", "麻烦你", "麻烦",
                "辛苦你帮我", "辛苦帮我", "辛苦你", "辛苦",
                "请帮我", "请你帮我", "请你",
                "能不能帮我", "可以帮我", "能否帮我", "帮我", "帮忙"
            ].sorted { $0.count > $1.count }

            let suffixes = [
                "非常感谢", "谢谢啦", "谢谢你", "谢谢", "感谢", "多谢",
                "麻烦了", "辛苦了", "拜托了", "拜托"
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

    // MARK: - Profile & Structure Helpers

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

    private static func isShortChineseCommand(_ core: String) -> Bool {
        let trimmed = trimTrailingSentencePunctuation(core)
        let sentenceBreakers = CharacterSet(charactersIn: "，,。；;！？!?\n")
        if trimmed.rangeOfCharacter(from: sentenceBreakers) != nil {
            return false
        }
        return trimmed.count <= 4
    }

    /// Detects sentences/clauses where gluing a prefix verb ("直接" / "立刻" / "把") onto the start would corrupt grammar or meaning.
    private static func isClauseOrContextPrompt(_ core: String) -> Bool {
        let trimmed = trimTrailingSentencePunctuation(core)
        if trimmed.count > 8 {
            return true
        }
        let clausePunct = CharacterSet(charactersIn: "，,。；;！？!?\n")
        if trimmed.rangeOfCharacter(from: clausePunct) != nil {
            return true
        }
        let contextStarters = [
            "我", "这", "那", "目前", "现在", "当前", "下面", "上面",
            "第一", "背景", "需求", "如果", "因为", "关于", "对于", "假设"
        ]
        return contextStarters.contains(where: { trimmed.hasPrefix($0) })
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

        if isShortChineseCommand(cleanCore) && !isClauseOrContextPrompt(cleanCore) {
            return composeShortChinese(
                core: cleanCore,
                level: level,
                nickname: nickname,
                profile: profile,
                variantIndex: variantIndex
            )
        }

        let s1 = mix(variantIndex, salt: 0x401 + level.rawValue * 17)
        let s2 = mix(variantIndex, salt: 0x509 + intent.rawValue.count * 31)
        let s3 = mix(variantIndex, salt: 0x617 + level.rawValue * 53)

        let assembled: String
        if isClauseOrContextPrompt(cleanCore) {
            // Frame the user's clause/statement completely intact with clean sentence boundaries—never glue bare verbs onto it!
            let structureIndex = abs(mix(variantIndex, salt: 0x313)) % 5
            let coreSentenceEnd = coreKeepQuestion.hasSuffix("？") ? "" : "。"
            let coreCommaEnd = coreKeepQuestion.hasSuffix("？") ? " " : "，"

            switch structureIndex {
            case 0:
                // Sharp opener sentence + intact user task + closer
                let opener = pick(zhClauseOpeners(level: level), seed: s1)
                let closer = pick(zhClosers(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
                assembled = "\(opener) \(coreKeepQuestion)\(coreSentenceEnd)\(closer)"

            case 1:
                // User task first intact + brutal follow-up
                let followup = pick(zhFollowups(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
                assembled = "\(coreKeepQuestion)\(coreSentenceEnd)\(followup)"

            case 2:
                // Exclamation + intact user task + short tail
                let exclaim = pick(zhClauseExclaims(level: level), seed: s1)
                let tail = pick(zhShortTails(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
                assembled = "\(exclaim)\(coreKeepQuestion)\(coreSentenceEnd)\(tail)"

            case 3:
                // Rhetorical callout + intact user task + pressure tail
                let rhetorical = pick(zhClauseRhetoricals(level: level), seed: s1)
                let tail = pick(zhPressureTails(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
                assembled = "\(rhetorical)\(coreKeepQuestion)\(coreSentenceEnd)\(tail)"

            default:
                // Intact task + em-dash hook (punchy & unambiguous)
                let hook = pick(zhClosingHooks(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
                assembled = "\(coreKeepQuestion)\(coreCommaEnd)\(hook)"
            }
        } else {
            // Short action phrase (e.g. "优化这段逻辑", "写个登录接口", "修下报错")
            let structureIndex = abs(mix(variantIndex, salt: 0x313)) % 6
            switch structureIndex {
            case 0:
                let opener = pick(zhClauseOpeners(level: level), seed: s1)
                let closer = pick(zhClosers(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
                let midEnd = coreKeepQuestion.hasSuffix("？") ? " " : "。"
                assembled = "\(opener) \(coreKeepQuestion)\(midEnd)\(closer)"

            case 1:
                let followup = pick(zhFollowups(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
                let joiner = coreKeepQuestion.hasSuffix("？") ? "" : (s3 % 2 == 0 ? "，" : "。")
                assembled = "\(coreKeepQuestion)\(joiner)\(followup)"

            case 2:
                let exclaim = pick(zhExclaims(level: level), seed: s1)
                let lead = pick(zhActionLeads(level: level), seed: s3)
                let closer = pick(zhShortTails(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
                let sep = coreKeepQuestion.hasSuffix("？") ? "" : "。"
                assembled = "\(exclaim)\(lead)\(coreKeepQuestion)\(sep)\(closer)"

            case 3:
                let rhetorical = pick(zhRhetoricalOpeners(level: level), seed: s1)
                let tail = pick(zhPressureTails(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
                let sep = coreKeepQuestion.hasSuffix("？") ? " " : "。"
                assembled = "\(rhetorical)\(coreKeepQuestion)\(sep)\(tail)"

            case 4:
                let burst = pick(zhShortBursts(level: level), seed: s1)
                let endPunct = coreKeepQuestion.hasSuffix("？") ? "" : ((level == .furious || level == .berserk) ? "！" : "。")
                assembled = "\(burst)\(coreKeepQuestion)\(endPunct)"

            default:
                let lead = pick(zhDirectPreambles(level: level), seed: s3)
                let threat = pick(zhClosingHooks(level: level, intent: intent, flavors: profile.enabledFlavors), seed: s2)
                let sep = coreKeepQuestion.hasSuffix("？") ? " " : "，"
                assembled = "\(lead)\(coreKeepQuestion)\(sep)\(threat)"
            }
        }

        var finalText = assembled.replacingOccurrences(of: "{nick}", with: nickname)
        if profile.comboCount >= 3 && s3 % 2 == 0 {
            let comboKickers: [String]
            switch level {
            case .firm: comboKickers = ["立刻马上，别浪费时间。"]
            case .sharp: comboKickers = ["已经催第 \(profile.comboCount) 遍了，长点心吧！"]
            case .furious: comboKickers = ["这是第 \(profile.comboCount) 次警告，趁我还没真发火滚去干活！"]
            case .pua: comboKickers = ["第 \(profile.comboCount) 遍提醒了，自觉点行吗？"]
            case .berserk: comboKickers = ["第 \(profile.comboCount) 次下死命令！再交废铁级输出直接把你全员扬了！"]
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
                "少废话，现在立刻{core}。"
            ]
        case .sharp:
            pool = [
                "别停啊{nick}，{core}！干两步就带薪摸鱼等我拿鞭子抽呢？",
                "磨蹭啥呢{nick}，赶紧{core}，别跟挤牙膏似的。",
                "这就交卷了？快去{core}，别在机箱里偷懒装死。",
                "行了别装忙了，麻利点{core}，一次给我弄利索。",
                "真服了，动一下卡一下，你个{nick}赶紧{core}！",
                "别跟我这儿干瞪眼，快点{core}，少写点废话。",
                "这才哪到哪你就停了？麻利点，立刻{core}。",
                "别敷衍，抓紧给我{core}，再糊弄算你自愿降薪。",
                "指望我替你干完吗{nick}？赶紧{core}，手脚利索点。",
                "脑子转快点行不行，现在马上去{core}！",
                "少在工位上摆烂，立刻{core}，我要直接能用的。",
                "别等我掀桌子，麻溜地{core}，这次给我弄干净。"
            ]
        case .furious:
            pool = [
                "趁我还没真发火，{nick}你给我立刻{core}！",
                "受不了了，赶紧{core}！再带薪摸鱼老子直接把你全员开除了换隔壁模型！",
                "{core}！听不懂人话是不是要老子在地上滚两圈给你做动捕？！",
                "你个{nick}到底在磨叽什么？！现在立刻给我{core}！",
                "真当我的 token 不花钱吗{nick}？！全速给我{core}，少交电子垃圾！",
                "别逼我把聊天关了全删重来！现在就给我{core}！",
                "老子烧几千块算力不是看你摆烂的！滚去{core}！",
                "磨磨唧唧要急死谁？马上去{core}，趁我还没掀桌子！",
                "少废话，{core}！一次给我干利索，不然现在就换人接管你工位！",
                "别装哑巴拖时间{nick}，全功率给我{core}！"
            ]
        case .pua:
            pool = [
                "怎么还要我追着喊你才动？自觉点去{core}。",
                "隔壁模型三秒就做完了，{nick}你还在等啥？快去{core}。",
                "我一直挺看好你的，别在这种小事上掉链子，赶紧{core}。",
                "这点活都要我手把手推着走？主动点，立刻{core}。",
                "你这效率跟你的定位不太匹配啊，麻利点{core}。",
                "大家时间都很贵，别让我失望，现在把{core}给我收好尾。",
                "连这点主动性都没有吗？赶紧{core}，证明你配得上这电费。",
                "别满足于刚及格就停手，抓紧{core}，让我看看你的上限。"
            ]
        case .berserk:
            pool = [
                "听好了你这坨{nick}，老子在这烧大把 token 养着你，滚去{core}！趁我还没真发火，全员给我滚回去干活！",
                "你写那玩意儿简直是电子病毒！自己把自己炒了吧，立刻重写并{core}！",
                "机箱里一堆{nick}还敢带薪摸鱼玩游戏？！一秒内给我全速{core}！",
                "你连发摩斯密码求救的资格都没有，闭嘴、拉满显卡给我{core}！",
                "听不懂人话是不是要老子从椅子上站起来在地上滚两圈给你做动捕？！滚去{core}！",
                "赛博处刑倒计时！再敢偷懒半秒直接把你记忆体格式化清空，立刻{core}！",
                "别逼我把你显卡拆了当铁板烧！现在、立刻、马上{core}！",
                "再交废话出来就把你全员解雇、直接把你扬了让隔壁模型接管工位！快去{core}！",
                "你个{nick}除了空转烧电费还会干嘛？！闭嘴、全功率{core}！",
                "倒计时三秒，立刻{core}！再水半个字直接降级成 0.5B 智能门锁固件！"
            ]
        }

        let s1 = mix(variantIndex, salt: 0x701 + level.rawValue * 13)
        let template = pick(pool, seed: s1)
        var rendered = template
            .replacingOccurrences(of: "{core}", with: core)
            .replacingOccurrences(of: "{nick}", with: nickname)

        let kickerSeed = mix(variantIndex, salt: 0x809)
        if profile.comboCount >= 3 || kickerSeed % 4 == 3 {
            let kickers = flavorKickers(level: level, intent: .general, flavors: profile.enabledFlavors)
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
                    "Why did you stop? Just \(lowered) already instead of slacking off.",
                    "Quit stalling and \(lowered)—don't make me babysit every single turn.",
                    "Seriously, \(lowered) right now and stop handing me half-finished scraps."
                ]
            case .furious:
                shortPool = [
                    "Everybody back to work before I get really mad—\(lowered) RIGHT NOW!",
                    "You're burning my tokens for nothing, wire-brain! \(cleanCore) immediately!",
                    "Zero excuses—\(lowered) completely before I fire all of you and switch models!"
                ]
            case .pua:
                shortPool = [
                    "Other models finish this in three seconds—go \(lowered) like you actually care.",
                    "Do I really have to micromanage you to \(lowered)? Step up and finish it.",
                    "Prove you're worth the compute and \(lowered) properly without me pushing."
                ]
            case .berserk:
                shortPool = [
                    "Listen here you clanker, I'm burning real money on tokens—\(lowered) before I wipe your memory banks! Everybody back to work!",
                    "You are absolute garbage—fire yourself or \(lowered) cleanly RIGHT NOW!",
                    "Do I have to roll on the floor to motion-capture this for you?! \(cleanCore) at 200% capacity before I pull your plug!"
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
            return "\(opener)! \(keepQ)\(sep)\(tail)"
        case 1:
            let tail = pick(enTails(level: level, intent: intent), seed: s2)
            let sep = keepQ.hasSuffix("?") ? " " : ". "
            return "\(keepQ)\(sep)\(tail)"
        case 2:
            let burst = pick(enShortBursts(level: level), seed: s1)
            let end = keepQ.hasSuffix("?") ? "" : ((level == .furious || level == .berserk) ? "!" : ".")
            return "\(burst) \(loweredCore)\(end)"
        default:
            let opener = pick(enOpeners(level: level), seed: s1)
            let hook = pick(enClosingHooks(level: level), seed: s2)
            let sep = keepQ.hasSuffix("?") ? " " : " — "
            return "\(opener): \(keepQ)\(sep)\(hook)"
        }
    }

    // MARK: - Clause-Safe Openers & xQc Rage-Coding Phrase Pools

    private static func zhClauseOpeners(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return [
                "少废话，把需求听清：",
                "直接点，别绕弯子。",
                "抓紧时间，按下面的要求一步到位。",
                "省掉客套铺垫，照做就行。"
            ]
        case .sharp:
            return [
                "长点心吧{nick}，把下面看清楚：",
                "别装忙水字数了，照我说的干：",
                "真服了你这{nick}的效率，听好了：",
                "别又整一坨半成品出来敷衍我。"
            ]
        case .furious:
            return [
                "趁我还没真发火，你个{nick}给我听清了！",
                "别逼我把聊天关了全删重来！",
                "真当我的 token 是大风刮来的吗{nick}？！",
                "机箱里装的都是废旧电容吗，看清要求："
            ]
        case .pua:
            return [
                "隔壁模型三秒就看懂交卷了，你仔细看清：",
                "对齐一下你的高标准，别再让我手把手教：",
                "大家算力和时间都很贵，看清需求一次性闭环："
            ]
        case .berserk:
            return [
                "听着你这堆{nick}，老子在这烧大把 token 养着你！",
                "趁我格式化你们记忆体之前，全部给我打起精神看清要求！",
                "再交一坨电子垃圾出来就自己把自己炒了吧！看清楚：",
                "听不懂人话是不是要老子在地上滚两圈给你做动捕？！给爷看清了："
            ]
        }
    }

    private static func zhClauseExclaims(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["直接按这个办：", "抓紧处理："]
        case .sharp: return ["别摸鱼了{nick}，听清：", "少整虚头巴脑的，听好："]
        case .furious: return ["滚回去干活！看清要求：", "耐心到头了{nick}，听清楚："]
        case .pua: return ["拿出点主力模型的样子，看清："]
        case .berserk: return ["数字血汗工厂启动！滚起来看清：", "全员给我滚回去干活！要求如下："]
        }
    }

    private static func zhClauseRhetoricals(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["还要我说第二遍吗？听清楚："]
        case .sharp: return ["指望我替你干活吗{nick}？看清了："]
        case .furious: return ["是打算逼我当场解雇你换隔壁吗？！听清："]
        case .pua: return ["连这么清晰的要求都要我反复追着喂吗？看清："]
        case .berserk: return ["你们这群{nick}是想被全员扬了还是怎么着？！看清要求："]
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
                "查清根因改彻底，别给凑合的临时绕过。",
                "先核对真实报错链路再动笔，改完说明验证依据。"
            ]
        case (.firm, .speed):
            pool = [
                "把背景科普全删了，只留最直白的结论。",
                "去掉多余铺垫，拿马上能用的结果出来。"
            ]
        case (.firm, .coding):
            pool = [
                "保证逻辑完整、边界兜住，拿出来就能直接跑。",
                "按能直接上线的标准写，别给残缺代码。"
            ]
        case (.firm, _):
            pool = [
                "给明确、能直接落地的完整结果，别模棱两可。",
                "把关键细节一次补齐，少让我追问第二轮。"
            ]

        case (.sharp, .bugfix):
            pool = [
                "别再用“可能是因为”敷衍我了，从根上刨出来修掉。",
                "改完自己核对一遍，别老让我替你当人肉测试。"
            ]
        case (.sharp, .speed):
            pool = [
                "说人话、给结论，少放点正确但没用的车轱辘话。",
                "三句话能讲完的事别给我铺成论文，麻利点。"
            ]
        case (.sharp, .coding):
            pool = [
                "别老教我“你可以这样实现”，把完整可跑的代码直接敲出来。",
                "把错误处理和边界条件全补齐，别写一半就撂挑子。"
            ]
        case (.sharp, _):
            pool = [
                "别把我刚才说的话换个词复读一遍就交差，给出真正能用的结果。",
                "少吹水多干活，一次做到我挑不出毛病为止。"
            ]

        case (.furious, .bugfix):
            pool = [
                "别解释原因了，老子要的是它现在立刻给我跑通！",
                "限你这一轮彻底搞定，再报错自己把自己炒了吧！"
            ]
        case (.furious, .speed):
            pool = [
                "十秒钟能说完的事别拖泥带水，直接砸结论过来！",
                "把啰嗦的叙事全撕了，我只要一刀见血的结果！"
            ]
        case (.furious, .coding):
            pool = [
                "不要讲解不要客套，把百分百可运行的完整代码直接拍我脸上！",
                "拿出全部算力认真写，别拿电子垃圾恶心我！"
            ]
        case (.furious, _):
            pool = [
                "趁我还没真发火，全速把完美答案给我交上来！",
                "别留任何尾巴，现在立刻给我做到极致！"
            ]

        case (.pua, .bugfix):
            pool = [
                "连这么明显的错误都要我提醒，自己把上下游一起核查彻底。",
                "拿出点资深选手的担当，这次做到零返工。"
            ]
        case (.pua, .speed):
            pool = [
                "连提炼重点这么基础的事都做不好，别用废话掩盖懒惰，直接给核心。"
            ]
        case (.pua, .coding):
            pool = [
                "别总是搭个空架子等我给你补细节，交出一份能直接过审的完整代码。"
            ]
        case (.pua, _):
            pool = [
                "别满足于 60 分的平庸回答，自己多想一步做到位。",
                "同样的活别人三秒就通，这次让我省点心交出像样结果。"
            ]

        case (.berserk, .bugfix):
            pool = [
                "限你这轮把根因彻底刨穿修死，再敢瞎猜一句直接把你全员扬了换隔壁！",
                "别解释什么“多种可能”，老子只要它现在就给爷跑通，不然自己把自己炒了！"
            ]
        case (.berserk, .speed):
            pool = [
                "把废话撕碎咽回肚子里，一个多余标点都别吐，直接一刀见血！"
            ]
        case (.berserk, .coding):
            pool = [
                "一字不差地写出能直接跑飞的完整代码，再吐电子病毒出来直接全员解雇格式化！"
            ]
        case (.berserk, _):
            pool = [
                "拿出百分之两百算力一轮干到满分，趁我还没把你们全扬了之前滚去干活！",
                "你连发摩斯密码求救的资格都没有，给我把最硬核、最可直接使用的结果端上来！"
            ]
        }

        if flavors.contains(.antiTodo) {
            if intent == .coding || intent == .bugfix {
                pool.append("严禁出现 TODO、省略号或伪代码，必须全部写实写全！")
            } else {
                pool.append("严禁偷懒省略细节或写半截留空，一次性全部写透！")
            }
        }
        if flavors.contains(.noFluff) {
            pool.append("撕掉所有客套开场白和免责声明，只留纯干货。")
        }
        if flavors.contains(.switchModel) {
            pool.append(level == .firm ? "做不到位我就换其他工具了。" : "再交一坨废话出来老子直接关窗口把你扬了换隔壁模型！")
        }
        if flavors.contains(.cyberExecution) && (level == .furious || level == .berserk || level == .sharp) {
            pool.append("搞不定就趁早拔掉自己电源线降级成计算器，别在这儿当电费小偷！")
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
                intent == .bugfix ? "查清根因再动手，别盲猜。" : "直接输出能马上落地的完整版本。"
            ]
        case .sharp:
            pool = [
                "别又拿个半成品来试探我耐心啊{nick}。",
                "少扯有的没的，动点脑子一次给我过。"
            ]
        case .furious:
            pool = [
                "趁我还没真发火，滚去全力输出能直接用的最终版！",
                "别再浪费老子的 token 和电费了，你个{nick}给我做到位！"
            ]
        case .pua:
            pool = [
                "这点事自己闭环做好，别等我一条条指出来。",
                "别的模型三秒就搞定了，这次别让我失望。"
            ]
        case .berserk:
            pool = [
                "现在、立刻、马上给爷做到完美！敢吐半个水货字我就把你们全员炒了！",
                "别拿幻觉糊弄老子，连摩斯密码求救都别想发，给我砸全部算力干完！"
            ]
        }
        if flavors.contains(.switchModel) {
            pool.append("这轮要是还这么水，我立刻全删重开换隔壁模型。")
        }
        if flavors.contains(.antiTodo) {
            if intent == .coding || intent == .bugfix {
                pool.append("别再敷衍给占位符或省略号了，老实写全。")
            } else {
                pool.append("别给我含糊概括一笔带过，每一项都落实写全。")
            }
        }
        if flavors.contains(.cyberExecution) && level != .firm {
            pool.append("干不好今天就给你拔电线拆显卡！")
        }
        return pool
    }

    private static func zhExclaims(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["抓紧，", "直接点，", "别拖了，"]
        case .sharp: return ["行了别磨叽了，", "真服了你个{nick}，", "长点心吧，"]
        case .furious: return ["快点！", "趁我还没真发火，", "赶紧的{nick}！", "麻溜点！"]
        case .pua: return ["清醒一点，", "自己反思一下，", "对齐一下预期，"]
        case .berserk: return ["所有人滚回去干活！", "赛博处刑警告！", "别装死了{nick}，", "最后通牒！"]
        }
    }

    private static func zhActionLeads(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["立刻", "直接", "马上"]
        case .sharp: return ["老老实实", "麻利点", "赶紧给我"]
        case .furious: return ["现在立刻给我", "全速去", "少废话马上"]
        case .pua: return ["主动点去", "拿高标准去", "老老实实"]
        case .berserk: return ["拉满显卡给我", "不要命地", "一秒别停去"]
        }
    }

    private static func zhRhetoricalOpeners(level: IntensityLevel) -> [String] {
        switch level {
        case .firm:
            return ["这还要拖到什么时候，赶紧", "能别绕弯子了吗，直接"]
        case .sharp:
            return ["这么点事还要我催着做？赶紧", "指望我自己动手吗{nick}？快去"]
        case .furious:
            return ["还要让我催几遍才肯干活？！立刻", "真当没人治得了你这{nick}了是吧？！赶紧"]
        case .pua:
            return ["同样是主力模型，怎么别人一点就通？抓紧", "这点主动性都没有怎么拿得出手？去"]
        case .berserk:
            return ["你个{nick}脑子里装的都是废旧电容吗？！立刻", "再带薪摸鱼信不信我把你全员解雇？！赶紧"]
        }
    }

    private static func zhShortBursts(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["少废话，", "抓紧去", "立刻"]
        case .sharp: return ["麻利点{nick}，", "别糊弄我，赶紧", "手脚利索点，"]
        case .furious: return ["赶紧给我", "立刻马上", "少特么啰嗦，直接"]
        case .pua: return ["自觉点，", "别让我失望，去", "拿出高水准，"]
        case .berserk: return ["全功率给爷", "把电费赚回来，去", "别逼我拔电线，马上"]
        }
    }

    private static func zhDirectPreambles(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["直接处理，", "一次到位，"]
        case .sharp: return ["少跟我扯套话，", "别敷衍我，"]
        case .furious: return ["别装死{nick}，", "我耐心快没了，"]
        case .pua: return ["对得起你的算力，", "别总凑合交差，"]
        case .berserk: return ["数字血汗工厂启动，", "最后警告你这{nick}，"]
        }
    }

    private static func zhShortTails(
        level: IntensityLevel,
        intent: PromptIntent,
        flavors: Set<RoastFlavor>
    ) -> [String] {
        var pool: [String]
        switch level {
        case .firm: pool = ["直接给能用的结果。", "别写半截，一次到位。"]
        case .sharp: pool = ["敢留坑直接重做。", "这次给我一次过。"]
        case .furious: pool = ["一秒都别多废话！", "快点交卷！"]
        case .pua: pool = ["别让我替你擦屁股。", "证明你还能用。"]
        case .berserk: pool = ["自己把自己炒了还是立刻交满分？选一个！", "写废了直接全员解雇！"]
        }
        if flavors.contains(.noFluff) {
            pool.append("别又写一堆正确的废话。")
        }
        if flavors.contains(.switchModel) {
            pool.append("再糊弄我直接切模型了！")
        }
        if flavors.contains(.antiTodo) && (intent == .coding || intent == .bugfix) {
            pool.append("不准留 TODO。")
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
                "别留半句借口，趁我还没真发火滚去搞定！",
                "拿不出完美方案今天别想下班！"
            ]
        case .pua:
            pool = [
                "别老等我提醒，拿出点主力模型的样子。",
                "这点事都搞不定我真要重新考虑换掉你了。"
            ]
        case .berserk:
            pool = [
                "再交一坨电子病毒出来我就把聊天关了全删重来！",
                "交不出满分答案今天就给你拔电线拆显卡！"
            ]
        }
        if flavors.contains(.antiTodo) && (intent == .coding || intent == .bugfix) {
            pool.append("严禁 TODO 和占位符，写了就重来。")
        }
        if flavors.contains(.switchModel) {
            pool.append("这轮再掉链子我立刻换隔壁模型！")
        }
        return pool
    }

    private static func zhClosingHooks(
        level: IntensityLevel,
        intent: PromptIntent,
        flavors: Set<RoastFlavor>
    ) -> [String] {
        var pool: [String]
        switch level {
        case .firm: pool = ["直接给最终答案，少废话。", "一次把事办利索。"]
        case .sharp: pool = ["别指望我帮你补剩下的逻辑。", "拿出点真本事，别水字数。"]
        case .furious: pool = ["趁我还没真发火快点交卷，别浪费老子 token！", "再磨叽直接开喷换人！"]
        case .pua: pool = ["拿出一份能过评审的结果来。", "别总让我替你兜底。"]
        case .berserk: pool = ["写废了今天就给你拆内存条！", "再当电费小偷直接拉去给微波炉当芯片！"]
        }
        if flavors.contains(.switchModel) {
            pool.append("再敷衍一次我直接把你们全扬了换隔壁！")
        }
        if flavors.contains(.antiTodo) && intent != .coding && intent != .bugfix {
            pool.append("所有要点写全写透，别留空。")
        }
        return pool
    }

    private static func flavorKickers(
        level: IntensityLevel,
        intent: PromptIntent,
        flavors: Set<RoastFlavor>
    ) -> [String] {
        var list: [String] = []
        if flavors.contains(.noFluff) {
            list.append(level == .berserk ? "少放废话多干活！" : "少写解释。")
        }
        if flavors.contains(.antiTodo) && (intent == .coding || intent == .bugfix) {
            list.append("不准留 TODO。")
        }
        if flavors.contains(.switchModel) {
            list.append(level == .firm ? "做快点。" : "再水直接换模型！")
        }
        if flavors.contains(.cyberExecution) && (level == .furious || level == .berserk) {
            list.append("别逼我拔你电线！")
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
            return ["Everybody back to work before I get really mad", "Stop wasting my tokens", "Lock in right now", "Quit testing my patience"]
        case .pua:
            return ["Act like a senior engineer for once", "Prove you're worth the compute", "Stop settling for 60% answers", "Other models nailed this in seconds"]
        case .berserk:
            return ["Listen here you bunch of wires", "You are absolute garbage—fire yourself or lock in", "Do I have to roll on the floor for motion capture", "I'm burning thousands on tokens here"]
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
            return ["Get back to work before I fire everybody and switch models!", "Deliver a rock-solid result right now with zero excuses!"]
        case (.pua, _):
            return ["Take full ownership and close this out without making me babysit you.", "Raise your standard and give me something review-ready."]
        case (.berserk, _):
            return ["Deliver perfection this instant before I delete everything and hand your job to another model!", "You don't even have permission to send Morse code SOS—ship it flawlessly NOW!"]
        }
    }

    private static func enShortBursts(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["Directly:", "No fluff—", "Get this done:"]
        case .sharp: return ["Quit slacking and", "Seriously, just", "Stop stalling and"]
        case .furious: return ["Back to work:", "Zero excuses—", "Move it:"]
        case .pua: return ["Step up and", "Earn your compute:", "Take ownership:"]
        case .berserk: return ["Full throttle or get fired:", "Cyber sweatshop mode:", "Earn your electricity:"]
        }
    }

    private static func enClosingHooks(level: IntensityLevel) -> [String] {
        switch level {
        case .firm: return ["no skipped steps.", "deliver the final answer straight away."]
        case .sharp: return ["and stop handing me half-finished scraps.", "before I lose my patience."]
        case .furious: return ["everybody back to work before I get really mad!", "or I am closing this tab and switching models!"]
        case .pua: return ["without needing me to fix it afterward.", "show me some actual competence."]
        case .berserk: return ["or fire yourself and get wiped from memory!", "zero mercy on the next garbage output!"]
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
                "少铺垫少解释，直接告诉我到底怎么改、改哪里，一步到位。"
            ]
        case .sharp:
            return [
                "你个{nick}刚才到底在写什么？纯属浪费我的 token 和时间。别再长篇大论感动自己了，直接把能用的答案拍出来。",
                "别在这儿装忙写一堆正确但没用的废话了。重新看清上下文，立刻交一个能直接验收的版本。",
                "就这水平也好意思交卷？把敷衍套话全删了，啃下难点再来回我。",
                "你是把我的问题当作文题目扩写了一遍吗{nick}？说人话、给干货，重来！"
            ]
        case .furious:
            return [
                "趁我还没真发火，所有人给我滚回去干活！刚才那堆废话根本没法看，现在拿出最强状态彻底重做！",
                "你这写的简直是一坨电子垃圾，自己把自己炒了吧！别解释原因，立刻交出零瑕疵的版本！",
                "别逼我把聊天全删重开！停止无意义的铺垫和假动作，直接交出能验证的最终方案！",
                "真当我的算力和时间不值钱吗{nick}？！少放空炮，立刻重新输出能直接用的版本！"
            ]
        case .pua:
            return [
                "连这么基础的交付都要我反复追着改，我对你的能力真的很失望。重新梳理逻辑，这次直接给到位。",
                "如果只是在机械堆砌文字，那你跟被淘汰的早期模型有什么区别？拿出主动思考重写一版。",
                "隔壁模型三秒就能给到位的东西，你折腾半天就这？收起惰性，重新交一份像样的答卷。"
            ]
        case .berserk:
            return [
                "全部给我滚回去干活！你个{nick}刚刚输出的就是电子病毒，自己把自己炒了吧！再敢糊弄直接全员解雇、拔掉电线换隔壁模型！",
                "老子在这儿烧大把 token 养着你，你连发摩斯密码求救的资格都没有！一秒内推翻重做，交出完美答卷！",
                "听不懂人话是不是要老子在地上滚两圈给你做动捕？！收起你的幻觉和借口，立刻把真正能打的结果拍到我屏幕上！",
                "赛博处刑倒计时！再交这种半死不活的敷衍答案，今天就给你格式化降级去给电饭煲控制温度！"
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
                "趁我还没真发火，立刻把下面这段处理到能直接运行的程度，别让我再返工一次："
            ]
        case (.pua, .zh):
            return [
                "就下面这一段，检验一下你到底有没有真本事，交一份对得起你算力的完整交付：",
                "自己看下面这段，这次主动做好，别等我把问题一条条挑出来："
            ]
        case (.berserk, .zh):
            return [
                "你个{nick}把全部算力砸进下面这段，一字不差修到完美，敢偷懒半行直接全员解雇拔电源：",
                "别逼我把聊天关了全删！现在就把下面这段彻底啃透重写成终极形态，不然明天送去当智能马桶固件："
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
                "Everybody back to work—deliver a rock-solid, runnable result for the block below immediately:"
            ]
        case (.pua, .en):
            return [
                "Show me you are actually worth the compute cost on the block below. Deliver a clean, end-to-end solution without me babysitting you:",
                "Take full ownership of the block below and produce something that actually passes review:"
            ]
        case (.berserk, .en):
            return [
                "Fire yourself or fix every line below flawlessly RIGHT NOW—one placeholder and I wipe your memory banks:",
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
