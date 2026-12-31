import Foundation
import ImageIO
import UIKit

nonisolated struct ImageOptions: Codable, Equatable, Sendable {
  var ratio = "1:1"
  var count = 1
  var quality = ""
  var style = ""
  var customSize = ""

  var size: String {
    if !customSize.isEmpty { return customSize }
    return ["3:2": "1536x1024", "2:3": "1024x1536", "16:9": "2048x1152", "9:16": "1152x2048"][ratio]
      ?? "1024x1024"
  }

  static func isValidSize(_ size: String) -> Bool {
    size == "auto" || size.range(of: #"\A[1-9][0-9]{1,3}x[1-9][0-9]{1,3}\z"#, options: .regularExpression) != nil
  }

  @MainActor static func ratios(_ provider: ProviderRecord) -> [String] {
    if provider.imageAPI == .images && provider.isShenwen {
      return ["1:1", "9:16", "16:9", "3:2", "2:3"]
    }
    if provider.imageAPI == .images {
      switch provider.imageID {
      case "dall-e-2", "grok-2-image", "grok-2-image-1212": return ["1:1"]
      case "dall-e-3": return ["1:1", "9:16", "16:9"]
      default: break
      }
    }
    return provider.imageAPI.ratios
  }

  @MainActor static func current(_ provider: ProviderRecord) -> Self {
    let key = "images.options." + provider.id + "." + provider.model
    if let data = UserDefaults.standard.data(forKey: key),
      let saved = try? JSONDecoder().decode(Self.self, from: data)
    {
      var options = saved
      if !ratios(provider).contains(options.ratio) { options.ratio = "1:1" }
      options.count = min(provider.maxImages, max(1, options.count))
      if provider.imageAPI != .images { options.customSize = "" }
      return options
    }
    return Self()
  }

  // A correction within the same service keeps the requested composition,
  // but never overwrites an existing preset or copies vendor-specific fields.
  @MainActor static func carrySelection(from original: ProviderRecord, to replacement: ProviderRecord) {
    let key = "images.options." + replacement.id + "." + replacement.model
    guard original.id == replacement.id, original.isImageModel, replacement.isImageModel,
      UserDefaults.standard.data(forKey: key) == nil
    else { return }
    let previous = current(original)
    var next = Self()
    if ratios(replacement).contains(previous.ratio) { next.ratio = previous.ratio }
    next.count = min(previous.count, replacement.maxImages)
    next.save(for: replacement)
  }

  @MainActor func save(for provider: ProviderRecord) {
    UserDefaults.standard.set(
      try? JSONEncoder().encode(self),
      forKey: "images.options." + provider.id + "." + provider.model)
  }
}

struct ImageService {
  @concurrent static func referenceJPEG(at file: URL) async -> Data? {
    autoreleasepool {
      guard let image = UIImage(contentsOfFile: file.path),
        let data = image.jpegData(compressionQuality: 0.9), data.count <= 8_388_608
      else { return nil }
      return data
    }
  }

  static func request(
    provider: ProviderRecord, prompt: String, options: ImageOptions,
    references: [Data] = [], key: String?, headers: [String: String] = [:],
    extra: JSONObject = [:], requestID: String = UUID().uuidString
  ) throws -> URLRequest {
    let model = provider.model
    let api = provider.imageAPI
    guard provider.api != .claude, !model.isEmpty else { throw ProviderFormError("请选择可生成图片的模型。") }
    guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw ProviderFormError("请先输入图片描述。")
    }
    guard references.count <= 4, references.allSatisfy({ $0.count <= 8_388_608 && !$0.isEmpty })
    else { throw ProviderFormError("最多添加 4 张参考图，每张不能超过 8 MB。") }
    guard references.count <= provider.maxReferences else {
      throw ProviderFormError(
        provider.maxReferences == 0
          ? "该模型不支持参考图，请移除后再试。" : "此接口最多支持 \(provider.maxReferences) 张参考图。")
    }
    if provider.isShenwen && api == .images && !options.customSize.isEmpty
      && options.customSize != "auto"
    {
      let sides = options.customSize.split(separator: "x").compactMap { Int($0) }
      guard sides.count == 2, sides.allSatisfy({ (16...3840).contains($0) && $0 % 16 == 0 }),
        (655_360...8_294_400).contains(sides[0] * sides[1]),
        max(sides[0], sides[1]) <= 3 * min(sides[0], sides[1])
      else { throw ProviderFormError("神稳 AI 的宽高需为 16 的倍数，长边不超过 3840，比例不超过 3:1。请选预设画幅或调整尺寸。") }
    }
    guard ImageOptions.ratios(provider).contains(options.ratio),
      (1...provider.maxImages).contains(options.count)
    else {
      throw ProviderFormError("请重新选择画幅和张数。")
    }
    let endpoint = try provider.imageEndpoint(api, editing: !references.isEmpty)
    var request = URLRequest(
      url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData,
      timeoutInterval: provider.isShenwen ? 920 : 300)
    request.httpMethod = "POST"
    for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
    provider.api.authenticate(&request, key: key)
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if provider.isShenwen { request.setValue(requestID, forHTTPHeaderField: "Idempotency-Key") }
    var body = extra
    // A shared provider may have chat defaults. The image operation owns these fields.
    for name in [
      "messages", "contents", "tools", "model", "prompt", "stream", "n", "image", "image[]",
      "tool_choice", "max_tokens", "max_completion_tokens", "temperature", "top_p",
      "reasoning_effort",
      "web_search_options", "stream_options", "input", "instances", "size", "aspect_ratio",
      "batch_size",
    ] {
      body.removeValue(forKey: name)
    }
    func imageURL(_ data: Data) -> String { "data:image/jpeg;base64," + data.base64EncodedString() }
    switch api {
    case .imagen:
      body["instances"] = [["prompt": prompt]]
      var params = body["parameters"] as? JSONObject ?? [:]
      params["sampleCount"] = options.count
      params["aspectRatio"] = options.ratio
      body["parameters"] = params
    case .responses:
      var content: [JSONObject] = [["type": "input_text", "text": prompt]]
      content += references.map { ["type": "input_image", "image_url": imageURL($0)] }
      body["model"] = model
      body["input"] = [["role": "user", "content": content]]
      body["tools"] = [["type": "image_generation", "size": options.size]]
      body["tool_choice"] = ["type": "image_generation"]
      body["store"] = false
      body["stream"] = false
    case .seedream:
      body["model"] = model
      body["prompt"] = prompt
      let sizes = [
        "1:1": "2048x2048", "9:16": "1440x2560", "16:9": "2560x1440", "3:4": "1728x2304",
        "4:3": "2304x1728",
      ]
      body["size"] = sizes[options.ratio]
      if references.count == 1 { body["image"] = imageURL(references[0]) }
      if references.count > 1 { body["image"] = references.map(imageURL) }
    case .silicon:
      body["model"] = model
      body["prompt"] = prompt
      body["image_size"] =
        [
          "1:1": "1024x1024", "9:16": "720x1280", "16:9": "1280x720", "3:4": "768x1024",
          "4:3": "1024x768",
        ][options.ratio]
      body["batch_size"] = options.count
      if let image = references.first { body["image"] = imageURL(image) }
    case .cogview:
      body["model"] = model
      body["prompt"] = prompt
      body["size"] =
        [
          "1:1": "1024x1024", "9:16": "768x1344", "16:9": "1344x768", "3:4": "864x1152",
          "4:3": "1152x864",
        ][options.ratio]
    case .dashscope:
      if provider.imageID.contains("edit") && references.isEmpty {
        throw ProviderFormError("图像编辑模型需要参考图。")
      }
      var parts: [JSONObject] = references.map { ["image": imageURL($0)] }
      parts.append(["text": prompt])
      body["model"] = model
      body["input"] = ["messages": [["role": "user", "content": parts] as JSONObject]]
      var parameters = body["parameters"] as? JSONObject ?? [:]
      parameters["n"] = 1
      if !provider.imageID.contains("edit") {
        parameters["size"] =
          [
            "1:1": "1328*1328", "9:16": "928*1664", "16:9": "1664*928", "3:4": "1104*1472",
            "4:3": "1472*1104",
          ][options.ratio]
      }
      body["parameters"] = parameters
    case .gemini:
      var items: [JSONObject] = references.map {
        ["inlineData": ["mimeType": "image/jpeg", "data": $0.base64EncodedString()]]
      }
      items.append(["text": prompt])
      body["contents"] = [["role": "user", "parts": items]]
      var config = body["generationConfig"] as? JSONObject ?? [:]
      config["responseModalities"] = ["TEXT", "IMAGE"]
      var imageConfig = config["imageConfig"] as? JSONObject ?? [:]
      imageConfig["aspectRatio"] = options.ratio
      config["imageConfig"] = imageConfig
      body["generationConfig"] = config
    case .router, .chat:
      var content: [JSONObject] = [["type": "text", "text": prompt]]
      content += references.map {
        [
          "type": "image_url",
          "image_url": ["url": "data:image/jpeg;base64," + $0.base64EncodedString()],
        ]
      }
      body["model"] = model
      body["messages"] = [["role": "user", "content": content]]
      if api == .router {
        let multimodal =
          provider.imageID.hasPrefix("gemini-") || provider.imageID.hasPrefix("nano-banana")
        body["modalities"] = body["modalities"] ?? (multimodal ? ["image", "text"] : ["image"])
        var config = body["image_config"] as? JSONObject ?? [:]
        config["aspect_ratio"] = options.ratio
        body["image_config"] = config
      } else if references.isEmpty {
        body["messages"] = [["role": "user", "content": prompt]]
      }
      body["stream"] = false
    case .grok, .images:
      body["model"] = model
      body["prompt"] = prompt
      body["n"] = options.count
      if api == .grok {
        body["aspect_ratio"] = options.ratio
        body["response_format"] = body["response_format"] ?? "b64_json"
        if !references.isEmpty {
          guard references.count == 1 else { throw ProviderFormError("Grok 编辑请只添加一张参考图。") }
          body["image"] = [
            "type": "image_url",
            "url": "data:image/jpeg;base64," + references[0].base64EncodedString(),
          ]
        }
      } else {
        if provider.imageID == "dall-e-3" {
          body["size"] = ["9:16": "1024x1792", "16:9": "1792x1024"][options.ratio] ?? "1024x1024"
        } else if !provider.imageID.hasPrefix("grok-2-image") {
          body["size"] = options.size
        }
        if !options.quality.isEmpty { body["quality"] = options.quality }
        if !options.style.isEmpty { body["style"] = options.style }
        if !references.isEmpty {
          let boundary = "Boundary-" + UUID().uuidString
          request.setValue(
            "multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
          var data = Data()
          func write(_ text: String) { data.append(contentsOf: text.utf8) }
          for (key, value) in body
          where key.range(of: #"\A[\w.-]+\z"#, options: .regularExpression) != nil {
            let content =
              try (value as? String)
              ?? String(
                decoding: JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed),
                as: UTF8.self)
            write(
              "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(content)\r\n"
            )
          }
          for (index, image) in references.enumerated() {
            let field = references.count == 1 ? "image" : "image[]"
            write(
              "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"; filename=\"image-\(index).jpg\"\r\nContent-Type: image/jpeg\r\n\r\n"
            )
            data.append(image)
            write("\r\n")
          }
          write("--\(boundary)--\r\n")
          request.httpBody = data
          return request
        }
      }
    }
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    return request
  }

  nonisolated static func sources(_ data: Data, status: Int) throws -> [String] {
    let object = (try? JSONSerialization.jsonObject(with: data)) as? JSONObject
    let code = (object?["error"] as? JSONObject)?["code"] as? String
    guard (200..<300).contains(status), object?["error"] == nil || object?["error"] is NSNull else {
      let detail: String
      switch status {
      case 401: detail = "请检查 API Key 是否正确或已失效。"
      case 402: detail = "生图额度不足，请检查余额。"
      case 403:
        detail =
          code == "API_KEY_CAPABILITY_NOT_ENABLED"
          ? "这把 Key 未开通所需能力。请使用与模型通道匹配的生图专用 Key。" : "请检查生图权限及模型所属通道。"
      case 404: detail = "未找到接口，请核对 API 根地址和模型 ID。"
      case 409: detail = "请求参数已变更，请检查生成设置后再发送。"
      case 429: detail = "生图队列已满或请求频繁，请稍后再试。"
      case 400, 422: detail = "请核对模型、画幅、张数及参考图是否受支持。"
      default: detail = "请检查服务状态和生图参数。"
      }
      if status == 401 || status == 403 {
        throw ImageChannelIssue(model: "", choices: [], detail: detail)
      }
      throw ProviderFormError("图片请求失败（HTTP \(status)）。" + detail)
    }
    var values = (object?["data"] as? [JSONObject] ?? []).compactMap {
      $0["b64_json"] as? String ?? $0["url"] as? String
    }
    for candidate in object?["candidates"] as? [JSONObject] ?? [] {
      let content = candidate["content"] as? JSONObject
      for part in content?["parts"] as? [JSONObject] ?? [] where part["thought"] as? Bool != true {
        let inline = (part["inlineData"] ?? part["inline_data"]) as? JSONObject
        if let encoded = inline?["data"] as? String { values.append(encoded) }
      }
    }
    for image in object?["images"] as? [JSONObject] ?? [] {
      if let value = image["url"] as? String ?? image["b64_json"] as? String {
        values.append(value)
      }
    }
    values += object?["images"] as? [String] ?? []
    for image in object?["predictions"] as? [JSONObject] ?? [] {
      if let value = image["bytesBase64Encoded"] as? String { values.append(value) }
    }
    for call in object?["output"] as? [JSONObject] ?? []
    where call["type"] as? String == "image_generation_call" {
      if let result = call["result"] as? String { values.append(result) }
    }
    let output = object?["output"] as? JSONObject
    let choices = (object?["choices"] ?? output?["choices"]) as? [JSONObject] ?? []
    for choice in choices {
      let message = choice["message"] as? JSONObject
      let blocks =
        (message?["images"] as? [JSONObject] ?? []) + (message?["content"] as? [JSONObject] ?? [])
      for block in blocks {
        if let url = (block["image_url"] as? JSONObject)?["url"] as? String
          ?? block["image_url"] as? String ?? block["image"] as? String
        {
          values.append(url)
        }
      }
      if values.isEmpty, let text = message?["content"] as? String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("data:image/")
          || (trimmed.hasPrefix("https://") && !trimmed.contains(where: \.isWhitespace))
        {
          values.append(trimmed)
        } else if let regex = try? NSRegularExpression(
          pattern: #"!\[[^\]]*\]\((https://[^\s)]+|data:image/[^\s)]+)\)"#)
        {
          let range = NSRange(text.startIndex..., in: text)
          for match in regex.matches(in: text, range: range) {
            if let r = Range(match.range(at: 1), in: text) { values.append(String(text[r])) }
          }
        }
      }
    }
    if let results = output?["results"] as? [JSONObject] {
      values += results.compactMap { $0["url"] as? String }
    }
    if values.isEmpty, let output = object?["output"] as? [String] { values += output }
    guard !values.isEmpty else { throw ProviderFormError("未收到图片，请检查模型是否支持生图，或调整提示词。") }
    return Array(values.prefix(4))
  }

  private static func makeSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-testing-chat") {
        configuration.protocolClasses = [ChatFixtureProtocol.self]
      }
    #endif
    return URLSession(
      configuration: configuration, delegate: ProviderRedirectGuard(), delegateQueue: nil)
  }

  static func channelIssue(for provider: ProviderRecord) async throws -> ImageChannelIssue? {
    guard provider.isShenwen else { return nil }
    let config = try AppDatabase.shared.requestConfiguration(providerID: provider.id)
    let headers = try JSONDecoder().decode(
      [String: String].self, from: Data((config?.headersJSON ?? "{}").utf8))
    let key = try KeychainStore().value(for: "provider.\(provider.id).api_key")
    let session = makeSession()
    defer { session.invalidateAndCancel() }
    return try await channelIssue(provider, key: key, headers: headers, session: session)
  }

  private static func channelIssue(
    _ provider: ProviderRecord, key: String?, headers: [String: String],
    session: URLSession
  ) async throws -> ImageChannelIssue? {
    guard provider.isShenwen else { return nil }
    // This catalog is scoped to the actual key. Never rely on cached favorites
    // or submit a billable fallback when the configured model is unavailable.
    let endpoint = try provider.imageEndpoint(.images, editing: false)
    let root = endpoint.deletingLastPathComponent().deletingLastPathComponent().absoluteString
    let check = try ProviderCheck.request(
      api: .openAI, root: root, key: key ?? "", headers: headers, model: nil, extra: [:])
    let (data, response) = try await session.data(for: check)
    try Task.checkCancellation()
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    if status == 401 || status == 403 {
      return ImageChannelIssue(
        model: provider.model, choices: [], detail: "无法读取模型目录。请检查神稳 AI 的密钥与生图权限。")
    }
    do {
      let catalog = try ProviderCheck.validate(data, status: status, api: .openAI, catalog: true)
      return ImageChannelIssue.mismatch(provider, catalog: catalog)
    } catch ProviderTransferError.noModels {
      return ImageChannelIssue.mismatch(provider, catalog: [])
    }
  }

  static func generate(
    prompt: String, provider: ProviderRecord, options: ImageOptions, references: [Data],
    requestID: String
  ) async throws -> [Data] {
    let config = try AppDatabase.shared.requestConfiguration(providerID: provider.id)
    let headers = try JSONDecoder().decode(
      [String: String].self, from: Data((config?.headersJSON ?? "{}").utf8))
    let extra =
      try JSONSerialization.jsonObject(with: Data((config?.bodyJSON ?? "{}").utf8)) as? JSONObject
      ?? [:]
    let key = try KeychainStore().value(for: "provider.\(provider.id).api_key")
    let request = try request(
      provider: provider, prompt: prompt, options: options, references: references,
      key: key, headers: headers, extra: extra, requestID: requestID)
    let session = makeSession()
    defer { session.invalidateAndCancel() }
    if let issue = try await channelIssue(provider, key: key, headers: headers, session: session) {
      throw issue
    }
    try Task.checkCancellation()
    return try await fetch(request, session: session, expected: options.count)
  }

  // Decoding and PNG conversion run away from the main thread. Signed download
  // URLs get their own request, never the provider's headers or API key.
  @concurrent static func fetch(_ request: URLRequest, session: URLSession, expected: Int)
    async throws -> [Data]
  {
    let sources: [String]
    if request.url?.host == "api.shenwenai.com" {
      sources = try await shenwenSources(request, session: session, expected: expected)
    } else {
      let (data, response) = try await session.data(for: request)
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      if (200..<300).contains(status), response.mimeType?.hasPrefix("image/") == true {
        sources = [data.base64EncodedString()]
      } else {
        sources = try Self.sources(data, status: status)
      }
    }
    try Task.checkCancellation()
    var images: [Data] = []
    for source in sources {
      try Task.checkCancellation()
      let bytes: Data?
      if source.hasPrefix("https://"), let url = URL(string: source), url.user == nil,
        url.password == nil
      {
        let (download, result) = try await session.data(from: url)
        guard let http = result as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
          throw ProviderFormError("图片链接下载失败，请检查服务商返回的地址。")
        }
        bytes = download
      } else {
        let encoded =
          source.hasPrefix("data:image/")
          ? String(source.split(separator: ",", maxSplits: 1).last ?? "") : source
        bytes = Data(
          base64Encoded: encoded.replacingOccurrences(of: "\n", with: "").replacingOccurrences(
            of: "\r", with: ""))
      }
      guard let bytes, bytes.count <= 32 * 1024 * 1024,
        let image = CGImageSourceCreateWithData(bytes as CFData, nil),
        CGImageSourceGetStatusAtIndex(image, 0) == .statusComplete,
        let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
        let width = properties[kCGImagePropertyPixelWidth] as? Int,
        let height = properties[kCGImagePropertyPixelHeight] as? Int,
        (1...8192).contains(width), (1...8192).contains(height), width * height <= 20_000_000,
        let png = autoreleasepool(invoking: { UIImage(data: bytes)?.pngData() })
      else { continue }
      images.append(png)
    }
    try Task.checkCancellation()
    guard !images.isEmpty else { throw ProviderFormError("返回内容无法解码为图片，或图片尺寸过大。") }
    return images
  }
}

