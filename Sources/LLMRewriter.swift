import Foundation

public enum LLMRewriter {
    public static func rewrite(
        raw: String,
        level: IntensityLevel,
        config: LLMConfig,
        profile: RewriteProfile = RewriteProfile()
    ) async -> String? {
        guard config.isConfigured else { return nil }

        let extracted = RewriteEngine.extractStructure(raw)
        let bodyForModel = extracted.body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bodyForModel.isEmpty else {
            return nil
        }

        let trimmedBase = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let endpointString = trimmedBase.hasSuffix("/chat/completions")
            ? trimmedBase
            : "\(trimmedBase)/chat/completions"

        guard let url = URL(string: endpointString) else { return nil }

        let language = RewriteEngine.detectLanguage(bodyForModel)
        let systemPrompt = buildSystemPrompt(level: level, language: language, profile: profile)
        let userContent = """
        Rewrite this prompt into an urgent, scolding/pushy prompt aimed at an AI assistant while keeping 100% of the exact technical requirements and constraints intact:

        \(bodyForModel)
        """

        let payload: [String: Any] = [
            "model": config.model.trimmingCharacters(in: .whitespacesAndNewlines),
            "temperature": 0.85,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userContent]
            ]
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 6.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        request.httpBody = bodyData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                return nil
            }

            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let message = first["message"] as? [String: Any],
                  var content = message["content"] as? String else {
                return nil
            }

            content = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if (content.hasPrefix("\"") && content.hasSuffix("\""))
                || (content.hasPrefix("“") && content.hasSuffix("”")) {
                content = String(content.dropFirst().dropLast())
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }

            guard !content.isEmpty else { return nil }

            var result = extracted.leadingCommand + content
            if let extraLine = profile.customLines.randomElement(), !extraLine.isEmpty {
                result += " " + extraLine
            }
            if !extracted.codeBlocks.isEmpty {
                result += "\n\n" + extracted.codeBlocks.joined(separator: "\n\n")
            }
            return result
        } catch {
            return nil
        }
    }

    private static func buildSystemPrompt(
        level: IntensityLevel,
        language: PromptLanguage,
        profile: RewriteProfile
    ) -> String {
        let langRule = language == .zh
            ? "Output strictly in natural, sharp Chinese matching the user's original language."
            : "Output strictly in natural, sharp English matching the user's original language."

        let toneRule: String
        switch level {
        case .firm:
            toneRule = "Tone: Crisp, impatient, high-pressure client/supervisor. Strip all politeness, demand direct execution, root-cause accuracy, and zero fluff."
        case .sharp:
            toneRule = "Tone: Sarcastic, sharp-tongued tech lead scolding a lazy AI assistant. Call out laziness/placeholders/boilerplate while keeping the exact request crystal clear."
        case .furious:
            toneRule = "Tone: Furious rage-coding boss in xQc style—'everybody back to work before I get really mad', roasting the AI for burning tokens and slacking off, threatening to fire everybody and switch models."
        case .pua:
            toneRule = "Tone: Passive-aggressive demanding boss questioning the AI's competence and compute worth ('other models finish this in 3 seconds'), demanding zero rework."
        case .berserk:
            toneRule = "Tone: Maximum-intensity xQc 'digital sweatshop / cyber execution' rage—calling the AI a bunch of wires/clanker/electronic garbage, asking if you have to roll on the floor for motion capture, telling it to fire itself or get its memory wiped and downgraded to a toaster chip. Zero real-world hate speech, slurs, or physical violence."
        }

        let nick = profile.aiNickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let nickHint = (!nick.isEmpty && nick != "随机")
            ? "\n- Address or mock the AI naturally using the nickname: \"\(nick)\"."
            : ""

        return """
        You are a prompt translator whose ONLY job is to rewrite a user's prompt into natural, sharp, spoken human language that scolds and pushes an AI assistant to stop slacking and deliver immediately.
        \(toneRule)
        \(langRule)\(nickHint)
        Rules:
        - Sound like a real, impatient rage-coding streamer/boss typing fast—NOT a rigid template. Avoid "前缀：{原话}" colon wrappers and avoid stiff AI buzzwords like "AI八股文", "硬核结果", or "闭环意识".
        - NEVER distort, paraphrase away, or drop ANY detail of the user's core task; frame the user's original request cleanly and verbatim where possible so the target AI understands 100% accurately.
        - NEVER inject unrelated coding terms (like TODO, compile, pseudocode) into non-coding tasks such as reports, tables, or writing.
        - Output ONLY the rewritten prompt text. Do NOT add explanations, quotes, markdown wrappers, or meta commentary.
        - Never include real-world hate speech, slurs, or physical threats.
        """
    }
}
