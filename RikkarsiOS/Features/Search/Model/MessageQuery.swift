import Foundation

nonisolated struct SearchRecord: Sendable {
  enum Role: String, CaseIterable {
    case title = "会话标题"
    case user = "我的消息"
    case assistant = "助手回复"
    case other = "其他消息"

    init(_ value: String) {
      self = value == "user" ? .user : value == "assistant" ? .assistant : .other
    }
  }

  let thread: ConversationRecord
  let assistantID: String?
  let messageID: String?
  let text: String
  let time: Double
  let role: Role
  var favorite = false

  static func body(_ raw: String) -> String {
    guard raw.first(where: { !$0.isWhitespace }) == "{" else { return raw }
    return StoredChatPayload.decode(raw)?.displayText
      ?? StoredToolResultPayload.decode(raw)?.displayText
      ?? StoredAgentToolCallsPayload.decode(raw)?.displayText ?? raw
  }

  struct Hit: Sendable {
    let item: SearchRecord
    let excerpt: String
    let score: Int
  }

  static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

  func hit(_ query: String) -> Hit? {
    guard !query.isEmpty, let range = text.range(of: query, options: Self.options) else { return nil }
    let start = text.index(range.lowerBound, offsetBy: -32, limitedBy: text.startIndex) ?? text.startIndex
    let end = text.index(range.upperBound, offsetBy: 85, limitedBy: text.endIndex) ?? text.endIndex
    let excerpt = (start == text.startIndex ? "" : "…") + text[start..<end] + (end == text.endIndex ? "" : "…")
    let exact = range.lowerBound == text.startIndex && range.upperBound == text.endIndex
    let score = exact ? 4 : role == .title ? 3 : range.lowerBound == text.startIndex ? 2 : 1
    return Hit(item: self, excerpt: String(excerpt), score: score)
  }
}

nonisolated struct MessageQuery: Sendable {
  enum Order: String, CaseIterable {
    case relevance = "相关性"
    case latest = "最新优先"
    case oldest = "最旧优先"
  }
  enum Scope: Equatable, Sendable {
    case all, assistant(String?), conversation(String)
  }
  var text = ""
  var scope = Scope.all
  var role: SearchRecord.Role?
  var favoritesOnly = false
  var order = Order.relevance

  @concurrent func results(in records: [SearchRecord]) async throws -> [SearchRecord.Hit] {
    let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty else { return [] }
    var hits: [SearchRecord.Hit] = []
    for item in records {
      try Task.checkCancellation()
      if favoritesOnly && !item.favorite { continue }
      if let role, role != item.role { continue }
      switch scope {
      case .all: break
      case .assistant(let id):
        guard (item.assistantID ?? "default-assistant") == (id ?? "default-assistant") else { continue }
      case .conversation(let id):
        guard item.thread.id == id else { continue }
      }
      if let hit = item.hit(term) { hits.append(hit) }
    }
    return hits.sorted {
      if order == .relevance && $0.score != $1.score { return $0.score > $1.score }
      return order == .oldest ? $0.item.time < $1.item.time : $0.item.time > $1.item.time
    }
  }
}
