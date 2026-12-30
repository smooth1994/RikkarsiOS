import Foundation

/// Image wire formats are independent of the provider's text chat protocol.
/// In particular, a proxy can expose the same model through different paths.
enum ImageAPI: String, CaseIterable {
  case images, grok, gemini, imagen, router, chat, responses, seedream, silicon, dashscope, cogview

  var title: String {
    switch self {
    case .images: return "OpenAI Images"
    case .grok: return "Grok Imagine"
    case .gemini: return "Gemini 原生"
    case .imagen: return "Google Imagen"
    case .router: return "OpenRouter"
    case .chat: return "聊天接口生图"
    case .responses: return "OpenAI Responses"
    case .seedream: return "火山方舟 Seedream"
    case .silicon: return "硅基流动"
    case .dashscope: return "百炼 Qwen Image"
    case .cogview: return "智谱 CogView"
    }
  }

  var ratios: [String] {
    switch self {
    case .images, .responses: return ["1:1", "3:2", "2:3"]
    case .gemini, .grok, .router: return ["1:1", "9:16", "16:9", "3:4", "4:3", "2:3", "3:2"]
    case .chat: return ["1:1"]
    default: return ["1:1", "9:16", "16:9", "3:4", "4:3"]
    }
  }

  var maxCount: Int {
    switch self {
    case .images, .grok, .imagen, .silicon: return 4
    default: return 1
    }
  }

  var maxReferences: Int {
    switch self {
    case .imagen, .cogview: return 0
    case .grok, .silicon: return 1
    case .dashscope: return 3
    default: return 4
    }
  }
}

extension ProviderRecord {
  var imageHost: String { URLComponents(string: baseURL)?.host?.lowercased() ?? "" }
  var isShenwen: Bool { imageHost == "api.shenwenai.com" }
  var imageID: String { model.lowercased().split(separator: "/").last.map(String.init) ?? "" }

  private var routeKey: String { "images.route." + id + "." + model }
  var routeOverride: ImageAPI? {
    UserDefaults.standard.string(forKey: routeKey).flatMap(ImageAPI.init(rawValue:))
  }
  func setImageRoute(_ value: ImageAPI?) {
    UserDefaults.standard.set(value?.rawValue, forKey: routeKey)
  }

  var isImageModel: Bool {
    guard api != .claude else { return false }
    if routeOverride != nil { return true }
    let name = imageID
    if name.contains("video") || name.contains("embedding") || name.contains("caption") {
      return false
    }
    return [
      "gpt-image-", "chatgpt-image-", "grok-imagine-image", "grok-2-image", "dall-e-",
      "imagen-", "qwen-image", "cogview-", "cogview4", "flux.1", "flux.2", "flux-1", "flux-2",
      "stable-diffusion-", "sdxl-", "kolors", "nano-banana", "seedream-", "doubao-seedream-",
      "z-image", "ideogram-v", "recraft-v", "hunyuan-image", "hunyuanimage",
    ].contains(where: name.hasPrefix)
      || (name.hasPrefix("gemini-") && name.contains("-image"))
  }

  var automaticImageAPI: ImageAPI {
    if api == .google { return imageID.hasPrefix("imagen-") ? .imagen : .gemini }
    if imageHost == "openrouter.ai" { return .router }
    if imageHost == "api.siliconflow.cn" || imageHost == "api.siliconflow.com" { return .silicon }
    if imageHost.hasSuffix(".volces.com") || imageHost.hasSuffix(".bytepluses.com")
      || imageHost.hasSuffix(".byteintl.com")
    {
      return .seedream
    }
    if imageHost.hasPrefix("dashscope"), imageHost.hasSuffix(".aliyuncs.com"),
      imageID.hasPrefix("qwen-image")
    {
      return .dashscope
    }
    if imageHost == "open.bigmodel.cn" || imageHost == "api.z.ai" { return .cogview }
    if imageID.hasPrefix("grok-imagine-image") { return .grok }
    return .images
  }
  var imageAPI: ImageAPI { routeOverride ?? automaticImageAPI }
  var maxImages: Int {
    if imageAPI == .images && imageID == "dall-e-3" { return 1 }
    return imageAPI.maxCount
  }
  var maxReferences: Int {
    if imageAPI == .images && imageID == "dall-e-3" { return 0 }
    if imageAPI == .dashscope && !imageID.contains("edit") && !imageID.hasPrefix("qwen-image-2") {
      return 0
    }
    return imageAPI.maxReferences
  }

  /// Normalize operation URLs pasted as roots without changing the host, port or query.
  func imageEndpoint(_ route: ImageAPI, editing: Bool) throws -> URL {
    guard var parts = URLComponents(string: baseURL), let host = parts.host, !host.isEmpty,
      ["https", "http"].contains(parts.scheme?.lowercased() ?? ""),
      parts.user == nil, parts.password == nil
    else { throw ProviderFormError("请检查生图服务的 API 根地址。") }
    var root = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let qwenPath = "services/aigc/multimodal-generation/generation"
    for suffix in [
      "images/generations", "images/edits", "chat/completions", "responses", "models", qwenPath,
    ]
    where root == suffix || root.hasSuffix("/" + suffix) {
      root = String(root.dropLast(suffix.count)).trimmingCharacters(
        in: CharacterSet(charactersIn: "/"))
      break
    }
    if root.isEmpty {
      switch imageHost {
      case "api.shenwenai.com", "api.openai.com", "api.x.ai", "api.siliconflow.cn",
        "api.siliconflow.com":
        root = "v1"
      case "openrouter.ai": root = "api/v1"
      case "generativelanguage.googleapis.com": root = "v1beta"
      case "open.bigmodel.cn": root = "api/paas/v4"
      case "ark.cn-beijing.volces.com": root = "api/v3"
      default: break
      }
    }
    let path: String
    switch route {
    case .gemini, .imagen:
      let name = model.hasPrefix("models/") ? String(model.dropFirst(7)) : model
      guard !name.contains("/"), !name.isEmpty else {
        throw ProviderFormError("请填写 Google 原生模型 ID。")
      }
      path = "models/" + name + (route == .gemini ? ":generateContent" : ":predict")
      let items = (parts.queryItems ?? []).filter { $0.name != "alt" }
      parts.queryItems = items.isEmpty ? nil : items
    case .router, .chat: path = "chat/completions"
    case .responses: path = "responses"
    case .dashscope:
      if root.isEmpty || root == "compatible-mode/v1" { root = "api/v1" }
      path = qwenPath
    case .images, .grok: path = editing ? "images/edits" : "images/generations"
    case .seedream, .cogview, .silicon: path = "images/generations"
    }
    parts.path = "/" + (root.isEmpty ? "" : root + "/") + path
    guard let url = parts.url else { throw ProviderFormError("生图服务地址无效。") }
    return url
  }
}

struct ImageChannelIssue: LocalizedError {
  let model: String
  let choices: [String]
  let detail: String
  var errorDescription: String? { detail }

  static func mismatch(_ provider: ProviderRecord, catalog: [String]) -> Self? {
    guard !catalog.contains(provider.model) else { return nil }
    let choices = catalog.filter { id in
      var other = provider
      other.model = id
      return other.isImageModel
    }
    let reason =
      choices.isEmpty
      ? "当前密钥的目录里没有可识别的图像模型。请检查生图通道和密钥。"
      : "当前密钥不支持 \(provider.model)。可换用下方模型，或更换密钥。"
    return Self(model: provider.model, choices: choices, detail: reason)
  }
}
