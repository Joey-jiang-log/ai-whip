import CoreGraphics
import Foundation

private func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("TEST FAILED: \(message)\n", stderr)
        exit(1)
    }
}

private func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
    if actual != expected {
        fputs("TEST FAILED: \(message)\n  actual:   \(actual)\n  expected: \(expected)\n", stderr)
        exit(1)
    }
}

@main
enum RewriteEngineTests {
    static func main() {
        testLanguageDetection()
        testPolitenessStripping()
        testCodeBlockAndCommandPreservation()
        testIntentClassification()
        testAllLevelsAndEmptySeed()
        testRewriteSessionAntiDoubleWrap()
        testShortCommandNaturalDiversity()
        testCrossPromptSessionDiversity()
        testNormalPromptDiversityAndAntiSlop()
        testDoublePunctuationHygiene()
        testRightOptionTapDetector()
        testBerserkAndPersonalization()
        testSessionComboTracking()
        testComposerRectResolver()
        testAIContextDetector()
        testCoreTaskPreservationNoDistortion()
        testXqcBrutalToneVariety()
        testAppSettingsPersistenceAndRollover()
        print("ALL TESTS PASSED")
    }

    private static func testLanguageDetection() {
        expectEqual(RewriteEngine.detectLanguage("麻烦帮我看下这个报错"), .zh, "Pure Chinese should detect .zh")
        expectEqual(RewriteEngine.detectLanguage("Could you please fix this bug"), .en, "Pure English should detect .en")
        expectEqual(RewriteEngine.detectLanguage("帮我查一下 AuthService.refreshToken() 报错"), .zh, "Mixed Chinese + code symbol should detect .zh")
    }

    private static func testPolitenessStripping() {
        let zhCleaned = RewriteEngine.stripPoliteness("请问一下，麻烦你帮我看看这个接口为什么报错，谢谢啦！", language: .zh)
        expect(!zhCleaned.contains("请问"), "Should strip 请问")
        expect(!zhCleaned.contains("麻烦"), "Should strip 麻烦")
        expect(!zhCleaned.contains("谢谢"), "Should strip 谢谢")
        expect(zhCleaned.contains("看看这个接口为什么报错"), "Should keep core intent: \(zhCleaned)")

        let enCleaned = RewriteEngine.stripPoliteness("Could you please help me fix this login bug, thanks in advance!", language: .en)
        expectEqual(enCleaned, "fix this login bug", "Should strip English politeness cleanly")

        let onlyPolite = RewriteEngine.stripPoliteness("谢谢", language: .zh)
        expectEqual(onlyPolite, "谢谢", "Should fall back to original when stripping empties the text")
    }

    private static func testCodeBlockAndCommandPreservation() {
        let codeBlock = """
        ```ts
        const a = 1;
        console.log(a);
        ```
        """
        let raw = "/fix 麻烦帮我改下这段报错\n\n\(codeBlock)"
        let rewritten = RewriteEngine.rewrite(raw: raw, level: .sharp, customSuffix: "", variantIndex: 0)

        expect(rewritten.hasPrefix("/fix "), "Leading slash command must be preserved at start: \(rewritten)")
        expect(rewritten.contains(codeBlock), "Fenced code block must remain completely intact")
        expect(!rewritten.contains("麻烦帮我"), "Polite prefix should be stripped from body")
    }

    private static func testIntentClassification() {
        expectEqual(RewriteEngine.detectIntent("", hasCodeBlocks: false), .empty, "Empty body without code is .empty")
        expectEqual(RewriteEngine.detectIntent("这个接口还是报错 500", hasCodeBlocks: false), .bugfix, "Error keywords map to .bugfix")
        expectEqual(RewriteEngine.detectIntent("别废话简短总结一下", hasCodeBlocks: false), .speed, "Speed keywords map to .speed")
        expectEqual(RewriteEngine.detectIntent("帮我重构一下这个函数", hasCodeBlocks: false), .coding, "Coding keywords map to .coding")
        expectEqual(RewriteEngine.detectIntent("分析这段逻辑", hasCodeBlocks: true), .coding, "Presence of code blocks maps to .coding")
        expectEqual(RewriteEngine.detectIntent("给我想三个方案", hasCodeBlocks: false), .general, "Other requests map to .general")
    }

