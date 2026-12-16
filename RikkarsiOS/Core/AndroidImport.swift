import Foundation
import SQLite3

// Narrow, read-only projection of the Android Settings and Room schemas.
// Never decode API keys, headers, custom bodies or OAuth configuration.
nonisolated struct AndroidImport {
  private struct Settings: Decodable {
    struct Tag: Decodable {
      let id: String
      let name: String
    }
    struct Model: Decodable { let id, modelId, type: String? }
    struct Provider: Decodable {
      let id, name, type, baseUrl: String?
      let models: [Model]?
      let tags: [String]?
      let enabled: Bool?
    }
    struct Assistant: Decodable {
      let id, chatModelId, name, systemPrompt, messageTemplate: String?
      let enableWebSearch, autoCompressEnabled: Bool?
      let autoCompressThresholdTokens, autoCompressKeepRecentMessages: Int?
      let tags: [String]?
      let isArchived, streamOutput, enableMemory, enableSubagents: Bool?
      let temperature, topP: Double?
      let contextMessageLimit, maxTokens: Int?
    }
    let chatModelId: String?
    let compressTargetTokens: Int?
    let providers: [Provider]?
    let assistants: [Assistant]?
    let assistantTags: [Tag]?
  }
  private var providers = [ProviderRecord]()
  private var preferences = [String: ChatBackup.ModelList]()
  private var models = [String: (provider: String, model: String)]()
  private var assistants = [String: AssistantRecord]()
  private var defaultModel: String?
  private var threads = [ChatBackup.Thread]()
  private var memories = [MemoryRecord]()
  private let now = Date().timeIntervalSince1970

  static func decode(_ data: Data) throws -> ChatBackup {
    let zip = try AndroidArchive(data)
    guard let json = try zip.read("settings.json") else { throw AndroidImportError.archive }
    var importer = AndroidImport()
    try importer.load(JSONDecoder().decode(Settings.self, from: json))
    if let db = try zip.read("rikka_hub.db") { try importer.loadDatabase(db) }
    guard !importer.threads.isEmpty || !importer.assistants.isEmpty || !importer.providers.isEmpty
    else { throw AndroidImportError.empty }
    return ChatBackup(
      format: "rikkars-ios-1", providers: importer.providers,
      assistants: Array(importer.assistants.values), threads: importer.threads, skills: [],
      memories: importer.memories, providerOptions: importer.preferences)
  }

  private static func id(_ source: String?) throws -> String {
    guard let value = source, let uuid = UUID(uuidString: value) else {
      throw AndroidImportError.schema
    }
    return "android-" + uuid.uuidString.lowercased()
  }
  private mutating func load(_ settings: Settings) throws {
    defaultModel = settings.chatModelId
    for p in settings.providers ?? [] {
      guard
        let api = ProviderProtocol.allCases.first(where: {
          $0.rawValue.lowercased() == p.type?.lowercased()
        }),
        let base = p.baseUrl, (try? api.endpoint(base)) != nil
      else { continue }
      let id = try Self.id(p.id)
      var names = [String]()
      for model in p.models ?? [] where (model.type ?? "chat").lowercased() == "chat" {
        guard let modelID = model.id, let name = model.modelId, !name.isEmpty else { continue }
        models[modelID] = (id, name)
        names.append(name)
      }
      guard let first = names.first else { continue }
      let fallback = models[defaultModel ?? ""]
      let model = fallback?.provider == id ? fallback?.model ?? first : first
      let item = ProviderRecord(
        id: id, name: p.name ?? api.title, baseURL: base, model: model,
        createdAt: now + Double(providers.count) / 1000, apiType: api.rawValue)
      providers.append(item.shareable)
      preferences[id] = ChatBackup.ModelList(
        models: names, tags: p.tags ?? [], enabled: p.enabled ?? true)
    }
    let tags = Dictionary(
      (settings.assistantTags ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    for a in settings.assistants ?? [] {
      let id = try Self.id(a.id)
      let model = models[a.chatModelId ?? defaultModel ?? ""]
      var blocked = ["files", "mcp", "calendar", "skills"]
      if a.enableMemory != true { blocked.append("memory") }
      if a.enableSubagents != true { blocked.append("agents") }
      let labels = (a.tags ?? []).compactMap { tags[$0] }.joined(separator: ", ")
      assistants[id] = AssistantRecord(
        id: id, name: (a.name ?? "").isEmpty ? "默认助手" : a.name!, providerID: model?.provider ?? "",
        systemPrompt: a.systemPrompt ?? "", temperature: a.temperature, topP: a.topP,
        contextMessageLimit: max(0, a.contextMessageLimit ?? 0), isArchived: a.isArchived ?? false,
        preferredModel: model?.model, disabledTools: blocked.joined(separator: ","),
        streamOutput: a.streamOutput, maxTokens: a.maxTokens, tagNames: labels,
        webSearch: a.enableWebSearch ?? false, messageTemplate: a.messageTemplate,
        autoCompress: a.autoCompressEnabled, compressionThreshold: a.autoCompressThresholdTokens,
        compressionKeep: a.autoCompressKeepRecentMessages,
        compressionTarget: settings.compressTargetTokens)
    }
  }

  private mutating func loadDatabase(_ data: Data) throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".db")
    defer { try? FileManager.default.removeItem(at: file) }
    try data.write(to: file, options: [.atomic, .completeFileProtection])
    var handle: OpaquePointer?
    defer { sqlite3_close(handle) }
    guard sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
      let db = handle
    else { throw AndroidImportError.schema }
    sqlite3_limit(db, SQLITE_LIMIT_LENGTH, 16 * 1024 * 1024)
    typealias Row = [String: String]
    func query(_ sql: String, _ read: (Row) throws -> Void) throws {
      var stmt: OpaquePointer?
      defer { sqlite3_finalize(stmt) }
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
        throw AndroidImportError.schema
      }
      while true {
        let status = sqlite3_step(stmt)
        if status == SQLITE_DONE { return }
        guard status == SQLITE_ROW else { throw AndroidImportError.schema }
        var row = Row()
        for index in 0..<sqlite3_column_count(stmt) {
          if let value = sqlite3_column_text(stmt, index) {
            row[String(cString: sqlite3_column_name(stmt, index))] = String(cString: value)
          }
        }
        try read(row)
      }
    }
    var tables = Set<String>()
    try query("SELECT name FROM sqlite_master WHERE type='table'") {
      if let name = $0["name"] { tables.insert(name) }
    }
    guard tables.contains("ConversationEntity"), tables.contains("message_node") else {
      throw AndroidImportError.schema
    }
    var folders = [String: String]()
    var tags = [String: [String]]()
    var favorites = Set<String>()
    if tables.contains("conversation_folder") {
      try query("SELECT id, name FROM conversation_folder") { folders[$0["id"] ?? ""] = $0["name"] }
    }
    if tables.isSuperset(of: ["conversation_tags", "conversation_tag_cross_ref"]) {
      try query(
        "SELECT conversation_id,display_name FROM conversation_tag_cross_ref JOIN conversation_tags ON tag_id=conversation_tags.id"
      ) { row in
        if let id = row["conversation_id"], let name = row["display_name"] {
          tags[id, default: []].append(name)
        }
      }
    }
    if tables.contains("favorites") {
      try query("SELECT ref_json FROM favorites WHERE type='node'") { row in
        if let json = row["ref_json"],
          let ref = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? JSONObject,
          let node = ref["nodeId"] as? String
        {
          favorites.insert(node)
        }
      }
    }
    if tables.contains("MemoryEntity") {
      try query("SELECT id,assistant_id,content,scope FROM MemoryEntity") { row in
        guard let key = row["id"], let content = row["content"], !content.isEmpty else { return }
        let global = row["scope"]?.lowercased() == "global"
        let aid = global ? "" : try Self.id(row["assistant_id"])
        memories.append(
          MemoryRecord(
            id: "android-memory-" + key, content: content, scope: global ? "global" : "assistant",
            scopeID: aid, createdAt: now, updatedAt: now, isArchived: false))
      }
    }
    var positions = [String: Int]()
    try query(
      "SELECT id,title,assistant_id,chat_model_id,create_at,is_pinned,custom_system_prompt,folder_id FROM ConversationEntity"
    ) { row in
      let id = try Self.id(row["id"])
      let aid = try Self.id(row["assistant_id"])
      let assistant = assistants[aid]
      let override = models[row["chat_model_id"] ?? ""]
      let fallback = models[defaultModel ?? ""]
      let providerID = override?.provider ?? assistant?.providerID ?? fallback?.provider ?? ""
      let record = ConversationRecord(
        id: id, title: row["title"] ?? "新聊天", providerID: providerID,
        createdAt: (Double(row["create_at"] ?? "") ?? 0) / 1000,
        selectedModel: override?.model ?? assistant?.preferredModel ?? fallback?.model)
      let metadata = ConversationMetadataRecord(
        conversationID: id, isArchived: false, folderName: folders[row["folder_id"] ?? ""])
      positions[id] = threads.count
      threads.append(
        .init(
          conversation: record, assistantID: assistant?.id, metadata: metadata, messages: [],
          info: [:], tags: tags[row["id"] ?? ""] ?? [], prompt: row["custom_system_prompt"],
          pinned: row["is_pinned"] == "1"))
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    try query(
      "SELECT id,conversation_id,messages,select_index,hidden FROM message_node ORDER BY conversation_id,node_index"
    ) { row in
      let conversation = try Self.id(row["conversation_id"])
      let id = try Self.id(row["id"])
      guard let index = positions[conversation], let data = row["messages"]?.data(using: .utf8),
        let versions = try JSONSerialization.jsonObject(with: data) as? [JSONObject]
      else { throw AndroidImportError.schema }
      if versions.isEmpty { return }
      guard let selected = Int(row["select_index"] ?? ""), versions.indices.contains(selected)
      else { throw AndroidImportError.schema }
      var info = MessageInfo(
        favorite: favorites.contains(row["id"] ?? ""), hidden: row["hidden"] == "1")
      var contents = [String]()
      for (i, v) in versions.enumerated() {
        let parts = v["parts"] as? [JSONObject] ?? []
        let values: [String] = parts.compactMap { part in
          switch part["type"] as? String {
          case "text": return part["text"] as? String
          case "image": return "[Android 图片]"
          case "video": return "[Android 视频]"
          case "audio": return "[Android 音频]"
          case "document": return "[附件 " + (part["fileName"] as? String ?? "") + "]"
          case "reasoning": return nil
          default: return "[Android 工具或扩展消息]"
          }
        }
        contents.append(values.joined(separator: "\n"))
        let thought = parts.compactMap { $0["reasoning"] as? String }.joined(separator: "\n")
        info.selectedIndex = i
        info.model = models[v["modelId"] as? String ?? ""]?.model
        info.tokens = (v["usage"] as? JSONObject)?["totalTokens"] as? Int
        info.reasoning = thought.isEmpty ? nil : thought
        info.translation = v["translation"] as? String
        info.snapshot()
      }
      if contents.count > 1 {
        info.alternatives = contents
        _ = info.selectVersion(offset: selected - info.selectedIndex)
      }
      let message = versions[selected]
      let rawDate = String((message["createdAt"] as? String ?? "").prefix(19))
      let previous =
        threads[index].messages.last?.createdAt ?? threads[index].conversation.createdAt
      let stamp = max(previous + 0.001, formatter.date(from: rawDate)?.timeIntervalSince1970 ?? 0)
      let role = (message["role"] as? String ?? "").lowercased()
      if role == "tool" { info.hidden = true }
      guard ["user", "assistant", "system", "tool"].contains(role) else {
        throw AndroidImportError.schema
      }
      threads[index].messages.append(
        MessageRecord(
          id: id, conversationID: conversation, role: role, content: contents[selected],
          createdAt: stamp))
      threads[index].info[id] = info
    }
  }
}
