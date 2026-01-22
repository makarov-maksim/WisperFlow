//
//  ClaudeService.swift
//  WisperFlow
//
//  Service for interacting with Claude API for summarization
//

import Foundation

enum ClaudeModel: String, CaseIterable, Identifiable, Codable {
    case claude35Sonnet = "claude-sonnet-4-20250514"
    case claude35Haiku = "claude-3-5-haiku-20241022"
    case claude3Opus = "claude-3-opus-20240229"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude35Sonnet: return "Claude Sonnet 4"
        case .claude35Haiku: return "Claude 3.5 Haiku"
        case .claude3Opus: return "Claude 3 Opus"
        }
    }

    var description: String {
        switch self {
        case .claude35Sonnet: return "Best balance of speed and quality (recommended)"
        case .claude35Haiku: return "Fastest and cheapest"
        case .claude3Opus: return "Most capable, slower"
        }
    }
}

enum SummaryStyle: String, CaseIterable, Identifiable, Codable {
    case concise = "concise"
    case detailed = "detailed"
    case bulletPoints = "bullet_points"
    case actionItems = "action_items"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .concise: return "Concise"
        case .detailed: return "Detailed"
        case .bulletPoints: return "Bullet Points"
        case .actionItems: return "Action Items"
        }
    }

    var prompt: String {
        switch self {
        case .concise:
            return "Provide a brief, concise summary (2-3 paragraphs) of the main points discussed."
        case .detailed:
            return "Provide a comprehensive summary covering all topics discussed, key points, and any conclusions reached."
        case .bulletPoints:
            return """
            Summarize in bullet point format:
            - Main topics discussed
            - Key decisions or conclusions
            - Important details mentioned
            """
        case .actionItems:
            return """
            Extract and organize:
            1. **Action Items**: Tasks or to-dos mentioned (with assignees if mentioned)
            2. **Decisions Made**: Any decisions reached
            3. **Key Discussion Points**: Brief summary of main topics
            """
        }
    }
}

enum ClaudeError: LocalizedError {
    case noAPIKey
    case invalidResponse
    case apiError(String)
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .noAPIKey:
            return "Claude API key not configured. Please add your API key in Settings."
        case .invalidResponse:
            return "Invalid response from Claude API"
        case .apiError(let message):
            return "Claude API error: \(message)"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        }
    }
}

final class ClaudeService: Sendable {
    private let baseURL = "https://api.anthropic.com/v1/messages"
    private let apiVersion = "2023-06-01"

    static let defaultSystemPrompt = """
        You are an expert at summarizing meeting transcripts and conversations.
        Be accurate and capture the key information.
        """

    func summarize(
        text: String,
        model: ClaudeModel = .claude35Sonnet,
        style: SummaryStyle = .concise,
        language: String? = nil,
        customSystemPrompt: String? = nil,
        customUserPrompt: String? = nil
    ) async throws -> String {
        // Get values that require MainActor on main thread
        let apiKey = await MainActor.run { KeychainService.get(.claudeAPIKey) }
        guard let apiKey, !apiKey.isEmpty else {
            throw ClaudeError.noAPIKey
        }

        let languageInstruction = language.map { "Respond in \($0) language." } ?? "Respond in the same language as the transcript."

        // Use custom system prompt if provided, otherwise use default
        let baseSystemPrompt = customSystemPrompt?.isEmpty == false ? customSystemPrompt! : Self.defaultSystemPrompt
        let systemPrompt = "\(baseSystemPrompt)\n\(languageInstruction)"

        // Get style prompt (safe since SummaryStyle is Sendable enum)
        let stylePrompt = customUserPrompt?.isEmpty == false ? customUserPrompt! : style.prompt

        let userPrompt = """
        Please summarize the following transcript:

        \(stylePrompt)

        ---
        TRANSCRIPT:
        \(text)
        ---
        """

        let requestBody: [String: Any] = [
            "model": model.rawValue,
            "max_tokens": 4096,
            "system": systemPrompt,
            "messages": [
                ["role": "user", "content": userPrompt]
            ]
        ]

        guard let url = URL(string: baseURL) else {
            throw ClaudeError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ClaudeError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            if let errorResponse = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let error = errorResponse["error"] as? [String: Any],
               let message = error["message"] as? String {
                throw ClaudeError.apiError(message)
            }
            throw ClaudeError.apiError("HTTP \(httpResponse.statusCode)")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]],
              let firstContent = content.first,
              let text = firstContent["text"] as? String else {
            throw ClaudeError.invalidResponse
        }

        return text
    }

    func testConnection() async throws -> Bool {
        let apiKey = await MainActor.run { KeychainService.get(.claudeAPIKey) }
        guard let apiKey, !apiKey.isEmpty else {
            throw ClaudeError.noAPIKey
        }

        // Simple test request
        let requestBody: [String: Any] = [
            "model": ClaudeModel.claude35Haiku.rawValue,
            "max_tokens": 10,
            "messages": [
                ["role": "user", "content": "Hi"]
            ]
        ]

        guard let url = URL(string: baseURL) else {
            throw ClaudeError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            return false
        }

        if httpResponse.statusCode != 200 {
            if let errorResponse = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let error = errorResponse["error"] as? [String: Any],
               let message = error["message"] as? String {
                throw ClaudeError.apiError(message)
            }
            return false
        }

        return true
    }
}