    private static func testAllLevelsAndEmptySeed() {
        var zhOutputs = Set<String>()
        var enOutputs = Set<String>()
        var emptyOutputs = Set<String>()

        for level in IntensityLevel.allCases {
            let zh = RewriteEngine.rewrite(raw: "帮我优化这段代码", level: level, variantIndex: 0)
            let en = RewriteEngine.rewrite(raw: "Please optimize this query", level: level, variantIndex: 0)
            let empty = RewriteEngine.rewrite(raw: "   ", level: level, variantIndex: 0)

            expect(!zh.isEmpty && zh.contains("优化这段代码"), "ZH rewrite must contain core for \(level)")
            expect(!en.isEmpty && en.contains("optimize this query"), "EN rewrite must contain core for \(level)")
            expect(!empty.isEmpty, "Empty seed rewrite must produce standalone prompt for \(level)")

            zhOutputs.insert(zh)
            enOutputs.insert(en)
            emptyOutputs.insert(empty)
        }

        expectEqual(zhOutputs.count, IntensityLevel.allCases.count, "All 4 levels should produce distinct Chinese outputs")
        expectEqual(enOutputs.count, IntensityLevel.allCases.count, "All 4 levels should produce distinct English outputs")
        expectEqual(emptyOutputs.count, IntensityLevel.allCases.count, "All 4 levels should produce distinct empty-seed outputs")
    }

    private static func testRewriteSessionAntiDoubleWrap() {
        let session = RewriteSession(ttlSeconds: 600)
        let original = "麻烦帮我看下这个报错"
        let t0 = Date(timeIntervalSince1970: 1_000_000)

        let first = session.resolveInput(original, requestedLevel: .sharp, now: t0)
        expectEqual(first.isReroll, false, "First call is not a reroll")
        expectEqual(first.sourceText, original, "First sourceText matches input")
        let out1 = RewriteEngine.rewrite(raw: first.sourceText, level: .sharp, variantIndex: first.variantIndex)
        session.record(original: first.sourceText, rewritten: out1, level: .sharp, now: t0)

        // User presses hotkey again on the already rewritten text inside the input box.
        let second = session.resolveInput(out1, requestedLevel: .sharp, now: t0.addingTimeInterval(5))
        expectEqual(second.isReroll, true, "Second call with previous output must be recognized as reroll")
        expectEqual(second.sourceText, original, "Reroll must use original text rather than double-wrapping")
        expect(second.variantIndex > first.variantIndex, "Variant index must advance")
        let out2 = RewriteEngine.rewrite(raw: second.sourceText, level: .sharp, variantIndex: second.variantIndex)
        expect(out1 != out2, "Reroll should pick a different phrasing")
        session.record(original: second.sourceText, rewritten: out2, level: .sharp, now: t0.addingTimeInterval(5))

        // User types a completely new prompt.
        let brandNew = "帮我写一个二分查找"
        let third = session.resolveInput(brandNew, requestedLevel: .furious, now: t0.addingTimeInterval(10))
        expectEqual(third.isReroll, false, "New input resets session")
        expectEqual(third.sourceText, brandNew, "New input becomes sourceText")
    }

    private static func testShortCommandNaturalDiversity() {
        var unique = Set<String>()
        for i in 0..<10 {
            let out = RewriteEngine.rewrite(raw: "继续干", level: .sharp, variantIndex: i)
            expect(out.contains("继续干"), "Short command must include core: \(out)")
            expect(!out.contains("：继续干"), "Short command must not use stiff colon sandwich: \(out)")
            expect(!out.contains(": 继续干"), "Short command must not use colon sandwich: \(out)")
            expect(!out.contains("。。") && !out.contains("！。"), "No double punctuation: \(out)")
            unique.insert(out)
        }
        expect(unique.count >= 8, "Expected at least 8 unique outputs for '继续干', got \(unique.count)")
    }

