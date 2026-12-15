import Foundation

struct ChatTurn: Encodable {
    let role: String
    let content: String
}

struct OpenAICompatibleClient {
    enum ClientError: LocalizedError {
        case invalidURL
        case httpStatus(Int, String)
        case invalidStream

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Provider 地址无效。"
            case let .httpStatus(code, detail): return "服务返回 HTTP \(code)：\(detail)"
            case .invalidStream: return "服务响应中没有可识别的文本内容。"
            }
        }
    }

    func stream(
        provider: ProviderRecord,
        turns: [ChatTurn],
        onDelta: (String) -> Void
    ) async throws {
        guard let baseURL = URL(string: provider.baseURL),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw ClientError.invalidURL
        }
        let basePath = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = "/" + (basePath.isEmpty ? "" : basePath + "/") + "chat/completions"
        guard let endpoint = components.url else { throw ClientError.invalidURL }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let configuration = try AppDatabase.shared.requestConfiguration(providerID: provider.id),
           let data = configuration.headersJSON.data(using: .utf8),
           let headers = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (name, value) in headers {
                guard let stringValue = value as? String else { continue }
                request.setValue(stringValue, forHTTPHeaderField: name)
            }
        }
        if let key = try KeychainStore().value(for: "provider.\(provider.id).api_key"), !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        var body: [String: Any] = [
            "model": provider.model,
            "stream": true,
            "messages": turns.map { ["role": $0.role, "content": $0.content] }
        ]
        if let configuration = try AppDatabase.shared.requestConfiguration(providerID: provider.id),
           let data = configuration.bodyJSON.data(using: .utf8),
           let customBody = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
            body.merge(customBody) { _, customValue in customValue }
        }
        body["stream"] = true
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClientError.invalidStream }
        guard (200..<300).contains(http.statusCode) else {
            var detail = ""
            for try await line in bytes.lines.prefix(20) {
                detail += line + "\n"
            }
            throw ClientError.httpStatus(http.statusCode, String(detail.prefix(500)))
        }

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = object["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any],
                  let content = delta["content"] as? String else { continue }
            onDelta(content)
        }
    }
}
