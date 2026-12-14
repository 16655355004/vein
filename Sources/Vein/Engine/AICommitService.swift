import Foundation
import Security

struct AIConfig: Equatable {
    static let defaultBaseURL = "https://api.deepseek.com/v1"
    static let defaultModel = "deepseek-chat"

    var baseURL: String
    var model: String
    var apiKey: String

    var isConfigured: Bool {
        !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        normalizedCompletionsURL != nil &&
        (!apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoopbackEndpoint)
    }

    var isLoopbackEndpoint: Bool {
        guard let url = normalizedCompletionsURL,
              let host = url.host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1"
    }

    /// 规范化 OpenAI 兼容接口地址，支持填入：
    /// - https://api.deepseek.com
    /// - https://api.deepseek.com/v1
    /// - https://api.deepseek.com/v1/chat/completions
    var normalizedCompletionsURL: URL? {
        Self.normalizeCompletionsURL(baseURL)
    }

    static func normalizeCompletionsURL(_ raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }

        let targetString: String
        if trimmed.hasSuffix("/chat/completions") {
            targetString = trimmed
        } else if trimmed.hasSuffix("/v1") || trimmed.hasSuffix("/v1beta") || trimmed.hasSuffix("/openai") {
            targetString = trimmed + "/chat/completions"
        } else {
            targetString = trimmed + "/v1/chat/completions"
        }

        guard let url = URL(string: targetString),
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return nil
        }

        if scheme == "https" {
            return url
        }
        if scheme == "http" && (host == "localhost" || host == "127.0.0.1" || host == "::1") {
            return url
        }
        return nil
    }
}

enum AICommitError: LocalizedError {
    case notConfigured
    case invalidEndpoint
    case emptyDiff
    case httpError(Int, String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "请先配置 AI 接口与 API Key"
        case .invalidEndpoint:
            return "API 地址无效（仅支持 https:// 或本机 localhost）"
        case .emptyDiff:
            return "当前没有可用于生成提交说明的代码改动"
        case .httpError(let code, let detail):
            return detail.isEmpty ? "AI 请求失败 (HTTP \(code))" : "AI 请求失败 (\(code))：\(detail)"
        case .invalidResponse:
            return "AI 返回内容为空或格式无法解析"
        }
    }
}

/// 轻量级 OpenAI 兼容接口客户端（内置 DeepSeek 默认预设，API Key 存于 macOS 钥匙串）。
@MainActor
final class AICommitService: ObservableObject {
    @Published var config: AIConfig
    @Published var isGenerating: Bool = false
    @Published var isReviewing: Bool = false

    private static let baseURLKey = "com.vein.ai.baseURL"
    private static let modelKey = "com.vein.ai.model"
    private static let keychainService = "com.vein.git.ai"
    private static let keychainAccount = "openai_compatible_api_key"

    private var activeTask: Task<String, Error>?
    private var reviewTask: Task<String, Error>?

    init() {
        let savedBase = UserDefaults.standard.string(forKey: Self.baseURLKey) ?? AIConfig.defaultBaseURL
        let savedModel = UserDefaults.standard.string(forKey: Self.modelKey) ?? AIConfig.defaultModel
        let savedKey = Self.readKeychainKey() ?? ""
        self.config = AIConfig(baseURL: savedBase, model: savedModel, apiKey: savedKey)
    }

    func saveConfig(baseURL: String, model: String, apiKey: String) {
        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        let finalBase = cleanBase.isEmpty ? AIConfig.defaultBaseURL : cleanBase
        let finalModel = cleanModel.isEmpty ? AIConfig.defaultModel : cleanModel

        UserDefaults.standard.set(finalBase, forKey: Self.baseURLKey)
        UserDefaults.standard.set(finalModel, forKey: Self.modelKey)
        Self.saveKeychainKey(cleanKey)

        self.config = AIConfig(baseURL: finalBase, model: finalModel, apiKey: cleanKey)
    }

    func resetToDeepSeekPreset() {
        config.baseURL = AIConfig.defaultBaseURL
        config.model = AIConfig.defaultModel
    }

    func cancel() {
        activeTask?.cancel()
        activeTask = nil
        isGenerating = false
    }

    func cancelReview() {
        reviewTask?.cancel()
        reviewTask = nil
        isReviewing = false
    }

    func reviewDiff(from diffContext: String) async throws -> String {
        guard config.isConfigured else {
            throw AICommitError.notConfigured
        }
        guard let endpointURL = config.normalizedCompletionsURL else {
            throw AICommitError.invalidEndpoint
        }
        let trimmedDiff = diffContext.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDiff.isEmpty else {
            throw AICommitError.emptyDiff
        }

        reviewTask?.cancel()
        isReviewing = true
        defer { isReviewing = false }

        let currentConfig = config
        let task = Task.detached(priority: .userInitiated) { () throws -> String in
            try await Self.requestDiffReview(
                endpointURL: endpointURL,
                model: currentConfig.model.trimmingCharacters(in: .whitespacesAndNewlines),
                apiKey: currentConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                diffContext: trimmedDiff
            )
        }
        reviewTask = task
        let result = try await task.value
        reviewTask = nil
        return result
    }