    private static func testCrossPromptSessionDiversity() {
        let session = RewriteSession(ttlSeconds: 600, initialSeed: 42)
        let prompts = ["继续干", "继续干", "继续干", "修下报错", "修下报错", "快点总结"]
        var outputs: [String] = []
        var indices = Set<Int>()

        for (step, p) in prompts.enumerated() {
            let t = Date(timeIntervalSince1970: 2_000_000 + Double(step * 20))
            let resolved = session.resolveInput(p, requestedLevel: .sharp, now: t)
            let rewritten = RewriteEngine.rewrite(raw: resolved.sourceText, level: .sharp, variantIndex: resolved.variantIndex)
            session.record(original: resolved.sourceText, rewritten: rewritten, level: .sharp, now: t)
            outputs.append(rewritten)
            indices.insert(resolved.variantIndex)
        }

        expect(indices.count == prompts.count, "Session must advance variantIndex on every new trigger: \(indices)")
        expect(Set(outputs).count == prompts.count, "Repeated prompts in separate turns must not repeat exact phrasing")
    }

    private static func testNormalPromptDiversityAndAntiSlop() {
        var unique = Set<String>()
        for i in 0..<12 {
            let out = RewriteEngine.rewrite(raw: "麻烦帮我看下这个报错", level: .sharp, variantIndex: i)
            expect(!out.contains("：看下这个报错。"), "Must avoid stiff colon-sandwich template: \(out)")
            expect(!out.contains("AI八股文"), "Must avoid stiff AI buzzwords: \(out)")
            expect(!out.contains("硬核结果"), "Must avoid stiff AI buzzwords: \(out)")
            unique.insert(out)
        }
        expect(unique.count >= 10, "Expected at least 10 unique outputs out of 12, got \(unique.count)")
    }

    private static func testDoublePunctuationHygiene() {
        let samples = ["帮我改一下这个接口。", "赶紧修好！", "为什么还是不行？", "Fix this query!"]
        for sample in samples {
            for level in IntensityLevel.allCases {
                for i in 0..<6 {
                    let out = RewriteEngine.rewrite(raw: sample, level: level, variantIndex: i)
                    expect(!out.contains("。。"), "No double period in: \(out)")
                    expect(!out.contains("！。"), "No bang-period in: \(out)")
                    expect(!out.contains("？。"), "No question-period in: \(out)")
                    expect(!out.contains("!!"), "No double exclamation in: \(out)")
                }
            }
        }
    }

