import Foundation

public struct OptionalLLMRefiner: Sendable {

    private struct ChatCompletionRequest: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }

        let model: String
        let messages: [Message]
        let temperature: Double
    }

    private struct ChatCompletionResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String?
            }
            let message: Message
        }
        let choices: [Choice]
    }

    /// Optionally polishes already-cleaned text via a user-configured OpenAI-compatible endpoint
    /// (e.g. local Ollama, LM Studio, Groq free tier, or OpenRouter).
    /// Immediately returns `text` if disabled, unconfigured, or if any network/HTTP error occurs.
    public static func refineIfEnabled(
        text: String,
        style: WritingStylePreset,
        settings: AppSettings
    ) async -> String {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard settings.optionalLLMEnabled, !trimmedText.isEmpty else {
            return text
        }

        let endpointString = settings.optionalLLMEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !endpointString.isEmpty, let url = URL(string: endpointString) else {
            return text
        }

        let modelName = settings.optionalLLMModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedModel = modelName.isEmpty ? "llama3.2" : modelName

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 8.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let apiKey = settings.optionalLLMAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let systemPrompt = systemInstruction(for: style)
        let payload = ChatCompletionRequest(
            model: resolvedModel,
            messages: [
                .init(role: "system", content: systemPrompt),
                .init(role: "user", content: trimmedText)
            ],
            temperature: 0.2
        )

        guard let bodyData = try? JSONEncoder().encode(payload) else {
            return text
        }
        request.httpBody = bodyData

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8.0
        config.timeoutIntervalForResource = 8.0
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return text
            }

            let decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
            if let refined = decoded.choices.first?.message.content?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !refined.isEmpty {
                return refined
            }
            return text
        } catch {
            return text
        }
    }

    private static func systemInstruction(for style: WritingStylePreset) -> String {
        let styleGuidance: String
        switch style {
        case .natural:
            styleGuidance = "Preserve the speaker's natural voice while keeping grammar, punctuation, and flow crisp."
        case .casual:
            styleGuidance = "Keep it friendly, relaxed, and conversational like a text message."
        case .professional:
            styleGuidance = "Make it clear, polished, and professional for workplace communication."
        case .email:
            styleGuidance = "Format cleanly as an email with clear greeting, body, and sign-off if present."
        case .codePrompt:
            styleGuidance = "Preserve all code identifiers, technical terms, flags, and structure verbatim."
        case .concise:
            styleGuidance = "Make it brief and direct without losing any factual meaning."
        }

        return """
        You are VoxFlow's dictation polisher. Rewrite only the user's dictated text to fix grammar, punctuation, and clarity.
        Style: \(style.displayName) — \(styleGuidance)
        Rules: Do not add explanations, quotes, or commentary. Do not invent facts. Output only the polished text.
        """
    }
}