extension ImageService {
  // A large encrypted_edit_state can outlive the gateway connection even when
  // every image has arrived. Only accept complete, quoted base64 values in a
  // successful Images response. Download links are never recovered from fragments.
  nonisolated static func completedImages(_ data: Data, expected: Int) -> [String]? {
    guard (1...4).contains(expected), let start = data.range(of: Data(#""data""#.utf8)),
      data.range(of: Data(#""error""#.utf8)) == nil
    else { return nil }
    let key = Data(#""b64_json""#.utf8)
    var offset = start.upperBound
    var images: [String] = []
    let space: Set<UInt8> = [9, 10, 13, 32]
    while images.count < expected {
      guard let field = data.range(of: key, in: offset..<data.endIndex) else { return nil }
      offset = field.upperBound
      for marker: UInt8 in [58, 34] {
        while offset < data.endIndex && space.contains(data[offset]) { offset += 1 }
        guard offset < data.endIndex, data[offset] == marker else { return nil }
        offset += 1
      }
      guard let end = data[offset...].firstIndex(of: 34), end > offset,
        let value = try? JSONSerialization.jsonObject(
          with: data[(offset - 1)...end], options: .fragmentsAllowed) as? String,
        let bytes = Data(base64Encoded: value),
        let source = CGImageSourceCreateWithData(bytes as CFData, nil),
        CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
      else { return nil }
      images.append(value)
      offset = end + 1
    }
    return images
  }

  @concurrent private static func shenwenSources(
    _ request: URLRequest, session: URLSession, expected: Int
  ) async throws -> [String] {
    let (bytes, response) = try await session.bytes(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    let success = (200..<300).contains(status)
    var data = Data()
    let metadata = Data(#""encrypted_edit_state""#.utf8)
    var scanned = 0
    var fields = 0
    do {
      for try await byte in bytes {
        data.append(byte)
        if data.count % 65536 != 0 { continue }
        try Task.checkCancellation()
        if !success { break }
        guard data.count <= 128 * 1024 * 1024 else { throw ProviderFormError("图片响应过大，请减少张数。") }
        while let found = data.range(of: metadata, in: scanned..<data.endIndex) {
          fields += 1
          scanned = found.upperBound
          if fields == expected, let complete = completedImages(data, expected: expected) {
            return complete
          }
        }
        scanned = max(scanned, data.endIndex - metadata.count + 1)
      }
    } catch {
      try Task.checkCancellation()
      guard success, (error as? URLError)?.code != .cancelled,
        let complete = completedImages(data, expected: expected)
      else { throw error }
      return complete
    }
    try Task.checkCancellation()
    if success, let complete = completedImages(data, expected: expected) { return complete }
    return try sources(data, status: status)
  }
}