    private static func testRightOptionTapDetector() {
        var detector = RightOptionTapDetector()

        // 1. Clean quick Right Option tap -> .primary
        expectEqual(
            detector.handleFlagsChanged(keyCode: 61, optionPressed: true, shiftPressed: false, controlPressed: false, commandPressed: false, now: 10.0),
            .none,
            "Down event must return .none"
        )
        expectEqual(
            detector.handleFlagsChanged(keyCode: 61, optionPressed: false, shiftPressed: false, controlPressed: false, commandPressed: false, now: 10.12),
            .primary,
            "Quick release of Right Option must trigger .primary"
        )

        // 2. Shift held + Right Option tap -> .escalate
        expectEqual(
            detector.handleFlagsChanged(keyCode: 61, optionPressed: true, shiftPressed: true, controlPressed: false, commandPressed: false, now: 20.0),
            .none,
            "Shift+RightOption down returns .none"
        )
        expectEqual(
            detector.handleFlagsChanged(keyCode: 61, optionPressed: false, shiftPressed: true, controlPressed: false, commandPressed: false, now: 20.15),
            .escalate,
            "Shift+RightOption release must trigger .escalate"
        )

        // 3. Right Option + another key pressed -> .none (normal shortcut usage)
        _ = detector.handleFlagsChanged(keyCode: 61, optionPressed: true, shiftPressed: false, controlPressed: false, commandPressed: false, now: 30.0)
        detector.handleNonModifierKeyDown()
        expectEqual(
            detector.handleFlagsChanged(keyCode: 61, optionPressed: false, shiftPressed: false, controlPressed: false, commandPressed: false, now: 30.10),
            .none,
            "Combo with non-modifier key must cancel tap"
        )

        // 4. Held too long (> 0.45s) -> .none
        _ = detector.handleFlagsChanged(keyCode: 61, optionPressed: true, shiftPressed: false, controlPressed: false, commandPressed: false, now: 40.0)
        expectEqual(
            detector.handleFlagsChanged(keyCode: 61, optionPressed: false, shiftPressed: false, controlPressed: false, commandPressed: false, now: 40.65),
            .none,
            "Long hold (>0.45s) must not trigger tap"
        )

        // 5. Left Option (keyCode 58) -> .none
        _ = detector.handleFlagsChanged(keyCode: 58, optionPressed: true, shiftPressed: false, controlPressed: false, commandPressed: false, now: 50.0)
        expectEqual(
            detector.handleFlagsChanged(keyCode: 58, optionPressed: false, shiftPressed: false, controlPressed: false, commandPressed: false, now: 50.10),
            .none,
            "Left Option must not trigger Right Option tap"
        )

        // 6. Command + Right Option -> .none
        _ = detector.handleFlagsChanged(keyCode: 61, optionPressed: true, shiftPressed: false, controlPressed: false, commandPressed: true, now: 60.0)
        expectEqual(
            detector.handleFlagsChanged(keyCode: 61, optionPressed: false, shiftPressed: false, controlPressed: false, commandPressed: true, now: 60.10),
            .none,
            "Command+RightOption must not trigger"
        )
    }

    private static func testBerserkAndPersonalization() {
        // 1. Berserk tier produces distinct vivid rewrites for zh, en, short, and empty
        let berserkShort = RewriteEngine.rewrite(raw: "继续干", level: .berserk, variantIndex: 0)
        let berserkEn = RewriteEngine.rewrite(raw: "Fix this timeout bug", level: .berserk, variantIndex: 0)
        let berserkEmpty = RewriteEngine.rewrite(raw: "", level: .berserk, variantIndex: 0)
        expect(berserkShort.contains("继续干"), "Berserk short command must preserve core: \(berserkShort)")
        expect(!berserkEn.isEmpty && berserkEn.contains("timeout bug"), "Berserk EN must preserve core: \(berserkEn)")
        expect(!berserkEmpty.isEmpty, "Berserk empty must produce standalone scold")

        // 2. Custom nickname injection appears across rolls
        let nickProfile = RewriteProfile(
            aiNickname: "电费小偷",
            enabledFlavors: Set(RoastFlavor.allCases),
            customLines: [],
            comboCount: 1
        )
        var nickMatches = 0
        for i in 0..<15 {
            let out = RewriteEngine.rewrite(raw: "继续干", level: .berserk, profile: nickProfile, variantIndex: i)
            if out.contains("电费小偷") { nickMatches += 1 }
        }
        expect(nickMatches >= 2, "Custom nickname should weave into rewrites naturally, got \(nickMatches)")

        // 3. Multi-line custom catchphrases
        let lines = RewriteProfile.parseCustomLines(from: "再错就拔电源\n快点写完/别留坑")
        expectEqual(lines.count, 3, "Should parse newline and slash separated custom lines")
        let customProfile = RewriteProfile(aiNickname: "", enabledFlavors: [.noFluff], customLines: lines, comboCount: 1)
        let withCustom = RewriteEngine.rewrite(raw: "帮我查一下这个接口为什么挂了", level: .furious, profile: customProfile, variantIndex: 1)
        expect(lines.contains(where: { withCustom.contains($0) }), "Should append one of the custom lines: \(withCustom)")

        // 4. Flavor toggle disables switchModel threats when off
        let noSwitchProfile = RewriteProfile(
            aiNickname: "废铁",
            enabledFlavors: [.antiTodo],
            customLines: [],
            comboCount: 1
        )
        for i in 0..<12 {
            let out = RewriteEngine.rewrite(raw: "帮我重构一下这个模块的数据结构", level: .firm, profile: noSwitchProfile, variantIndex: i)
            expect(!out.contains("换隔壁模型"), "Disabled .switchModel should not appear in .firm flavor closers: \(out)")
        }
    }

