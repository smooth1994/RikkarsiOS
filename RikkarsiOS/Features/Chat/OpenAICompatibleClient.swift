import Foundation
import UIKit
import SnapKit

struct SignedThinking: Codable {
    var text = ""
    var signature = ""
    var redacted: String?
}

struct ChatTurn {
    let role: String
    var content: Any
    var name: String? = nil
    var toolCallID: String? = nil
    var toolCalls: [OpenAIToolCall]? = nil
    var signedThinking: [SignedThinking]?
    var sentAt: Double?

    var requestObject: [String: Any] {
        var value: [String: Any] = ["role": role, "content": content]
        if let name { value["name"] = name }
        if let toolCallID { value["tool_call_id"] = toolCallID }
        if let toolCalls { value["tool_calls"] = toolCalls.map(\.requestObject) }
        return value
    }
}

struct OpenAIToolCall: Codable, Equatable {
    struct Function: Codable, Equatable {
        var name: String
        var arguments: String
    }
    var id: String
    var type: String = "function"
    var function: Function
    var thoughtSignature: String?

    var requestObject: [String: Any] {
        ["id": id, "type": type, "function": ["name": function.name, "arguments": function.arguments]]
    }
}

struct AgentToolDefinition {
    let name: String
    let description: String
    let parameters: [String: Any]
    let approvalPrompt: ([String: Any]) -> String?
    let execute: @MainActor ([String: Any], @MainActor (String) async -> Bool) async throws -> String

    var requestObject: [String: Any] {
        ["type": "function", "function": ["name": name, "description": description, "parameters": parameters]]
    }
}

struct StoredAgentToolCallsPayload: Codable {
    let format: String
    let text: String
    let toolCalls: [OpenAIToolCall]
    var signedThinking: [SignedThinking]?
    static func decode(_ value: String) -> Self? {
        guard let data = value.data(using: .utf8), let payload = try? JSONDecoder().decode(Self.self, from: data), payload.format == "rikkars-tool-calls-v1" else { return nil }
        return payload
    }

    var displayText: String {
        let calls = toolCalls.map { call -> String in
            let arguments = (try? JSONSerialization.jsonObject(with: Data(call.function.arguments.utf8)))
                .flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.prettyPrinted, .sortedKeys]) }
                .flatMap { String(data: $0, encoding: .utf8) } ?? call.function.arguments
            return "• \(call.function.name)\n\(arguments)"
        }.joined(separator: "\n\n")
        return [text, calls.isEmpty ? nil : "调用工具\n\(calls)"].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

struct StoredToolResultPayload: Codable {
    let format: String
    let toolCallID: String
    let name: String
    let result: String
    static func decode(_ value: String) -> Self? {
        guard let data = value.data(using: .utf8), let payload = try? JSONDecoder().decode(Self.self, from: data), payload.format == "rikkars-tool-result-v1" else { return nil }
        return payload
    }

    var displayText: String { "工具结果 · \(name)\n\(result)" }
}

struct ChatCompletionResult {
    var reasoning: String = ""
    var model: String?
    var tokens: Int?
    let text: String
    let toolCalls: [OpenAIToolCall]
    var signedThinking: [SignedThinking]?
}

struct InlineMedia: Codable {
    let name: String
    let mime: String
    let data: Data
}

struct StoredChatPayload: Codable {
    let format: String
    let text: String
    let imageJPEGBase64: [String]
    var media: [InlineMedia]?

    var displayText: String {
        ([text] + (media ?? []).map { "▸ " + $0.name }).filter { !$0.isEmpty }.joined(separator:"\n")
    }

    static func decode(_ value: String) -> StoredChatPayload? {
        guard let data = value.data(using: .utf8), let payload = try? JSONDecoder().decode(StoredChatPayload.self, from: data), payload.format == "rikkars-chat-v1" else { return nil }
        return payload
    }