    func generateCommitMessage(from diffContext: String) async throws -> String {
        guard config.isConfigured else {
            throw AICommitError.notConfigured
        }
        guard let endpointURL = config.normalizedCompletionsURL else {
            throw AICommitError.invalidEndpoint
        }
        let trimmedDiff = diffContext.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDiff.isEmpty else {
            throw AICommitError.emptyDiff
        }

        activeTask?.cancel()
        isGenerating = true
        defer { isGenerating = false }

        let currentConfig = config
        let task = Task.detached(priority: .userInitiated) { () throws -> String in
            try await Self.requestCommitMessage(
                endpointURL: endpointURL,
                model: currentConfig.model.trimmingCharacters(in: .whitespacesAndNewlines),
                apiKey: currentConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                diffContext: trimmedDiff
            )
        }
        activeTask = task
        let result = try await task.value
        activeTask = nil
        return result
    }

    nonisolated private static func requestCommitMessage(
        endpointURL: URL,
        model: String,
        apiKey: String,
        diffContext: String
    ) async throws -> String {
        let systemPrompt = """
        你是一名资深软件工程师。请根据提供的 Git 改动内容，生成一条简洁、准确、规范的中文 Git 提交说明（Conventional Commits 格式）。
        要求：
        1. 第一行格式为：<类型>: <简明中文摘要>（类型仅限 feat / fix / refactor / perf / style / docs / chore / test / build），控制在 45 字以内。
        2. 若改动仅涉及单一清晰主题，只输出这一行；若涉及多个明显模块，可在空一行后用最多 3 条简短 `- ` 要点补充。
        3. 只输出纯文本提交说明本身，不要包含任何解释、前后缀、引号或 Markdown 代码块标记。
        """

        let payload: [String: Any] = [
            "model": model,
            "temperature": 0.2,
            "max_tokens": 220,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": "请根据以下 Git 改动生成提交说明：\n\n\(diffContext)"]
            ]
        ]

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Vein-Git-Client", forHTTPHeaderField: "User-Agent")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        try Task.checkCancellation()

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let errMsg = extractErrorMessage(from: data)
            throw AICommitError.httpError(http.statusCode, errMsg)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let rawContent = message["content"] as? String else {
            throw AICommitError.invalidResponse
        }

        let cleaned = cleanGeneratedMessage(rawContent)
        guard !cleaned.isEmpty else {
            throw AICommitError.invalidResponse
        }
        return cleaned
    }

    nonisolated private static func requestDiffReview(
        endpointURL: URL,
        model: String,
        apiKey: String,
        diffContext: String
    ) async throws -> String {
        let systemPrompt = """
        你是一名严谨的资深代码审查工程师。请对提供的 Git 改动进行提交前快速代码审查，用简洁中文输出：
        1. 重点检查：逻辑 Bug、边界条件、并发/内存风险、错误处理遗漏、硬编码密钥或敏感信息、遗留调试代码（print/console.log/TODO）。
        2. 若发现问题，按严重程度用清晰要点列出（包含文件名与简短修改建议，最多 6 条）。
        3. 若改动整体健康、无明显风险，直接简明说明「未发现明显风险」，并给出 1 句核心变更总结。
        4. 不要啰嗦客套，保持高信息密度、易扫读的纯文本/轻列表排版。
        """

        let payload: [String: Any] = [
            "model": model,
            "temperature": 0.15,
            "max_tokens": 700,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": "请审查以下即将提交的 Git 改动：\n\n\(diffContext)"]
            ]
        ]

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Vein-Git-Client", forHTTPHeaderField: "User-Agent")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        try Task.checkCancellation()

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let errMsg = extractErrorMessage(from: data)
            throw AICommitError.httpError(http.statusCode, errMsg)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let rawContent = message["content"] as? String else {
            throw AICommitError.invalidResponse
        }

        let trimmed = rawContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AICommitError.invalidResponse
        }
        return trimmed
    }

    nonisolated static func cleanGeneratedMessage(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // 去除模型可能误加的 Markdown 代码块围栏
        if text.hasPrefix("```") {
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            if lines.count >= 2 {
                var body = Array(lines.dropFirst())
                if let last = body.last, last.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    body.removeLast()
                }
                text = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        // 去除首尾引号
        if (text.hasPrefix("\"") && text.hasSuffix("\"")) ||
           (text.hasPrefix("“") && text.hasSuffix("”")) {
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    nonisolated private static func extractErrorMessage(from data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let errorObj = json["error"] as? [String: Any],
           let msg = errorObj["message"] as? String {
            return msg
        }
        return String(decoding: data.prefix(160), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - macOS Keychain 存储 API Key

    private static func readKeychainKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func saveKeychainKey(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        if key.isEmpty {
            SecItemDelete(query as CFDictionary)
            return
        }
        let data = Data(key.utf8)
        let attrs: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }
}