    private static func testSessionComboTracking() {
        let session = RewriteSession(ttlSeconds: 600, comboWindowSeconds: 15, initialSeed: 100)
        let t0 = Date(timeIntervalSince1970: 5_000_000)

        let r1 = session.resolveInput("继续干", requestedLevel: .sharp, now: t0)
        expectEqual(r1.combo, 1, "First trigger starts at combo 1")
        let out1 = RewriteEngine.rewrite(raw: r1.sourceText, level: .sharp, variantIndex: r1.variantIndex)
        session.record(original: r1.sourceText, rewritten: out1, level: .sharp, now: t0)

        let r2 = session.resolveInput(out1, requestedLevel: .sharp, now: t0.addingTimeInterval(4))
        expectEqual(r2.combo, 2, "Trigger within 15s advances combo to 2")
        let out2 = RewriteEngine.rewrite(raw: r2.sourceText, level: .sharp, variantIndex: r2.variantIndex)
        session.record(original: r2.sourceText, rewritten: out2, level: .sharp, now: t0.addingTimeInterval(4))

        let r3 = session.resolveInput(out2, requestedLevel: .furious, now: t0.addingTimeInterval(9))
        expectEqual(r3.combo, 3, "Third trigger within 15s advances combo to 3")
        session.record(original: r3.sourceText, rewritten: out2, level: .furious, now: t0.addingTimeInterval(9))

        // After 20s (> 15s window), combo resets to 1
        let r4 = session.resolveInput("写个脚本", requestedLevel: .sharp, now: t0.addingTimeInterval(30))
        expectEqual(r4.combo, 1, "Trigger after combo window resets to 1")
    }

    private static func testComposerRectResolver() {
        // 1. Inner 620x48 text box inside 720x108 composer card inside 780x720 scroll area -> selects 720x108
        let win1 = CGRect(x: 100, y: 100, width: 1200, height: 820)
        let inner1 = CGRect(x: 340, y: 158, width: 620, height: 48)
        let card1 = CGRect(x: 320, y: 120, width: 720, height: 108)
        let scroll1 = CGRect(x: 300, y: 110, width: 780, height: 720)
        expectEqual(
            ComposerRectResolver.selectBestComposerRect(chain: [inner1, card1, scroll1], windowRect: win1),
            card1,
            "Should select enclosing composer card instead of inner text node or tall scroll area"
        )

        // 2. Thin 650x18 1-line text node inside 740x142 composer with image attachment -> selects 740x142
        let thin2 = CGRect(x: 340, y: 162, width: 650, height: 18)
        let card2 = CGRect(x: 320, y: 120, width: 740, height: 142)
        expectEqual(
            ComposerRectResolver.selectBestComposerRect(chain: [thin2, card2], windowRect: win1),
            card2,
            "Thin single-line input node should resolve up to full composer card"
        )

        // 3. Standalone 300x28 text field directly inside 800x600 window -> stays 300x28
        let win3 = CGRect(x: 50, y: 50, width: 800, height: 600)
        let field3 = CGRect(x: 200, y: 300, width: 300, height: 28)
        expectEqual(
            ComposerRectResolver.selectBestComposerRect(chain: [field3, win3], windowRect: win3),
            field3,
            "Standalone field should not expand to the entire window"
        )

        // 4. Overly wide 1400x120 full-window bar above 680x96 composer -> stops at 680x96
        let win4 = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let composer4 = CGRect(x: 380, y: 30, width: 680, height: 96)
        let wideBar4 = CGRect(x: 20, y: 20, width: 1400, height: 120)
        expectEqual(
            ComposerRectResolver.selectBestComposerRect(chain: [composer4, wideBar4], windowRect: win4),
            composer4,
            "Should stop before overly wide full-window footer bars"
        )
    }

