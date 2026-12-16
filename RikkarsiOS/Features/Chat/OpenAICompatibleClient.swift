import Foundation
import UIKit
import SnapKit

struct ChatTurn {
    let role: String
    let content: Any
    var name: String? = nil
    var toolCallID: String? = nil
    var toolCalls: [OpenAIToolCall]? = nil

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
    let text: String
    let toolCalls: [OpenAIToolCall]
}

struct StoredChatPayload: Codable {
    let format: String
    let text: String
    let imageJPEGBase64: [String]

    static func decode(_ value: String) -> StoredChatPayload? {
        guard let data = value.data(using: .utf8), let payload = try? JSONDecoder().decode(StoredChatPayload.self, from: data), payload.format == "rikkars-chat-v1" else { return nil }
        return payload
    }

    var requestContent: Any {
        var parts: [[String: Any]] = []
        if !text.isEmpty { parts.append(["type": "text", "text": text]) }
        imageJPEGBase64.forEach { image in parts.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(image)"]]) }
        return parts
    }
}

@MainActor
struct OpenAICompatibleClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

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
            result = system + Array(dialogue.suffix(limit))
        }
        return result
    }

    static func storedTurn(_ message: MessageRecord) -> ChatTurn {
        if let result = StoredToolResultPayload.decode(message.content) {
            return ChatTurn(role: "tool", content: result.result, name: result.name, toolCallID: result.toolCallID)
        }
        if let calls = StoredAgentToolCallsPayload.decode(message.content) {
            return ChatTurn(role: "assistant", content: calls.text.isEmpty ? NSNull() : calls.text, toolCalls: calls.toolCalls)
        }
        return ChatTurn(role: message.role, content: StoredChatPayload.decode(message.content)?.requestContent ?? message.content)
    }

    func makeRequest(
        provider: ProviderRecord,
        turns: [ChatTurn],
        assistant: AssistantRecord? = nil,
        additionalSystemContext: String? = nil,
        tools: [AgentToolDefinition] = []
    ) throws -> URLRequest {
        // A conversation can stay open while its Provider is edited in Settings.
        let provider = try AppDatabase.shared.provider(id: provider.id) ?? provider
        let configuration = try AppDatabase.shared.requestConfiguration(providerID: provider.id)
        guard let baseURL = URL(string: provider.baseURL),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw ClientError.invalidURL
        }
        let basePath = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = "/" + (basePath.isEmpty ? "" : basePath + "/") + "chat/completions"
        guard let endpoint = components.url else { throw ClientError.invalidURL }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 18
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let configuration,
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
            "messages": requestTurns(turns, assistant: assistant, additionalSystemContext: additionalSystemContext).map(\.requestObject)
        ]
        if !tools.isEmpty { body["tools"] = tools.map(\.requestObject); body["tool_choice"] = "auto" }
        if let configuration,
           let data = configuration.bodyJSON.data(using: .utf8),
           let customBody = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
            body.merge(customBody) { _, customValue in customValue }
        }
        if let temperature = assistant?.temperature { body["temperature"] = temperature }
        if let topP = assistant?.topP { body["top_p"] = topP }
        // The model selected in Settings takes precedence over custom request parameters.
        body["model"] = provider.model
        body["stream"] = true
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    func stream(
        provider: ProviderRecord,
        turns: [ChatTurn],
        assistant: AssistantRecord? = nil,
        additionalSystemContext: String? = nil,
        tools: [AgentToolDefinition] = [],
        onDelta: (String) -> Void
    ) async throws -> ChatCompletionResult {
        let request = try makeRequest(provider: provider, turns: turns, assistant: assistant, additionalSystemContext: additionalSystemContext, tools: tools)
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClientError.invalidStream }
        guard (200..<300).contains(http.statusCode) else {
            var detail = ""
            for try await line in bytes.lines.prefix(20) {
                detail += line + "\n"
            }
            throw ClientError.httpStatus(http.statusCode, String(detail.prefix(500)))
        }

        var responseText = ""
        var partialCalls: [Int: (id: String, name: String, arguments: String)] = [:]
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = object["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any] else { continue }
            if let content = delta["content"] as? String {
                responseText += content
                onDelta(content)
            }
            if let callDeltas = delta["tool_calls"] as? [[String: Any]] {
                for call in callDeltas {
                    guard let index = call["index"] as? Int else { continue }
                    var current = partialCalls[index] ?? (id: "", name: "", arguments: "")
                    if let id = call["id"] as? String, !id.isEmpty { current.id = id }
                    if let function = call["function"] as? [String: Any] {
                        if let name = function["name"] as? String { current.name += name }
                        if let arguments = function["arguments"] as? String { current.arguments += arguments }
                    }
                    partialCalls[index] = current
                }
            }
        }
        let calls = partialCalls.keys.sorted().compactMap { index -> OpenAIToolCall? in
            guard let call = partialCalls[index], !call.name.isEmpty,
                  let data = call.arguments.data(using: .utf8),
                  (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else { return nil }
            return OpenAIToolCall(id: call.id.isEmpty ? UUID().uuidString : call.id, function: .init(name: call.name, arguments: call.arguments))
        }
        guard !responseText.isEmpty || !calls.isEmpty else { throw ClientError.invalidStream }
        return ChatCompletionResult(text: responseText, toolCalls: calls)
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
        style: String = "vivid"
    ) async throws -> [UIImage] {
        guard let base = URL(string: provider.baseURL), var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw ImageGenerationError.invalidEndpoint }
        let path = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        parts.path = "/" + (path.isEmpty ? "" : path + "/") + "images/generations"
        guard let endpoint = parts.url else { throw ImageGenerationError.invalidEndpoint }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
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
            "size": size,
            "quality": quality,
            "style": style,
            "response_format": "b64_json"
        ]
        if let config = try AppDatabase.shared.requestConfiguration(providerID: provider.id),
           let data = config.bodyJSON.data(using: .utf8),
           let custom = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
            body.merge(custom) { _, new in new }
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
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

