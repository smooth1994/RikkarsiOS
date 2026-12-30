// 管理标题生成、聊天建议、翻译等任务的提示词模板，并在调用模型前填入任务参数。

import UIKit

enum PromptTemplate: String, CaseIterable {
  case titleSummary, suggestions, translation, compression, ocr

  var title: String {
    switch self {
    case .titleSummary: return "标题总结"
    case .suggestions: return "聊天建议"
    case .translation: return "翻译"
    case .compression: return "压缩历史"
    case .ocr: return "图像文字识别"
    }
  }
  var standard: String {
    switch self {
    case .titleSummary: return "用对话的语言生成一个不超过 18 个字的标题，只返回标题。\n{content}"
    case .suggestions: return "请根据对话，用 {locale} 提出三个简洁的后续问题。每行一个问题，无编号。\n{content}"
    case .translation: return "请把下面的文本从{source_lang}翻译为{target_lang}，只返回译文并保留原格式。\n{source_text}"
    case .compression:
      return
        "将以下对话压缩为约 {target_tokens} 个 Token，保留用户目标、约束、决定、未完成事项、名称和数字，区分事实与推测。使用对话的语言，只返回摘要。\n{additional_context}\n{content}"
    case .ocr: return "提取图片中全部可见文字，按原文顺序排列，保留换行。只返回文字。"
    }
  }
  var variables: String {
    let source = standard as NSString
    let keys = PromptPattern.task.matches(in: standard, range: NSRange(location: 0, length: source.length))
      .map { source.substring(with: $0.range) }
    return keys.isEmpty ? "图片将作为附件发送" : "可用变量 " + keys.joined(separator: "、")
  }
  var text: String {
    get { UserDefaults.standard.string(forKey: "prompt.template." + rawValue) ?? standard }
    nonmutating set {
      UserDefaults.standard.set(
        newValue.isEmpty ? nil : newValue, forKey: "prompt.template." + rawValue)
    }
  }
  func render(_ values: [String: String]) -> String {
    PromptPattern.task.replacingTokens(in: text) { match in
      values[String(match.dropFirst().dropLast())] ?? match
    }
  }
}

extension ChatViewController {
  private func recentContext() -> String {
    cachedMessages.suffix(10).filter { infoByID[$0.id]?.hidden != true && $0.role != "tool" }
      .map { $0.role + "\n" + String(displayContent($0.content).prefix(2000)) }.joined(
        separator: "\n\n")
  }

  func summarizeTitle() {
    guard !busy, requireProvider() else { return }
    let model = ModelPurpose.quick.provider ?? provider
    let prompt = PromptTemplate.titleSummary.render(["content": recentContext()])
    draftTask = Task { [weak self] in
      guard let self else { return }
      defer {
        self.draftTask = nil
        self.updateSendButtonState()
      }
      do {
        let reply = try await client.stream(
          provider: model, turns: [ChatTurn(role: "user", content: prompt)],
          selectedModel: model.model
        ) { _ in }
        try Task.checkCancellation()
        let title = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var thread = conversation
        thread.title = String(title.prefix(60))
        try AppDatabase.shared.save(thread)
        conversation = thread
        refreshHeader()
      } catch { if !Task.isCancelled { showError(error.localizedDescription) } }
    }
    updateSendButtonState()
  }

  func requestSuggestions() {
    guard ChatPreferences.flag("chat.suggestions"), let last = cachedMessages.last,
      last.role == "assistant"
    else { return }
    let model = ModelPurpose.suggestions.provider ?? ModelPurpose.quick.provider ?? provider
    let prompt = PromptTemplate.suggestions.render([
      "content": recentContext(), "locale": Locale.preferredLanguages.first ?? "zh-CN",
    ])
    let client = client
    suggestionTask = Task { [weak self] in
      do {
        let reply = try await client.stream(
          provider: model, turns: [ChatTurn(role: "user", content: prompt)],
          selectedModel: model.model
        ) { _ in }
        guard let self, !Task.isCancelled, last.id == self.cachedMessages.last?.id, !self.busy
        else { return }
        self.suggestions = reply.text.split(whereSeparator: \.isNewline).prefix(3).map {
          String($0)
        }
        self.renderSavedMessages()
      } catch { return }
    }
  }

  func recognizeImage(_ data: Data) {
    guard !busy, let image = UIImage(data: data) else { return }
    guard let model = ModelPurpose.ocr.provider else {
      do {
        let text = try DocumentOCR.recognize(image)
        if text.isEmpty {
          notice("未识别到文字")
          return
        }
        inputViewBox.insertText(text)
        textViewDidChange(inputViewBox)
      } catch { notice("识别失败", error.localizedDescription) }
      return
    }
    confirm("发送图片至 \(model.name) 识别文字？", button: "识别") { [weak self] in
      guard let self else { return }
      let input = StoredChatPayload(
        format: "rikkars-chat-v1", text: PromptTemplate.ocr.text,
        imageJPEGBase64: [data.base64EncodedString()])
      self.draftTask = Task {
        defer {
          self.draftTask = nil
          self.updateSendButtonState()
        }
        do {
          let result = try await self.client.stream(
            provider: model, turns: [ChatTurn(role: "user", content: input.requestContent)],
            selectedModel: model.model
          ) { _ in }
          try Task.checkCancellation()
          self.inputViewBox.insertText(result.text)
          self.textViewDidChange(self.inputViewBox)
        } catch { if !Task.isCancelled { self.notice("识别失败", error.localizedDescription) } }
      }
      self.updateSendButtonState()
    }
  }
}