    private static func testAIContextDetector() {
        // 1. Self app is ALWAYS blocked even when onlyInAITools == false
        let selfCtx = FrontmostAppContext(bundleID: "com.aiwhip.desktop", appName: "催AI", windowTitle: "催AI", documentURL: "")
        expectEqual(AIContextDetector.isAllowed(context: selfCtx, onlyInAITools: false), false, "Self app must always be blocked")

        // 2. Known AI desktop apps, coding IDEs, and terminals -> ALLOWED
        let allowedApps: [FrontmostAppContext] = [
            FrontmostAppContext(bundleID: "com.google.antigravity", appName: "Antigravity", windowTitle: "workspace", documentURL: ""),
            FrontmostAppContext(bundleID: "com.antigravity.hans.wrapper.antigravity", appName: "Antigravity 中文", windowTitle: "workspace", documentURL: ""),
            FrontmostAppContext(bundleID: "com.openai.codex", appName: "ChatGPT", windowTitle: "ChatGPT", documentURL: ""),
            FrontmostAppContext(bundleID: "com.anthropic.claudefordesktop", appName: "Claude", windowTitle: "Claude", documentURL: ""),
            FrontmostAppContext(bundleID: "com.todesktop.230313mzl4w4u92", appName: "Cursor", windowTitle: "main.swift", documentURL: ""),
            FrontmostAppContext(bundleID: "com.microsoft.VSCode", appName: "Code", windowTitle: "app.ts", documentURL: ""),
            FrontmostAppContext(bundleID: "com.apple.Terminal", appName: "Terminal", windowTitle: "zsh", documentURL: ""),
            FrontmostAppContext(bundleID: "com.googlecode.iterm2", appName: "iTerm2", windowTitle: "claude", documentURL: ""),
            FrontmostAppContext(bundleID: "dev.warp.Warp-Stable", appName: "Warp", windowTitle: "codex", documentURL: ""),
            FrontmostAppContext(bundleID: "com.kuaishou.codeflicker.editor", appName: "MyFlicker", windowTitle: "准备撰写年度报告", documentURL: ""),
            FrontmostAppContext(bundleID: "com.kuaishou.codeflicker.computeruse", appName: "MyFlicker Computer Use", windowTitle: "MyFlicker", documentURL: "")
        ]
        for ctx in allowedApps {
            expectEqual(AIContextDetector.isAllowed(context: ctx, onlyInAITools: true), true, "Expected AI tool allowed: \(ctx.bundleID)")
        }

        // 3. Non-AI desktop apps (including apps containing "ai" like Mail / AirDroid / Safari) -> BLOCKED
        let blockedApps: [FrontmostAppContext] = [
            FrontmostAppContext(bundleID: "com.tencent.xinWeChat", appName: "WeChat", windowTitle: "微信", documentURL: ""),
            FrontmostAppContext(bundleID: "com.electron.lark", appName: "Feishu", windowTitle: "飞书", documentURL: ""),
            FrontmostAppContext(bundleID: "com.apple.Notes", appName: "Notes", windowTitle: "备忘录", documentURL: ""),
            FrontmostAppContext(bundleID: "com.apple.mail", appName: "Mail", windowTitle: "Inbox", documentURL: ""),
            FrontmostAppContext(bundleID: "com.sandstudio.airdroid", appName: "AirDroid", windowTitle: "AirDroid", documentURL: ""),
            FrontmostAppContext(bundleID: "com.cloudflare.1dot1dot1dot1.macos", appName: "Cloudflare WARP", windowTitle: "WARP", documentURL: "")
        ]
        for ctx in blockedApps {
            expectEqual(AIContextDetector.isAllowed(context: ctx, onlyInAITools: true), false, "Expected non-AI app blocked: \(ctx.bundleID)")
        }

        // 4. Browsers: allow AI tabs, block non-AI tabs
        let aiBrowserTabs: [FrontmostAppContext] = [
            FrontmostAppContext(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "ChatGPT - Google Chrome", documentURL: ""),
            FrontmostAppContext(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "DeepSeek", documentURL: "https://chat.deepseek.com/"),
            FrontmostAppContext(bundleID: "com.apple.Safari", appName: "Safari", windowTitle: "Google Gemini", documentURL: "https://gemini.google.com/app"),
            FrontmostAppContext(bundleID: "company.thebrowser.Browser", appName: "Arc", windowTitle: "Kimi.ai - 帮你看更大的世界", documentURL: ""),
            FrontmostAppContext(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "豆包 - 字节跳动旗下 AI 智能助手", documentURL: ""),
            FrontmostAppContext(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "DataAgent - Google Chrome", documentURL: ""),
            FrontmostAppContext(bundleID: "com.apple.Safari", appName: "Safari", windowTitle: "工作台", documentURL: "https://dataagent.example.com/")
        ]
        for ctx in aiBrowserTabs {
            expectEqual(AIContextDetector.isAllowed(context: ctx, onlyInAITools: true), true, "Expected AI browser tab allowed: \(ctx.windowTitle)")
        }

        let nonAiBrowserTabs: [FrontmostAppContext] = [
            FrontmostAppContext(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "项目周报 - 飞书云文档 - Google Chrome", documentURL: "https://company.feishu.cn/docx/123"),
            FrontmostAppContext(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "Inbox - Gmail - Google Chrome", documentURL: "https://mail.google.com"),
            FrontmostAppContext(bundleID: "com.apple.Safari", appName: "Safari", windowTitle: "GitHub - Pull Requests", documentURL: "https://github.com/org/repo")
        ]
        for ctx in nonAiBrowserTabs {
            expectEqual(AIContextDetector.isAllowed(context: ctx, onlyInAITools: true), false, "Expected non-AI browser tab blocked: \(ctx.windowTitle)")
        }

        // 5. Custom allowlist keyword matches browser tab or internal tool
        let internalTab = FrontmostAppContext(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "内部工作台 - Kwaishop Agent", documentURL: "")
        expectEqual(AIContextDetector.isAllowed(context: internalTab, onlyInAITools: true, customKeywordsRaw: ""), false, "Unlisted internal tab blocked by default")
        expectEqual(AIContextDetector.isAllowed(context: internalTab, onlyInAITools: true, customKeywordsRaw: "内部AI, kwaishop"), true, "Custom keyword allows matching tab")

        // 6. Toggle off onlyInAITools allows WeChat
        let wechat = FrontmostAppContext(bundleID: "com.tencent.xinWeChat", appName: "WeChat", windowTitle: "微信", documentURL: "")
        expectEqual(AIContextDetector.isAllowed(context: wechat, onlyInAITools: false), true, "Disabling onlyInAITools allows non-AI apps")
    }