@MainActor
final class ImageGenerationViewController: UIViewController {
    private let provider: ProviderRecord
    private let modelField = UITextField()
    private let sizeField = UITextField()
    private let countField = UITextField()
    private let qualityField = UITextField()
    private let styleField = UITextField()
    private let promptView = UITextView()
    private let generateButton = UIButton(type: .system)
    private let imageView = UIImageView()
    private let activity = UIActivityIndicatorView(style: .medium)
    private var generatedImages: [UIImage] = []

    init(provider: ProviderRecord) {
        self.provider = provider
        super.init(nibName: nil, bundle: nil)
        modelField.text = provider.model
        sizeField.text = "1024x1024"
        countField.text = "1"
        qualityField.text = "standard"
        styleField.text = "vivid"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "图片生成"
        view.backgroundColor = .systemGroupedBackground
        modelField.borderStyle = .roundedRect
        modelField.placeholder = "图片模型 ID"
        modelField.autocorrectionType = .no
        modelField.autocapitalizationType = .none
        [sizeField, countField, qualityField, styleField].forEach {
            $0.borderStyle = .roundedRect
            $0.autocorrectionType = .no
            $0.autocapitalizationType = .none
        }
        sizeField.placeholder = "尺寸，例如 1024x1024"
        countField.placeholder = "生成张数（1–4）"
        countField.keyboardType = .numberPad
        qualityField.placeholder = "质量，例如 standard 或 high"
        styleField.placeholder = "风格，例如 vivid 或 natural"
        promptView.font = .preferredFont(forTextStyle: .body)
        promptView.backgroundColor = .secondarySystemGroupedBackground
        promptView.layer.cornerRadius = 12
        promptView.text = "描述你希望生成的图片"
        generateButton.setTitle("生成图片", for: .normal)
        generateButton.addTarget(self, action: #selector(generate), for: .touchUpInside)
        let historyButton = UIButton(type: .system)
        historyButton.setTitle("查看本机生成历史", for: .normal)
        historyButton.addTarget(self, action: #selector(openGallery), for: .touchUpInside)
        activity.hidesWhenStopped = true
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .secondarySystemGroupedBackground
        imageView.layer.cornerRadius = 12
        imageView.clipsToBounds = true
        let saveButton = UIButton(type: .system)
        saveButton.setTitle("分享生成结果…", for: .normal)
        saveButton.addTarget(self, action: #selector(shareImage), for: .touchUpInside)
        let favoriteButton = UIButton(type: .system)
        favoriteButton.setTitle("收藏当前结果", for: .normal)
        favoriteButton.addTarget(self, action: #selector(favoriteImages), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [
            UILabel.sectionTitle("Provider：\(provider.name)"), UILabel.sectionTitle("图片模型 ID"), modelField,
            UILabel.sectionTitle("高级参数"), sizeField, countField, qualityField, styleField,
            UILabel.sectionTitle("提示词"), promptView, generateButton, activity, imageView,
            saveButton, favoriteButton, historyButton
        ])
        stack.axis = .vertical
        stack.spacing = 12
        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.addSubview(stack)
        scroll.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
        stack.snp.makeConstraints { $0.edges.equalTo(scroll.contentLayoutGuide).inset(18); $0.width.equalTo(scroll.frameLayoutGuide).inset(18) }
        modelField.snp.makeConstraints { $0.height.equalTo(44) }
        promptView.snp.makeConstraints { $0.height.equalTo(130) }
        imageView.snp.makeConstraints { $0.height.equalTo(340) }
    }

    @objc private func generate() {
        let prompt = promptView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = modelField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let size = sizeField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "1024x1024"
        let count = min(max(Int(countField.text ?? "1") ?? 1, 1), 4)
        let qualityText = qualityField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let styleText = styleField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let quality = qualityText.isEmpty ? "standard" : qualityText
        let style = styleText.isEmpty ? "vivid" : styleText
        guard !prompt.isEmpty, !model.isEmpty, size.range(of: #"^\d{2,5}x\d{2,5}$"#, options: .regularExpression) != nil else { showError("模型 ID、提示词和形如 1024x1024 的尺寸不能为空。"); return }
        generateButton.isEnabled = false
        activity.startAnimating()
        Task {
            defer { generateButton.isEnabled = true; activity.stopAnimating() }
            do {
                let images = try await OpenAICompatibleImageGenerator().generate(prompt: prompt, model: model, provider: provider, count: count, size: size, quality: quality, style: style)
                guard let image = images.first else { throw ImageGenerationError.emptyResponse }
                let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("GeneratedImages", isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                for image in images {
                    guard let data = image.pngData() else { continue }
                    try data.write(to: directory.appendingPathComponent("\(UUID().uuidString).png"), options: .atomic)
                }
                generatedImages = images
                imageView.image = image
            } catch { showError(error.localizedDescription) }
        }
    }

    @objc private func shareImage() {
        guard !generatedImages.isEmpty else { showError("请先生成图片。"); return }
        let share = UIActivityViewController(activityItems: generatedImages, applicationActivities: nil)
        if let popover = share.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(share, animated: true)
    }

    @objc private func favoriteImages() {
        guard !generatedImages.isEmpty else { showError("请先生成图片。"); return }
        do {
            let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("GeneratedImages/Favorites", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for image in generatedImages {
                guard let data = image.pngData() else { continue }
                try data.write(to: directory.appendingPathComponent("\(UUID().uuidString).png"), options: .atomic)
            }
            showError("已收藏当前生成结果。")
        } catch { showError("收藏失败：\(error.localizedDescription)") }
    }

    @objc private func openGallery() {
        navigationController?.pushViewController(GeneratedImageGalleryViewController(), animated: true)
    }

    private func showError(_ text: String) {
        let alert = UIAlertController(title: "图片生成失败", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}

@MainActor
private final class GeneratedImageGalleryViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var files: [URL] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "生成历史"
        view.backgroundColor = .systemGroupedBackground
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 92
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "GeneratedImage")
        view.addSubview(tableView)
        tableView.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
        reload()
    }

    private func reload() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("GeneratedImages", isDirectory: true)
        files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []).filter { $0.pathExtension.lowercased() == "png" }.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }
        tableView.reloadData()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { files.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "GeneratedImage", for: indexPath)
        let url = files[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = url.deletingPathExtension().lastPathComponent
        content.secondaryText = "保存在本机 App 支持目录"
        content.image = UIImage(contentsOfFile: url.path)
        content.imageProperties.maximumSize = CGSize(width: 72, height: 72)
        content.imageProperties.cornerRadius = 8
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        navigationController?.pushViewController(GeneratedImagePreviewViewController(file: files[indexPath.row]), animated: true)
    }
}

@MainActor
private final class GeneratedImagePreviewViewController: UIViewController {
    private let file: URL
    init(file: URL) { self.file = file; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "生成图片"
        view.backgroundColor = .systemBackground
        let imageView = UIImageView(image: UIImage(contentsOfFile: file.path))
        imageView.contentMode = .scaleAspectFit
        view.addSubview(imageView)
        imageView.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide).inset(12) }
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "分享", style: .plain, target: self, action: #selector(share))
    }
    @objc private func share() {
        let activity = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        if let popover = activity.popoverPresentationController { popover.sourceView = view; popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1) }
        present(activity, animated: true)
    }
}

private extension UILabel {
    static func sectionTitle(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = .secondaryLabel
        return label
    }
}
