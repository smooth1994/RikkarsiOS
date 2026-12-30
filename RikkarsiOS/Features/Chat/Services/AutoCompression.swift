import UIKit

struct CompressionPolicy {
  private var signature = ""
  private var attempted: String?
  private var failedCount: Int?
  private(set) var armed = true

  mutating func shouldRun(
    _ assistant: AssistantRecord, estimate: Int, count: Int, fingerprint: String
  ) -> Bool {
    let threshold = assistant.compressionThreshold ?? 8000
    let keep = assistant.compressionKeep ?? 32
    let target = assistant.compressionTarget ?? 2000
    let key = "\(assistant.id):\(threshold):\(keep):\(target)"
    guard assistant.autoCompress == true, threshold > target, target > 0, threshold <= Int32.max,
      keep >= 0
    else {
      self = Self()
      return false
    }
    if signature != key || estimate <= max(target, threshold * 3 / 4) {
      self = Self()
      signature = key
    }
    guard estimate >= threshold, count > keep, !fingerprint.isEmpty else { return false }
    if let failedCount {
      guard count - failedCount >= max(4, keep / 4) else { return false }
      armed = true
      self.failedCount = nil
    }
    guard armed, attempted != fingerprint else { return false }
    attempted = fingerprint
    armed = false
    return true
  }
  mutating func failed(count: Int) { failedCount = count }
}

extension ChatViewController {
  /// Keep the live user prompt and complete tool call/result groups together.
  func compressAutomatically(previous: ConversationSummaryRecord?, context: String) async throws
    -> ConversationSummaryRecord?
  {
    guard let assistant, assistant.autoCompress == true else { return previous }
    let messages = cachedMessages.filter {
      infoByID[$0.id]?.hidden != true && $0.createdAt > (previous?.coveredThrough ?? -.infinity)
    }
    guard let last = messages.last, last.role == "user" else { return previous }
    let keep = max(1, assistant.compressionKeep ?? 32)
    let target = assistant.compressionTarget ?? 2000
    func estimate(_ text: String) -> Int {
      // Approximate CJK text at one token per character and Latin text at four per token.
      var units = 0
      for value in text.unicodeScalars { units += value.isASCII ? 1 : 4 }
      return (units + 3) / 4
    }
    let fixed = estimate(context) + estimate(overridePrompt ?? assistant.systemPrompt)
    let costs = messages.map { estimate(displayContent($0.content)) + 4 }
    let count = costs.reduce(fixed + estimate(previous?.summary ?? ""), +)
    var split = max(0, messages.count - keep)
    while split > 0 && messages[split].role == "tool" { split -= 1 }
    let fingerprint = last.id + ":" + String(previous?.coveredThrough ?? 0)
    guard
      compressionPolicy.shouldRun(
        assistant, estimate: count, count: messages.count, fingerprint: fingerprint), split > 0
    else { return previous }
    isCompressingContext = true
    refreshHeader()
    defer {
      isCompressingContext = false
      refreshHeader()
    }
    do {
      let model = ModelPurpose.compression.provider ?? provider
      var summary = previous?.summary ?? ""
      let rows = messages.prefix(split).map { $0.role + "\n" + displayContent($0.content) }
      var transcript = rows.joined(separator: "\n\n")[...]
      // Never discard the start of a long chat by truncating the transcript.
      repeat {
        let chunk = transcript.prefix(36000)
        let prompt = PromptTemplate.compression.render([
          "content": summary + "\n\n" + chunk, "target_tokens": String(target),
          "additional_context": "",
        ])
        let result = try await client.stream(
          provider: model, turns: [ChatTurn(role: "user", content: prompt)],
          selectedModel: model.model
        ) { _ in }
        try Task.checkCancellation()
        summary = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summary.isEmpty else { throw OpenAICompatibleClient.ClientError.invalidStream }
        transcript = transcript[chunk.endIndex...]
      } while !transcript.isEmpty
      let record = ConversationSummaryRecord(
        conversationID: conversation.id, summary: summary,
        coveredThrough: messages[split - 1].createdAt, updatedAt: Date().timeIntervalSince1970)
      try AppDatabase.shared.save(record)
      let rebuilt = costs.dropFirst(split).reduce(fixed + estimate(summary), +)
      _ = compressionPolicy.shouldRun(
        assistant, estimate: rebuilt, count: messages.count - split, fingerprint: fingerprint)
      return record
    } catch {
      try Task.checkCancellation()
      compressionPolicy.failed(count: messages.count)
      liveStatus?.text = "自动压缩失败，继续使用现有上下文"
      return previous
    }
  }
}