    private static func testCoreTaskPreservationNoDistortion() {
        let task = "我是汇报，我需要你有一些表格呈现或者结构化呈现"
        let brokenPrefixes = ["直接我是", "赶紧我是", "立刻我是", "去我是", "把我是"]
        let codingJargon = ["TODO", "伪代码", "编译"]

        for level in IntensityLevel.allCases {
            for i in 0..<12 {
                let out = RewriteEngine.rewrite(raw: task, level: level, variantIndex: i)
                expect(out.contains(task), "Exact core task must be preserved verbatim for \(level)[\(i)]: \(out)")
                for bad in brokenPrefixes {
                    expect(!out.contains(bad), "Broken verb gluing '\(bad)' in: \(out)")
                }
                for jargon in codingJargon {
                    expect(!out.contains(jargon), "Coding jargon '\(jargon)' must not leak into report task: \(out)")
                }
            }
        }

        let conditionalTask = "可以帮我对比一下这两个方案的优缺点吗？"
        let outCond = RewriteEngine.rewrite(raw: conditionalTask, level: .sharp, variantIndex: 0)
        expect(outCond.contains("对比一下这两个方案的优缺点"), "Core question must remain intact: \(outCond)")
    }

    private static func testXqcBrutalToneVariety() {
        var furiousSet = Set<String>()
        var berserkSet = Set<String>()
        for i in 0..<12 {
            let f = RewriteEngine.rewrite(raw: "继续干", level: .furious, variantIndex: i)
            let b = RewriteEngine.rewrite(raw: "继续干", level: .berserk, variantIndex: i)
            expect(!f.contains("。。") && !f.contains("！！"), "No double punctuation in furious: \(f)")
            expect(!b.contains("。。") && !b.contains("！！"), "No double punctuation in berserk: \(b)")
            furiousSet.insert(f)
            berserkSet.insert(b)
        }
        expect(furiousSet.count >= 7, "Expected high variety in furious tier, got \(furiousSet.count)")
        expect(berserkSet.count >= 8, "Expected high variety in berserk tier, got \(berserkSet.count)")
    }