    var requestContent: Any {
        var parts: [[String: Any]] = []
        if !text.isEmpty { parts.append(["type": "text", "text": text]) }
        imageJPEGBase64.forEach { image in parts.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(image)"]]) }
        for item in media ?? [] {
            parts.append(["inlineData":["data":item.data.base64EncodedString(),"mimeType":item.mime]])
        }
        return parts
    }
}

@MainActor
struct OpenAICompatibleClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        #if DEBUG
        if session === URLSession.shared, ProcessInfo.processInfo.arguments.contains("--ui-testing-chat") {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [ChatFixtureProtocol.self]
            self.session = URLSession(configuration: config)
            return
        }
        #endif
        self.session = session
    }

    enum ClientError: LocalizedError {
        case invalidURL
        case httpStatus(Int, String)
        case invalidStream
        case service(String)

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Provider 地址无效。"
            case let .httpStatus(code, detail): return "服务返回 HTTP \(code)：\(detail)"
            case let .service(detail): return detail
            case .invalidStream: return "服务响应中没有可识别的文本内容。"
            }
        }
    }

    private func requestTurns(_ turns: [ChatTurn], assistant: AssistantRecord?, additionalSystemContext: String?) -> [ChatTurn] {
        var result = turns
        if let prompt = assistant?.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
            result.insert(ChatTurn(role: "system", content: prompt), at: 0)
        }
        if let additionalSystemContext, !additionalSystemContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let context = ChatTurn(role: "system", content: additionalSystemContext)
            let insertionIndex = result.prefix { $0.role == "system" }.count
            result.insert(context, at: insertionIndex)
        }
        if let limit = assistant?.contextMessageLimit, limit > 0, result.count > limit + (result.first?.role == "system" ? 1 : 0) {
            let system = Array(result.prefix { $0.role == "system" })
            let dialogue = Array(result.dropFirst(system.count))
            var start = max(0,dialogue.count - limit)
            while start > 0, dialogue[start].role == "tool" { start -= 1 }
            result = system + dialogue.dropFirst(start)
        }
        return result
    }

    static func storedTurn(_ message: MessageRecord) -> ChatTurn {
        if let result = StoredToolResultPayload.decode(message.content) {
            return ChatTurn(role: "tool", content: result.result, name: result.name, toolCallID: result.toolCallID)
        }
        if let calls = StoredAgentToolCallsPayload.decode(message.content) {
            return ChatTurn(role: "assistant", content: calls.text.isEmpty ? NSNull() : calls.text, toolCalls: calls.toolCalls, signedThinking:calls.signedThinking)
        }
        return ChatTurn(role: message.role, content: StoredChatPayload.decode(message.content)?.requestContent ?? message.content,sentAt:message.createdAt)
    }

    func requestBody(
        provider: ProviderRecord,
        turns: [ChatTurn],
        assistant: AssistantRecord? = nil,
        additionalSystemContext: String? = nil,
        tools: [AgentToolDefinition] = [],
        selectedModel: String? = nil,
        reasoning: String? = nil,
        search: Bool = false,
        custom: JSONObject = [:]
    ) throws -> JSONObject {
        var selected = provider
        selected.model = selectedModel ?? provider.model
        let variables = PromptVariables(provider:selected,assistant:assistant)
        var messages = requestTurns(turns, assistant: assistant, additionalSystemContext: additionalSystemContext).map(variables.apply)
        if provider.api != .google {
            messages = messages.map { turn in
                guard let parts = turn.content as? [JSONObject], parts.contains(where: { $0["inlineData"] != nil }) else { return turn }
                let normalized = parts.map { item -> JSONObject in
                    item["inlineData"] == nil ? item : ["type":"text","text":"[原会话包含音视频附件]"]
                }
                return ChatTurn(role:turn.role,content:normalized)
            }
        }
        return try provider.api.body(model: selectedModel ?? provider.model, turns: messages, assistant: assistant, tools: tools, reasoning: reasoning, search: search, custom: custom)
    }

    func makeRequest(
        provider: ProviderRecord,
        turns: [ChatTurn],
        assistant: AssistantRecord? = nil,
        additionalSystemContext: String? = nil,
        tools: [AgentToolDefinition] = [],
        selectedModel: String? = nil,
        reasoning: String? = nil,
        search: Bool = false
    ) throws -> URLRequest {
        let provider = try AppDatabase.shared.provider(id: provider.id) ?? provider
        var configurations = [try AppDatabase.shared.requestConfiguration(providerID: provider.id)].compactMap { $0 }
        if let assistant, assistant.providerID == provider.id, let extra = try AppDatabase.shared.requestConfiguration(providerID:assistant.requestKey) {
            configurations.append(extra)
        }
        let endpoint = try provider.api.endpoint(provider.baseURL, model: selectedModel ?? provider.model,stream:assistant?.streamOutput ?? true)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = provider.baseURL.contains(".invalid") ? 18 : 120
        if let ua = UserDefaults.standard.string(forKey: "network.agent"), !ua.isEmpty {
            request.setValue(ua, forHTTPHeaderField: "User-Agent")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(assistant?.streamOutput == false ? "application/json":"text/event-stream", forHTTPHeaderField: "Accept")
        var custom: JSONObject = [:]
        for config in configurations {
            let headers = try JSONSerialization.jsonObject(with:Data(config.headersJSON.utf8)) as? [String:String] ?? [:]
            for (name, value) in headers { request.setValue(value, forHTTPHeaderField:name) }
            let params = try JSONSerialization.jsonObject(with:Data(config.bodyJSON.utf8)) as? JSONObject ?? [:]
            custom.merge(params) { _, new in new }
        }
        provider.api.authenticate(&request, key: try KeychainStore().value(for: "provider.\(provider.id).api_key"))
        let body = try requestBody(provider: provider, turns: turns, assistant: assistant, additionalSystemContext: additionalSystemContext,
                                   tools: tools, selectedModel: selectedModel, reasoning: reasoning, search: search, custom: custom)
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    func stream(
        provider: ProviderRecord,
        turns: [ChatTurn],
        assistant: AssistantRecord? = nil,
        additionalSystemContext: String? = nil,
        tools: [AgentToolDefinition] = [],
        selectedModel: String? = nil,
        reasoning: String? = nil,
        search: Bool = false,
        onReasoning: ((String) -> Void)? = nil,
        onDelta: (String) -> Void
    ) async throws -> ChatCompletionResult {
        let provider = try AppDatabase.shared.provider(id: provider.id) ?? provider
        let request = try makeRequest(provider: provider, turns: turns, assistant: assistant, additionalSystemContext: additionalSystemContext, tools: tools, selectedModel: selectedModel, reasoning: reasoning, search: search)
        let started = Date()
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClientError.invalidStream }
        RequestLog.record(model: selectedModel ?? provider.model, status: http.statusCode, duration: Date().timeIntervalSince(started))
        guard (200..<300).contains(http.statusCode) else {
            var detail = ""
            for try await line in bytes.lines.prefix(20) {
                detail += line + "\n"
            }
            throw ClientError.httpStatus(http.statusCode, String(detail.prefix(500)))
        }

        var stream = CompletionStream(provider.api)
        // Several gateways ignore the requested stream mode and return a full JSON envelope.
        if http.mimeType == "application/json" || (assistant?.streamOutput == false && http.mimeType != "text/event-stream") {
            var data = Data()
            for try await byte in bytes {
                guard data.count < 32 * 1024 * 1024 else { throw ClientError.invalidStream }
                data.append(byte)
            }
            try Task.checkCancellation()
            guard let object = try JSONSerialization.jsonObject(with:data) as? JSONObject else { throw ClientError.invalidStream }
            try stream.receive(object,onReasoning:onReasoning,onText:onDelta)
            return try stream.finish()
        }
        for try await line in bytes.lines {
            try Task.checkCancellation()
            let payload: String
            if line.hasPrefix("data:") { payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces) }
            else if line.hasPrefix("{") { payload = line }
            else { continue }
            if payload == "[DONE]" { break }
            if payload.isEmpty { continue }
            guard let object = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? JSONObject else { throw ClientError.invalidStream }
            try stream.receive(object, onReasoning: onReasoning, onText: onDelta)
        }
        try Task.checkCancellation()
        return try stream.finish()
    }
}

