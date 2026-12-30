import Foundation
import ImageIO
import UIKit

extension ProviderRecord {
  var isShenwen: Bool { URLComponents(string: baseURL)?.host?.lowercased() == "api.shenwenai.com" }

  var isImageModel: Bool {
    guard api != .claude else { return false }
    let id = model.lowercased().split(separator: "/").last.map(String.init) ?? ""
    return id.hasPrefix("gpt-image-") || id.hasPrefix("chatgpt-image-")
      || id.hasPrefix("grok-imagine-image") || id.hasPrefix("grok-2-image")
      || id.hasPrefix("dall-e-") || (id.hasPrefix("gemini-") && id.contains("-image"))
  }

  var imageAPI: ImageAPI {
    if api == .google { return .gemini }
    if URLComponents(string: baseURL)?.host?.lowercased() == "openrouter.ai" { return .router }
    if model.lowercased().contains("grok-imagine-image") { return .grok }
    return .images
  }
}

enum ImageAPI: String {
  case images, grok, gemini, router

  var ratios: [String] {
    self == .images ? ["1:1", "3:2", "2:3"] : ["1:1", "9:16", "16:9", "3:4", "4:3", "2:3", "3:2"]
  }
}

struct ImageOptions: Codable, Equatable {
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

  static func ratios(_ provider: ProviderRecord) -> [String] {
    if provider.imageAPI == .images && provider.isShenwen {
      return ["1:1", "9:16", "16:9", "3:2", "2:3"]
    }
    return provider.imageAPI.ratios
  }

  static func current(_ provider: ProviderRecord) -> Self {
    let key = "images.options." + provider.id + "." + provider.model
    if let data = UserDefaults.standard.data(forKey: key),
      let saved = try? JSONDecoder().decode(Self.self, from: data)
    {
      return saved
    }
    return Self()
  }

  func save(for provider: ProviderRecord) {
    UserDefaults.standard.set(
      try? JSONEncoder().encode(self),
      forKey: "images.options." + provider.id + "." + provider.model)
  }
}

struct ImageService {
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
    guard ImageOptions.ratios(provider).contains(options.ratio), (1...4).contains(options.count)
    else {
      throw ProviderFormError("请重新选择画幅和张数。")
    }
    guard var parts = URLComponents(string: provider.baseURL), let host = parts.host, !host.isEmpty,
      ["https", "http"].contains(parts.scheme?.lowercased() ?? ""), parts.user == nil,
      parts.password == nil
    else { throw ProviderFormError("请检查生图服务的 API 根地址。") }
    var path = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    for suffix in ["images/generations", "images/edits", "chat/completions"]
    where path == suffix || path.hasSuffix("/" + suffix) {
      path = String(path.dropLast(suffix.count)).trimmingCharacters(
        in: CharacterSet(charactersIn: "/"))
    }
    if provider.isShenwen && path.isEmpty { path = "v1" }
    let endpoint: URL
    if api == .gemini {
      endpoint = try provider.api.endpoint(provider.baseURL, model: model, stream: false)
    } else {
      let route =
        api == .router
        ? "chat/completions" : references.isEmpty ? "images/generations" : "images/edits"
      parts.path = "/" + (path.isEmpty ? "" : path + "/") + route
      guard let url = parts.url else { throw ProviderFormError("生图服务地址无效。") }
      endpoint = url
    }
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
    ] {
      body.removeValue(forKey: name)
    }
    switch api {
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
    case .router:
      var content: [JSONObject] = [["type": "text", "text": prompt]]
      content += references.map {
        [
          "type": "image_url",
          "image_url": ["url": "data:image/jpeg;base64," + $0.base64EncodedString()],
        ]
      }
      body["model"] = model
      body["messages"] = [["role": "user", "content": content]]
      body["modalities"] = body["modalities"] ?? ["image", "text"]
      var config = body["image_config"] as? JSONObject ?? [:]
      config["aspect_ratio"] = options.ratio
      body["image_config"] = config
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
        body["size"] = options.size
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
    guard (200..<300).contains(status), object?["error"] == nil else {
      let detail: String
      switch status {
      case 401: detail = "请检查 API Key 是否正确或已失效。"
      case 402: detail = "生图额度不足，请检查余额。"
      case 403:
        detail =
          code == "API_KEY_CAPABILITY_NOT_ENABLED"
          ? "这把 Key 未开通所需能力。请使用与模型通道匹配的生图专用 Key。" : "请检查生图权限及模型所属通道。"
      case 404: detail = "未找到接口，请核对 API 根地址和模型 ID。"
      case 429: detail = "生图队列已满或请求频繁，请稍后再试。"
      case 400, 422: detail = "请核对模型、画幅、张数及参考图是否受支持。"
      default: detail = "请检查服务状态和生图参数。"
      }
      throw ProviderFormError("图片请求失败（HTTP \(status)）。" + detail)
    }
    var values = (object?["data"] as? [JSONObject] ?? []).compactMap {
      ($0["b64_json"] ?? $0["url"]) as? String
    }
    for candidate in object?["candidates"] as? [JSONObject] ?? [] {
      let content = candidate["content"] as? JSONObject
      for part in content?["parts"] as? [JSONObject] ?? [] where part["thought"] as? Bool != true {
        let inline = (part["inlineData"] ?? part["inline_data"]) as? JSONObject
        if let encoded = inline?["data"] as? String { values.append(encoded) }
      }
    }
    for choice in object?["choices"] as? [JSONObject] ?? [] {
      let message = choice["message"] as? JSONObject
      for image in message?["images"] as? [JSONObject] ?? [] {
        if let url = (image["image_url"] as? JSONObject)?["url"] as? String { values.append(url) }
      }
    }
    guard !values.isEmpty else { throw ProviderFormError("未收到图片，请检查模型是否支持生图，或调整提示词。") }
    return Array(values.prefix(4))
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
    let request = try request(
      provider: provider, prompt: prompt, options: options, references: references,
      key: KeychainStore().value(for: "provider.\(provider.id).api_key"), headers: headers,
      extra: extra, requestID: requestID)
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-testing-chat") {
        configuration.protocolClasses = [ChatFixtureProtocol.self]
      }
    #endif
    let session = URLSession(
      configuration: configuration, delegate: ProviderRedirectGuard(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    return try await fetch(request, session: session)
  }

  // Decoding and PNG conversion run away from the main thread. Signed download
  // URLs get their own request, never the provider's headers or API key.
  @concurrent static func fetch(_ request: URLRequest, session: URLSession) async throws -> [Data] {
    let (data, response) = try await session.data(for: request)
    try Task.checkCancellation()
    let sources = try sources(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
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
        bytes = Data(base64Encoded: encoded)
      }
      guard let bytes, bytes.count <= 32 * 1024 * 1024,
        let image = CGImageSourceCreateWithData(bytes as CFData, nil),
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