    private static func testAppSettingsPersistenceAndRollover() {
        let suiteName = "com.aiwhip.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            expect(false, "Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var now = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14 UTC
        let settings = AppSettings(defaults: defaults, dateProvider: { now })
        expectEqual(settings.level, .sharp, "Default level should be .sharp")
        expectEqual(settings.hotkeyPreset, .rightOption, "Default hotkeyPreset should be .rightOption")
        expectEqual(settings.vfxIntensity, .brutal, "Default vfxIntensity should be .brutal")
        expectEqual(settings.soundEnabled, true, "Default soundEnabled should be true")
        expectEqual(settings.dynamicIslandEnabled, true, "Default dynamicIslandEnabled should be true")
        expectEqual(settings.onlyInAITools, true, "Default onlyInAITools should be true")
        expectEqual(settings.customAllowedApps, "", "Default customAllowedApps should be empty")
        expectEqual(settings.autoSend, false, "Default autoSend should be false")
        expectEqual(settings.todayCount, 0, "Initial todayCount should be 0")

        settings.level = .berserk
        settings.autoSend = true
        settings.hotkeyPreset = .optReturn
        settings.aiNickname = "电费小偷"
        settings.enabledFlavors = [.antiTodo, .cyberExecution]
        settings.vfxIntensity = .crisp
        settings.soundEnabled = false
        settings.dynamicIslandEnabled = false
        settings.onlyInAITools = false
        settings.customAllowedApps = "kwaishop, internal-bot"
        settings.recordTrigger(combo: 4)
        settings.recordTrigger(combo: 2)

        let reloadedSameDay = AppSettings(defaults: defaults, dateProvider: { now })
        expectEqual(reloadedSameDay.level, .berserk, "Level should persist")
        expectEqual(reloadedSameDay.autoSend, true, "autoSend should persist")
        expectEqual(reloadedSameDay.hotkeyPreset, .optReturn, "hotkeyPreset should persist")
        expectEqual(reloadedSameDay.aiNickname, "电费小偷", "aiNickname should persist")
        expectEqual(reloadedSameDay.enabledFlavors, [.antiTodo, .cyberExecution], "enabledFlavors should persist")
        expectEqual(reloadedSameDay.vfxIntensity, .crisp, "vfxIntensity should persist")
        expectEqual(reloadedSameDay.soundEnabled, false, "soundEnabled should persist")
        expectEqual(reloadedSameDay.dynamicIslandEnabled, false, "dynamicIslandEnabled should persist")
        expectEqual(reloadedSameDay.onlyInAITools, false, "onlyInAITools should persist")
        expectEqual(reloadedSameDay.customAllowedApps, "kwaishop, internal-bot", "customAllowedApps should persist")
        expectEqual(reloadedSameDay.todayCount, 2, "todayCount should persist on same day")
        expectEqual(reloadedSameDay.maxComboToday, 4, "maxComboToday should keep highest combo")
        expectEqual(reloadedSameDay.totalCount, 2, "totalCount should persist")

        now = now.addingTimeInterval(86_400 * 2)
        let nextDay = AppSettings(defaults: defaults, dateProvider: { now })
        expectEqual(nextDay.todayCount, 0, "todayCount should reset on a new day")
        expectEqual(nextDay.maxComboToday, 0, "maxComboToday should reset on a new day")
        expectEqual(nextDay.totalCount, 2, "totalCount should remain intact")
    }
}
