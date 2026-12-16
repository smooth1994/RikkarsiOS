import Foundation

enum ChatPreferences {
  static let defaults = UserDefaults.standard
  static var nickname: String {
    let saved = defaults.string(forKey: "profile.nickname") ?? ""
    return saved.isEmpty ? "用户" : saved
  }
  static func strings(_ key: String) -> [String] { defaults.stringArray(forKey: key) ?? [] }
  static func toggle(_ key: String, _ value: String) {
    var all = strings(key)
    if all.contains(value) { all.removeAll { $0 == value } } else { all.append(value) }
    defaults.set(all, forKey: key)
  }
  static func flag(_ key: String, fallback: Bool = false) -> Bool {
    defaults.object(forKey: key) as? Bool ?? fallback
  }
  static func providers(enabledOnly: Bool = true) throws -> [ProviderRecord] {
    let order = strings("providers.order")
    let disabled = strings("providers.disabled")
    return try AppDatabase.shared.providers().filter { !enabledOnly || !disabled.contains($0.id) }
      .sorted {
        let a = order.firstIndex(of: $0.id) ?? Int.max
        let b = order.firstIndex(of: $1.id) ?? Int.max
        return a == b ? $0.createdAt < $1.createdAt : a < b
      }
  }
  static func models(_ provider: ProviderRecord) -> [String] {
    var seen = Set<String>()
    return
      ([provider.model] + strings("models." + provider.id)
      + strings("favoriteModels." + provider.id)).filter { !$0.isEmpty && seen.insert($0).inserted }
  }
  static func rememberModel(_ provider: ProviderRecord) {
    defaults.set(models(provider), forKey: "models." + provider.id)
  }
  static func select(_ provider: ProviderRecord) throws {
    if let stored = try AppDatabase.shared.provider(id: provider.id) { rememberModel(stored) }
    try AppDatabase.shared.save(provider)
    rememberModel(provider)
    defaults.set(provider.id, forKey: "chat.provider")
  }
  static func currentProvider(for assistant: AssistantRecord? = nil) -> ProviderRecord? {
    let available = (try? providers()) ?? []
    let id = assistant?.providerID ?? defaults.string(forKey: "chat.provider")
    if let id, var provider = available.first(where: { $0.id == id }) {
      if let model = assistant?.preferredModel { provider.model = model }
      return provider
    }
    return assistant == nil ? available.first : nil
  }

  static func currentAssistant() -> AssistantRecord? {
    let items = ((try? AppDatabase.shared.assistants()) ?? []).filter { !$0.isArchived }
    return items.first { $0.id == defaults.string(forKey: "chat.assistant") }
      ?? items.first { $0.id == "default-assistant" }
  }
  static func removeConversationSettings(_ id: String) {
    for key in ["chat.prompt.", "tags.", "draft.", "chat.workspace.", "chat.opacity.", "chat.mcp."]
    {
      defaults.removeObject(forKey: key + id)
    }
    if strings("chat.pinned").contains(id) { toggle("chat.pinned", id) }
    for kind in ChatImage.allCases { try? FileManager.default.removeItem(at: kind.url(id)) }
  }
  static func copyConversationSettings(from source: String, to target: String) {
    for key in ["chat.prompt.", "tags.", "chat.workspace.", "chat.opacity.", "chat.mcp."] {
      defaults.set(defaults.object(forKey: key + source), forKey: key + target)
    }
    for kind in ChatImage.allCases {
      try? FileManager.default.copyItem(at: kind.url(source), to: kind.url(target))
    }
  }
}

enum ModelPurpose: String, CaseIterable {
  case quick, suggestions, translation, ocr, compression
  var title: String {
    switch self {
    case .quick: return "快速模型"
    case .translation: return "翻译模型"
    case .suggestions: return "聊天建议模型"
    case .compression: return "压缩模型"
    case .ocr: return "OCR 模型"
    }
  }
  var fallback: String {
    switch self {
    case .ocr: return "在设备上识别"
    case .suggestions: return "跟随快速模型"
    default: return "跟随聊天模型"
    }
  }

  var provider: ProviderRecord? {
    get {
      let saved = ChatPreferences.strings("models.purpose." + rawValue)
      guard saved.count == 2,
        var record = try? ChatPreferences.providers().first(where: { $0.id == saved[0] })
      else { return nil }
      record.model = saved[1]
      return record
    }
    nonmutating set {
      UserDefaults.standard.set(
        newValue.map { [$0.id, $0.model] }, forKey: "models.purpose." + rawValue)
    }
  }
}
