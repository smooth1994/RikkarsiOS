import Foundation
import UIKit
import SnapKit

nonisolated struct SignedThinking: Codable {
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

nonisolated struct OpenAIToolCall: Codable, Equatable {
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

nonisolated struct StoredAgentToolCallsPayload: Codable {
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

nonisolated struct StoredToolResultPayload: Codable {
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

extension ProviderRecord {
    var astraVideo: Bool { api == .openAI && model.lowercased() == "gpt-6.3-astra" }
}

struct InlineMedia: Codable, Sendable {
    nonisolated static func shortMovie(_ url: URL) -> InlineMedia? {
        let formats = ["mp4":"video/mp4", "mov":"video/quicktime", "m4v":"video/x-m4v"]
        guard url.isFileURL, let mime = formats[url.pathExtension.lowercased()],
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              (1...14_000_000).contains(size), let bytes = try? Data(contentsOf: url), bytes.count == size else { return nil }
        return InlineMedia(name: url.lastPathComponent, mime: mime, data: bytes)
    }
    let name: String
    let mime: String
    let data: Data
}

nonisolated struct StoredChatPayload: Codable {
    let format: String
    let text: String
    let imageJPEGBase64: [String]
    var media: [InlineMedia]?
    var studioFiles: [String]?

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
            case let .httpStatus(403, detail) where detail.contains("API_KEY_CAPABILITY_NOT_ENABLED"):
                return "当前 Key 不支持聊天接口。使用生图专用 Key 时，请切换到对应的图像模型或打开「图像创作」。"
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
        let payload = StoredChatPayload.decode(message.content)
        if message.role == "assistant", let payload, !payload.imageJPEGBase64.isEmpty {
            return ChatTurn(role: "assistant", content: payload.text, sentAt: message.createdAt)
        }
        return ChatTurn(role: message.role, content: payload?.requestContent ?? message.content, sentAt: message.createdAt)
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

    // 仅上传本轮视频，历史消息保留文本。文件和分析请求使用同一个提供商。
    static func movieBody(model: String, turns: [ChatTurn], fileID: String) -> JSONObject {
        var input: [JSONObject] = []
        for (index, turn) in turns.enumerated() where ["system", "user", "assistant"].contains(turn.role) {
            let parts = turn.content as? [JSONObject] ?? []
            let text = turn.content as? String ?? parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
            if index == turns.count - 1 {
                var content: [JSONObject] = [["type":"input_video_reference", "execution":"server", "file_id":fileID],
                  ["type":"input_text", "text":text.isEmpty ? "请描述视频内容。" : text]]
                for part in parts {
                    if let image = part["image_url"] as? JSONObject, let url = image["url"] as? String {
                        content.append(["type":"input_image", "image_url":url])
                    }
                }
                input.append(["role":"user", "content":content])
            } else if !text.isEmpty { input.append(["role":turn.role, "content":text]) }
        }
        return ["model":model, "input":input, "store":false, "stream":false,
                "tools":[["type":"video_read", "execution":"server"]]]
    }

    private func analyzeMovie(_ provider: ProviderRecord, _ turns: [ChatTurn], _ parts: [JSONObject]) async throws -> ChatCompletionResult {
        guard let root = URL(string: provider.baseURL), root.scheme?.lowercased() == "https", root.host != nil,
              root.user == nil, root.password == nil, root.query == nil, root.fragment == nil else { throw ClientError.invalidURL }
        let media = parts.compactMap { $0["inlineData"] as? JSONObject }
        let types = ["video/mp4":"mp4", "video/quicktime":"mov", "video/x-m4v":"m4v"]
        guard media.count == 1, let mime = media.first?["mimeType"] as? String, let ext = types[mime],
              let encoded = media.first?["data"] as? String, let bytes = Data(base64Encoded: encoded),
              (1...14_000_000).contains(bytes.count) else { throw ClientError.service("请选择一个不超过 14 MB 的视频。") }
        let key = try KeychainStore().value(for: "provider.\(provider.id).api_key")
        let guardDelegate = ProviderRedirectGuard()
        func post(_ path: String, _ type: String, _ body: Data) async throws -> JSONObject {
            try Task.checkCancellation()
            var request = URLRequest(url: root.appendingPathComponent(path), timeoutInterval: 300)
            request.httpMethod = "POST"
            request.httpShouldHandleCookies = false
            request.setValue(type, forHTTPHeaderField: "Content-Type")
            provider.api.authenticate(&request, key: key)
            request.httpBody = body
            let (data, response) = try await session.data(for: request, delegate: guardDelegate)
            guard let http = response as? HTTPURLResponse else { throw ClientError.invalidStream }
            guard (200..<300).contains(http.statusCode) else {
                throw ClientError.httpStatus(http.statusCode, "请确认提供商支持 /\(path) 和视频理解权限。")
            }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? JSONObject else { throw ClientError.invalidStream }
            return json
        }
        let boundary = UUID().uuidString
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"purpose\"\r\n\r\nuser_data\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"video.\(ext)\"\r\nContent-Type: \(mime)\r\n\r\n".utf8)
        body.append(bytes)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let upload = try await post("files", "multipart/form-data; boundary=\(boundary)", body)
        guard let id = upload["id"] as? String, !id.isEmpty else { throw ClientError.service("视频上传未返回文件 ID。") }
        let payload = Self.movieBody(model: provider.model, turns: turns, fileID: id)
        let response = try await post("responses", "application/json", JSONSerialization.data(withJSONObject: payload))
        let output = response["output"] as? [JSONObject] ?? []
        let text = output.flatMap { $0["content"] as? [JSONObject] ?? [] }.compactMap { $0["text"] as? String }.joined(separator: "\n")
        guard !text.isEmpty else { throw ClientError.service("视频分析未返回文字，请确认中转平台支持 video_read。") }
        return ChatCompletionResult(model: provider.model, text: text, toolCalls: [])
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
        allowVideoUpload: Bool = false,
        onReasoning: ((String) -> Void)? = nil,
        onDelta: (String) -> Void
    ) async throws -> ChatCompletionResult {
        let provider = try AppDatabase.shared.provider(id: provider.id) ?? provider
        var active = provider
        active.model = selectedModel ?? provider.model
        if allowVideoUpload, active.astraVideo, let last = turns.last, last.role == "user",
           let parts = last.content as? [JSONObject], parts.contains(where: { $0["inlineData"] != nil }) {
            let context = requestTurns(turns, assistant: assistant, additionalSystemContext: additionalSystemContext)
                .map(PromptVariables(provider: active, assistant: assistant).apply)
            let result = try await analyzeMovie(active, context, parts)
            onDelta(result.text)
            return result
        }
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

#if DEBUG
// Used only by launches with the UI test flag. No outbound connection is made.
final class ChatFixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "example.invalid" || request.url?.host == "api.shenwenai.com"
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        if url.path == "/v1/models" {
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"data":[{"id":"gpt-image-2"},{"id":"gpt-image-2.6-flare"}]}"#.utf8))
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        if url.path == "/v1/images/generations" || url.path == "/v1/images/edits" {
            let image = UIImage(named: url.host == "api.shenwenai.com" ? "StudioMoon" : "StudioIdea1")?.jpegData(compressionQuality: 0.85)?.base64EncodedString() ?? ""
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"data":[{"b64_json":"\#(image)"}]}"#.utf8))
            client?.urlProtocolDidFinishLoading(self)
            return
        }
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
