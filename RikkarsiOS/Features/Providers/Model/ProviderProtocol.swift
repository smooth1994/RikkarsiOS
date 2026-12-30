import Foundation

typealias JSONObject = [String: Any]

// 预设只提供初始值，保存仍使用原有协议、名称和根地址。
struct ProviderPreset {
  let name: String
  let root: String
  let api: ProviderProtocol

  static let options: [Self] = [
    .init(name: "OpenAI", root: "https://api.openai.com/v1", api: .openAI),
    .init(name: "神稳 AI", root: "https://api.shenwenai.com/v1", api: .openAI),
    .init(name: "Claude", root: "https://api.anthropic.com/v1", api: .claude),
    .init(name: "Google Gemini", root: "https://generativelanguage.googleapis.com/v1beta", api: .google),
    .init(name: "DeepSeek", root: "https://api.deepseek.com", api: .openAI),
    .init(name: "通义千问（北京）", root: "https://dashscope.aliyuncs.com/compatible-mode/v1", api: .openAI),
    .init(name: "智谱 AI", root: "https://open.bigmodel.cn/api/paas/v4", api: .openAI),
    .init(name: "月之暗面", root: "https://api.moonshot.cn/v1", api: .openAI),
    .init(name: "硅基流动", root: "https://api.siliconflow.cn/v1", api: .openAI),
    .init(name: "xAI · Grok", root: "https://api.x.ai/v1", api: .openAI),
    .init(name: "火山方舟", root: "https://ark.cn-beijing.volces.com/api/v3", api: .openAI),
    .init(name: "OpenRouter", root: "https://openrouter.ai/api/v1", api: .openAI)
  ]
}

nonisolated struct ProviderFormError: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