enum ImageGenerationError: LocalizedError {
    case invalidEndpoint, httpStatus(Int, String), emptyResponse
    var errorDescription: String? {
        switch self {
        case .invalidEndpoint: return "Provider 图片生成地址无效。"
        case let .httpStatus(code, detail): return "图片生成服务返回 HTTP \(code)：\(detail)"
        case .emptyResponse: return "图片生成服务没有返回可用图片。"
        }
    }
}

struct OpenAICompatibleImageGenerator {
    func generate(
        prompt: String,
        model: String,
        provider: ProviderRecord,
        count: Int = 1,
        size: String = "1024x1024",
        quality: String = "standard",
        style: String = "",
        references: [Data] = []
    ) async throws -> [UIImage] {
        guard let base = URL(string: provider.baseURL), var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw ImageGenerationError.invalidEndpoint }
        let path = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        parts.path = "/" + (path.isEmpty ? "" : path + "/") + (references.isEmpty ? "images/generations" : "images/edits")
        guard let endpoint = parts.url else { throw ImageGenerationError.invalidEndpoint }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let key = try KeychainStore().value(for: "provider.\(provider.id).api_key"), !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        if let config = try AppDatabase.shared.requestConfiguration(providerID: provider.id),
           let data = config.headersJSON.data(using: .utf8),
           let headers = try JSONSerialization.jsonObject(with: data) as? [String: String] {
            headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        }
        var body: [String: Any] = [
            "model": model,
            "prompt": prompt,
            "n": min(max(count, 1), 4),
            "size": size
        ]
        if !quality.isEmpty { body["quality"] = quality }
        if !style.isEmpty { body["style"] = style }
        if !model.lowercased().contains("gpt-image") && references.isEmpty { body["response_format"] = "b64_json" }
        if let config = try AppDatabase.shared.requestConfiguration(providerID: provider.id),
           let data = config.bodyJSON.data(using: .utf8),
           let custom = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
            body.merge(custom) { _, new in new }
        }
        body["model"] = model
        body["prompt"] = prompt
        if references.isEmpty { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        else {
            let boundary = "Boundary-" + UUID().uuidString
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField:"Content-Type")
            var data = Data()
            func write(_ text:String) { data.append(contentsOf:text.utf8) }
            for (key,value) in body where key.range(of:#"^[\w.-]+$"#,options:.regularExpression) != nil {
                let content = try (value as? String) ?? String(decoding:JSONSerialization.data(withJSONObject:value,options:.fragmentsAllowed),as:UTF8.self)
                write("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(content)\r\n")
            }
            for (index,image) in references.enumerated() {
                let field = references.count == 1 ? "image" : "image[]"
                write("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"; filename=\"image-\(index).jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
                data.append(image)
                write("\r\n")
            }
            write("--\(boundary)--\r\n")
            request.httpBody = data
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ImageGenerationError.emptyResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = String(decoding: data.prefix(500), as: UTF8.self)
            throw ImageGenerationError.httpStatus(http.statusCode, detail)
        }
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let entries = object?["data"] as? [[String: Any]] ?? []
        var images: [UIImage] = []
        for entry in entries {
            if let encoded = entry["b64_json"] as? String, let imageData = Data(base64Encoded: encoded), let image = UIImage(data: imageData) {
                images.append(image)
            } else if let rawURL = entry["url"] as? String, let url = URL(string: rawURL) {
                let (imageData, _) = try await URLSession.shared.data(from: url)
                if let image = UIImage(data: imageData) { images.append(image) }
            }
        }
        guard !images.isEmpty else { throw ImageGenerationError.emptyResponse }
        return images
    }
}

#if DEBUG
// Used only by launches with the UI test flag. No outbound connection is made.
private final class ChatFixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "example.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let success = ProcessInfo.processInfo.arguments.contains("--sample-stream")
        let type = success ? "text/event-stream" : "application/json"
        guard let response = HTTPURLResponse(url:url,statusCode:success ? 200:503,httpVersion:"HTTP/1.1",headerFields:["Content-Type":type]) else { return }
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        let payload = success ? """
        data: {"model":"ui-test-model","choices":[{"delta":{"reasoning_content":"本地模拟过程"}}]}

        data: {"choices":[{"delta":{"content":"收到"}}]}

        data: {"choices":[{"delta":{"content":"消息"}}],"usage":{"total_tokens":16}}

        data: [DONE]

        """ : #"{"error":"offline test"}"#
        client?.urlProtocol(self,didLoad:Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
#endif