@MainActor enum ProviderCheck {
  static func headers(_ rows: [(String, String)]) throws -> [String: String] {
    var fields = [String: String]()
    var seen = Set<String>()
    for (raw, value) in rows {
      let name = raw.trimmingCharacters(in: .whitespaces)
      if name.isEmpty && value.isEmpty { continue }
      guard name.range(of: #"\A[!#$%&'*+.^_`|~0-9A-Za-z-]+\z"#, options: .regularExpression) != nil,
            value.rangeOfCharacter(from: .controlCharacters) == nil else {
        throw ProviderFormError("检查请求头名称和内容，不能包含换行符。")
      }
      guard seen.insert(name.lowercased()).inserted else { throw ProviderFormError("请求头名称重复，请合并后再试。") }
      fields[name] = value
    }
    return fields
  }

  static func request(api: ProviderProtocol, root: String, key: String, headers: [String: String], model: String?, extra: JSONObject) throws -> URLRequest {
    let url = try api.endpoint(root, model: model, stream: false)
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if let model {
      request.httpMethod = "POST"
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      var body = try api.body(model: model, turns: [ChatTurn(role: "user", content: "只回复 OK")], assistant: nil, tools: [], reasoning: nil, search: false, custom: extra)
      if api != .google { body["stream"] = false }
      if api == .claude && extra["max_tokens"] == nil && extra["thinking"] == nil { body["max_tokens"] = 32 }
      request.httpBody = try JSONSerialization.data(withJSONObject: body)
    }
    for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
    api.authenticate(&request, key: key)
    return request
  }

  static func validate(_ data: Data, status: Int, api: ProviderProtocol, catalog: Bool) throws -> [String] {
    switch status {
    case 401, 403: throw ProviderFormError("认证失败，请检查 API Key、所属区域和模型权限。")
    case 404: throw ProviderFormError("找不到接口，请核对根地址、协议和模型 ID。")
    case 429: throw ProviderFormError("请求过于频繁或额度不足，请检查用量。")
    case 200..<300: break
    default: throw ProviderFormError("请求失败（HTTP \(status)），请检查地址、模型及附加参数。")
    }
    guard let json = try? JSONSerialization.jsonObject(with: data) as? JSONObject, json["error"] == nil else {
      throw ProviderFormError("服务返回异常，检查地址与协议是否匹配。")
    }
    if catalog {
      let models = api.models(json)
      guard !models.isEmpty else { throw ProviderTransferError.noModels }
      return models
    }
    let field = api == .openAI ? "choices" : api == .claude ? "content" : "candidates"
    guard let first = (json[field] as? [JSONObject])?.first,
          api == .openAI ? first["message"] is JSONObject : api == .google ? first["content"] is JSONObject : first["type"] is String
    else { throw ProviderFormError("未收到有效模型回复，请检查模型及协议。") }
    return []
  }
}

extension ProviderRecord {
  var api: ProviderProtocol { ProviderProtocol(rawValue: apiType ?? "") ?? .openAI }
}

nonisolated enum ProviderProtocol: String, CaseIterable {
  case openAI, claude, google

  var title: String {
    switch self {
    case .openAI: return "OpenAI"
    case .claude: return "Claude"
    case .google: return "Google"
    }
  }

  func endpoint(_ base: String, model: String? = nil, stream: Bool = true) throws -> URL {
    guard var parts = URLComponents(string: base), parts.host != nil,
      ["https", "http"].contains(parts.scheme?.lowercased() ?? "")
    else { throw OpenAICompatibleClient.ClientError.invalidURL }
    var root = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    var path = "models"
    if self == .openAI, root.isEmpty, parts.host?.lowercased() == "api.shenwenai.com" {
      root = "v1"
    }
    if let model {
      switch self {
      case .openAI: path = "chat/completions"
      case .claude: path = "messages"
      case .google:
        let id = model.hasPrefix("models/") ? String(model.dropFirst(7)) : model
        guard !id.isEmpty, !id.contains("/") else {
          throw OpenAICompatibleClient.ClientError.invalidURL
        }
        path = "models/" + id + (stream ? ":streamGenerateContent" : ":generateContent")
        var items = (parts.queryItems ?? []).filter { $0.name != "alt" }
        if stream { items.append(URLQueryItem(name: "alt", value: "sse")) }
        parts.queryItems = items.isEmpty ? nil : items
      }
    }
    parts.path = "/" + (root.isEmpty ? "" : root + "/") + path
    guard let url = parts.url else { throw OpenAICompatibleClient.ClientError.invalidURL }
    return url
  }

  func authenticate(_ request: inout URLRequest, key: String?) {
    if self == .claude { request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version") }
    guard let key, !key.isEmpty else { return }
    switch self {
    case .openAI: request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
    case .claude: request.setValue(key, forHTTPHeaderField: "x-api-key")
    case .google: request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
    }
  }

  func models(_ response: JSONObject) -> [String] {
    let rows = response[self == .google ? "models" : "data"] as? [JSONObject] ?? []
    let values = rows.compactMap { row -> String? in
      guard let id = row[self == .google ? "name" : "id"] as? String, !id.isEmpty else {
        return nil
      }
      return self == .google && id.hasPrefix("models/") ? String(id.dropFirst(7)) : id
    }
    return Set(values).sorted()
  }

  @MainActor func body(
    model: String, turns: [ChatTurn], assistant: AssistantRecord?, tools: [AgentToolDefinition],
    reasoning: String?, search: Bool, custom: JSONObject
  ) throws -> JSONObject {
    var body = custom
    if self == .openAI {
      body["model"] = model
      body["stream"] = assistant?.streamOutput ?? true
      if let limit = assistant?.maxTokens { body["max_tokens"] = limit }
      body["messages"] = turns.map(\.requestObject)
      if !tools.isEmpty {
        body["tools"] = tools.map(\.requestObject)
        body["tool_choice"] = "auto"
      }
      if let temperature = assistant?.temperature { body["temperature"] = temperature }
      if let topP = assistant?.topP { body["top_p"] = topP }
      if let reasoning { body["reasoning_effort"] = reasoning }
      if search { body["web_search_options"] = JSONObject() }
      return body
    }
    let system = turns.filter { $0.role == "system" }.compactMap { $0.content as? String }.joined(
      separator: "\n\n")
    var messages: [JSONObject] = []
    let field = self == .google ? "parts" : "content"
    for turn in turns where turn.role != "system" {
      let role = turn.role == "assistant" ? (self == .google ? "model" : "assistant") : "user"
      let parts = try blocks(turn)
      if parts.isEmpty { continue }
      if messages.last?["role"] as? String == role,
        let previous = messages.last?[field] as? [JSONObject]
      {
        messages[messages.count - 1][field] = previous + parts
      } else {
        messages.append(["role": role, field: parts])
      }
    }
    if self == .claude {
      body["model"] = model
      body["stream"] = assistant?.streamOutput ?? true
      if let limit = assistant?.maxTokens { body["max_tokens"] = limit }
      body["messages"] = messages
      if !system.isEmpty { body["system"] = system }
      if body["max_tokens"] == nil { body["max_tokens"] = 8192 }
      if let reasoning {
        let budget = ["low": 1024, "medium": 2048, "high": 4096][reasoning] ?? 1024
        body["thinking"] = ["type": "enabled", "budget_tokens": budget]
        body["max_tokens"] = max((body["max_tokens"] as? Int ?? 8192), budget + 1)
      } else {
        if let temperature = assistant?.temperature { body["temperature"] = min(1, temperature) }
        if let topP = assistant?.topP { body["top_p"] = topP }
      }
      var functions = tools.map {
        ["name": $0.name, "description": $0.description, "input_schema": $0.parameters]
          as JSONObject
      }
      if search { functions.append(["type": "web_search_20250305", "name": "web_search"]) }
      if !functions.isEmpty { body["tools"] = functions }
    } else {
      body.removeValue(forKey: "model")
      body.removeValue(forKey: "stream")
      body["contents"] = messages
      if !system.isEmpty { body["systemInstruction"] = ["parts": [["text": system]]] }
      var generation = body["generationConfig"] as? JSONObject ?? [:]
      if let limit = assistant?.maxTokens { generation["maxOutputTokens"] = limit }
      if let temperature = assistant?.temperature { generation["temperature"] = temperature }
      if let topP = assistant?.topP { generation["topP"] = topP }
      if let reasoning {
        generation["thinkingConfig"] = [
          "thinkingBudget": ["low": 1024, "medium": 4096, "high": 8192][reasoning] ?? 1024,
          "includeThoughts": true,
        ]
      }
      if !generation.isEmpty { body["generationConfig"] = generation }
      if search {
        body["tools"] = [["googleSearch": JSONObject()]]
      } else if !tools.isEmpty {
        let declarations = tools.map { tool -> JSONObject in
          var schema = tool.parameters
          schema.removeValue(forKey: "additionalProperties")
          return ["name": tool.name, "description": tool.description, "parameters": schema]
        }
        body["tools"] = [["functionDeclarations": declarations]]
      }
    }
    return body
  }

  @MainActor private func blocks(_ turn: ChatTurn) throws -> [JSONObject] {
    if turn.role == "tool" {
      let result = turn.content as? String ?? ""
      if self == .claude {
        return [["type": "tool_result", "tool_use_id": turn.toolCallID ?? "", "content": result]]
      }
      return [["functionResponse": ["name": turn.name ?? "", "response": ["result": result]]]]
    }
    var parts: [JSONObject] = []
    func appendText(_ value: String) {
      if !value.isEmpty {
        parts.append(self == .google ? ["text": value] : ["type": "text", "text": value])
      }
    }
    if self == .claude, turn.role == "assistant" {
      for block in turn.signedThinking ?? [] {
        if let redacted = block.redacted {
          parts.append(["type": "redacted_thinking", "data": redacted])
        } else if !block.signature.isEmpty {
          parts.append(["type": "thinking", "thinking": block.text, "signature": block.signature])
        }
      }
    }
    if let text = turn.content as? String { appendText(text) }
    for part in turn.content as? [JSONObject] ?? [] {
      if let text = part["text"] as? String { appendText(text) }
      if let url = (part["image_url"] as? JSONObject)?["url"] as? String,
        let comma = url.firstIndex(of: ",")
      {
        let data = String(url[url.index(after: comma)...])
        let mime = String(url.dropFirst(5).prefix(while: { $0 != ";" }))
        if self == .google {
          parts.append(["inlineData": ["mimeType": mime, "data": data]])
        } else {
          parts.append([
            "type": "image", "source": ["type": "base64", "media_type": mime, "data": data],
          ])
        }
      }
      if let media = part["inlineData"] as? JSONObject, self == .google {
        parts.append(["inlineData": media])
      }
    }
    for call in turn.toolCalls ?? [] {
      let args = try JSONSerialization.jsonObject(with: Data(call.function.arguments.utf8))
      if self == .claude {
        parts.append(["type": "tool_use", "id": call.id, "name": call.function.name, "input": args])
      } else {
        var part: JSONObject = ["functionCall": ["name": call.function.name, "args": args]]
        if let signature = call.thoughtSignature { part["thoughtSignature"] = signature }
        parts.append(part)
      }
    }
    return parts
  }
}

// Assemble complete tool arguments before handing a call to the local runtime.
struct CompletionStream {
  let api: ProviderProtocol
  private(set) var text = ""
  private(set) var reasoning = ""
  private var model: String?
  private var tokens: Int?
  private var inputTokens = 0
  private var thinkingByIndex = [Int: SignedThinking]()
  private var calls: [Int: OpenAIToolCall] = [:]

  init(_ api: ProviderProtocol) { self.api = api }

  mutating func receive(
    _ obj: JSONObject, onReasoning: ((String) -> Void)?, onText: (String) -> Void
  ) throws {
    if let error = obj["error"] as? JSONObject {
      throw OpenAICompatibleClient.ClientError.service(error["message"] as? String ?? "模型请求失败")
    }
    var content = ""
    var thinking = ""
    switch api {
    case .openAI:
      if let name = obj["model"] as? String { model = name }
      if let count = (obj["usage"] as? JSONObject)?["total_tokens"] as? Int { tokens = count }
      let first = (obj["choices"] as? [JSONObject])?.first
      guard let delta = (first?["delta"] ?? first?["message"]) as? JSONObject else { return }
      content = delta["content"] as? String ?? ""
      thinking = (delta["reasoning_content"] ?? delta["reasoning"]) as? String ?? ""
      for (idx, part) in (delta["tool_calls"] as? [JSONObject] ?? []).enumerated() {
        let index = part["index"] as? Int ?? idx
        var call =
          calls[index]
          ?? OpenAIToolCall(id: UUID().uuidString, function: .init(name: "", arguments: ""))
        if let id = part["id"] as? String, !id.isEmpty { call.id = id }
        if let fn = part["function"] as? JSONObject {
          call.function.name += fn["name"] as? String ?? ""
          call.function.arguments += fn["arguments"] as? String ?? ""
        }
        calls[index] = call
      }
    case .claude:
      let index = obj["index"] as? Int ?? 0
      switch obj["type"] as? String {
      case "message":
        model = obj["model"] as? String
        let usage = obj["usage"] as? JSONObject
        if let output = usage?["output_tokens"] as? Int {
          tokens = output + (usage?["input_tokens"] as? Int ?? 0)
        }
        for (i, block) in (obj["content"] as? [JSONObject] ?? []).enumerated() {
          try receive(
            ["type": "content_block_start", "index": i, "content_block": block],
            onReasoning: onReasoning, onText: onText)
        }
      case "message_start":
        let message = obj["message"] as? JSONObject
        model = message?["model"] as? String
        inputTokens = (message?["usage"] as? JSONObject)?["input_tokens"] as? Int ?? 0
      case "content_block_start":
        guard let block = obj["content_block"] as? JSONObject else { return }
        if block["type"] as? String == "tool_use", let name = block["name"] as? String {
          let input = block["input"] as? JSONObject ?? [:]
          let args =
            input.isEmpty
            ? ""
            : String(decoding: try JSONSerialization.data(withJSONObject: input), as: UTF8.self)
          calls[index] = OpenAIToolCall(
            id: block["id"] as? String ?? UUID().uuidString,
            function: .init(name: name, arguments: args))
        }
        content = block["text"] as? String ?? ""
        thinking = block["thinking"] as? String ?? ""
        if block["type"] as? String == "thinking" {
          thinkingByIndex[index] = SignedThinking(
            text: thinking, signature: block["signature"] as? String ?? "")
        } else if block["type"] as? String == "redacted_thinking",
          let data = block["data"] as? String
        {
          thinkingByIndex[index] = SignedThinking(redacted: data)
        }
      case "content_block_delta":
        let delta = obj["delta"] as? JSONObject
        content = delta?["text"] as? String ?? ""
        thinking = delta?["thinking"] as? String ?? ""
        if !thinking.isEmpty { thinkingByIndex[index, default: SignedThinking()].text += thinking }
        if let part = delta?["signature"] as? String {
          thinkingByIndex[index, default: SignedThinking()].signature += part
        }
        if let chunk = delta?["partial_json"] as? String {
          calls[index]?.function.arguments += chunk
        }
      case "message_delta":
        if let count = (obj["usage"] as? JSONObject)?["output_tokens"] as? Int {
          tokens = inputTokens + count
        }
      default: break
      }
    case .google:
      if let name = obj["modelVersion"] as? String { model = name }
      if let count = (obj["usageMetadata"] as? JSONObject)?["totalTokenCount"] as? Int {
        tokens = count
      }
      let candidate = (obj["candidates"] as? [JSONObject])?.first
      let data = candidate?["content"] as? JSONObject
      for part in data?["parts"] as? [JSONObject] ?? [] {
        if let value = part["text"] as? String {
          if part["thought"] as? Bool == true { thinking += value } else { content += value }
        }
        if let fn = part["functionCall"] as? JSONObject, let name = fn["name"] as? String {
          let args = try JSONSerialization.data(withJSONObject: fn["args"] as? JSONObject ?? [:])
          calls[calls.count] = OpenAIToolCall(
            id: fn["id"] as? String ?? UUID().uuidString,
            function: .init(name: name, arguments: String(decoding: args, as: UTF8.self)),
            thoughtSignature: part["thoughtSignature"] as? String)
        }
      }
    }
    if !thinking.isEmpty {
      reasoning += thinking
      onReasoning?(thinking)
    }
    if !content.isEmpty {
      text += content
      onText(content)
    }
  }

  func finish() throws -> ChatCompletionResult {
    let complete = try calls.keys.sorted().compactMap { index -> OpenAIToolCall? in
      guard var call = calls[index], !call.function.name.isEmpty else { return nil }
      if call.function.arguments.isEmpty { call.function.arguments = "{}" }
      guard
        (try? JSONSerialization.jsonObject(with: Data(call.function.arguments.utf8))) is JSONObject
      else {
        throw OpenAICompatibleClient.ClientError.invalidStream
      }
      return call
    }
    guard !text.isEmpty || !complete.isEmpty else {
      throw OpenAICompatibleClient.ClientError.invalidStream
    }
    let blocks = thinkingByIndex.keys.sorted().compactMap { thinkingByIndex[$0] }.filter {
      !$0.signature.isEmpty || $0.redacted != nil
    }
    return ChatCompletionResult(
      reasoning: reasoning, model: model, tokens: tokens, text: text, toolCalls: complete,
      signedThinking: blocks.isEmpty ? nil : blocks)
  }
}
