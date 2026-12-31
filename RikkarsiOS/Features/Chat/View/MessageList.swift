import AVFoundation
import AVKit

extension ChatViewController {
  static func videoLinks(_ text: String) -> [URL] {
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
    return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
      guard let url = match.url, url.scheme?.lowercased() == "https", url.host != nil,
        url.user == nil, url.password == nil, ["mp4", "mov", "m4v", "m3u8"].contains(url.pathExtension.lowercased()) else { return nil }
      return url
    }
  }
}
import SnapKit
import UIKit

extension ChatViewController {
  func visibleTurns(_ messages: [MessageRecord], summary: ConversationSummaryRecord?) -> [ChatTurn]
  {
    let prefix =
      waitingForRegeneration.flatMap { target in messages.firstIndex { $0.id == target.id } }
      ?? messages.count
    return messages.prefix(prefix).filter { item in
      infoByID[item.id]?.hidden != true && item.createdAt > (summary?.coveredThrough ?? -.infinity)
    }.map(OpenAICompatibleClient.storedTurn)
  }

  func saveReply(_ response: ChatCompletionResult) throws {
    var item =
      waitingForRegeneration
      ?? MessageRecord(
        id: UUID().uuidString, conversationID: conversation.id, role: "assistant",
        content: response.text, createdAt: Date().timeIntervalSince1970)
    var info = infoByID[item.id] ?? MessageInfo()
    if waitingForRegeneration != nil {
      if info.alternatives.isEmpty { info.alternatives = [item.content] }
      info.snapshot()
      info.alternatives.append(response.text)
      info.selectedIndex = info.alternatives.count - 1
      info.translation = nil
      item.content = response.text
    }
    info.model = provider.model
    info.reportedModel = response.model
    info.tokens = response.tokens
    info.reasoning = response.reasoning.isEmpty ? nil : response.reasoning
    try AppDatabase.shared.storeMessage(item, info: info, replace: waitingForRegeneration != nil)
  }

  func renderSavedMessages() {
    let db = AppDatabase.shared
    do {
      cachedMessages = try db.messages(for: conversation.id)
      infoByID = try db.messageInfo(for: conversation.id)
    } catch {
      showError(error.localizedDescription)
      return
    }
    previewList?.refresh()
    messageStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    liveBody = nil
    liveStatus = nil
    liveRow = nil
    if cachedMessages.isEmpty && liveStreamingStartedAt == nil {
      welcomePresenter.load(needsSetup: provider.id.isEmpty, shortcuts: TextLibrary.load("quick"),
                            showRecent: !isPersisted)
    }
    for item in cachedMessages {
      let row = messageRow(item)
      messageStack.addArrangedSubview(row)
    }
    if let start = liveStreamingStartedAt, provider.isImageModel {
      messageStack.addArrangedSubview(ImageProgressView(provider: provider, start: start))
    } else if liveStreamingStartedAt != nil {
      let stack = UI.stack(spacing: 5)
      stack.addArrangedSubview(authorHeader(user: false, model: provider.model))
      let status = UI.label("正在思考…", 14, color: Ink.onSurfaceVariant, lines: 0)
      status.accessibilityLabel = "正在思考"
      let body = makeRichTextView(renderMessageBody(liveStreamingText), inset: .zero)
      body.isHidden = liveStreamingText.isEmpty
      stack.addArrangedSubview(status)
      stack.addArrangedSubview(body)
      messageStack.addArrangedSubview(stack)
      liveRow = stack
      liveBody = body
      liveStatus = status
      if !liveStreamingText.isEmpty {
        status.isHidden = true
        status.accessibilityLabel = nil
      }
    }
    if let issue = imageIssue, sendingTask == nil {
      let recovery = UI.imageRecovery(issue, provider: provider) { [weak self] model in
        guard let self else { return }
        var selected = self.provider
        selected.model = model
        self.useModel(selected, recovering: true)
      } configure: { [weak self] in
        self?.push(ProviderSettingsViewController())
      } retry: { [weak self] in
        guard let self, !self.busy, self.provider.isImageModel else { return }
        self.lastRequestFailed = true
        self.retryLastRequest()
      }
      messageStack.addArrangedSubview(recovery)
    }
    if liveStreamingStartedAt == nil && !suggestions.isEmpty {
      for text in suggestions {
        let suggestion = UI.pill(text, symbol: "arrow.up.left") { [weak self] in
          guard let self else { return }
          self.inputViewBox.insertText(text)
          self.textViewDidChange(self.inputViewBox)
          self.inputViewBox.becomeFirstResponder()
        }
        suggestion.titleLabel?.numberOfLines = 0
        suggestion.contentHorizontalAlignment = .leading
        messageStack.addArrangedSubview(suggestion)
      }
    }
    refreshHeader()
    updateSendButtonState()
    transcriptRevision &+= 1
    let revision = transcriptRevision
    DispatchQueue.main.async { [weak self] in
      guard let self, self.transcriptRevision == revision else { return }
      self.view.layoutIfNeeded()
      if self.cachedMessages.isEmpty && self.liveStreamingStartedAt == nil {
        self.transcriptScrollView.setContentOffset(.zero, animated: false)
      } else if let target = self.jumpTarget,
        let index = self.cachedMessages.firstIndex(where: { $0.id == target })
      {
        self.jumpTarget = nil
        self.jump(to: index)
      } else {
        self.scrollTranscriptToBottom()
      }
    }
  }

  func appendToTranscript(_ text: String) {
    liveStreamingText += text
    guard liveRender == nil else { return }
    liveRender = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 40_000_000)
      guard let self, !Task.isCancelled, self.liveStreamingStartedAt != nil else { return }
      self.liveRender = nil
      let scroll = self.transcriptScrollView
      let follow =
        scroll.contentSize.height - scroll.bounds.height - scroll.contentOffset.y < 100
        && !scroll.isDragging
      self.liveStatus?.isHidden = !self.liveStreamingText.isEmpty
      if !self.liveStreamingText.isEmpty { self.liveStatus?.accessibilityLabel = nil }
      if ChatPreferences.flag("chat.showThinking", fallback: true), !self.liveReasoning.isEmpty {
        self.liveStatus?.text = self.liveReasoning
      }
      self.liveBody?.isHidden = self.liveStreamingText.isEmpty
      self.liveBody?.attributedText = self.renderMessageBody(self.liveStreamingText)
      if follow && ChatPreferences.flag("chat.autoScroll", fallback: true) {
        self.view.layoutIfNeeded()
        self.scrollTranscriptToBottom()
      }
    }
  }

  func authorHeader(user: Bool, model: String) -> UIView {
    let stack = UI.stack(axis: .horizontal, spacing: 8)
    if user {
      stack.addArrangedSubview(UIView())
      stack.addArrangedSubview(UI.label(ChatPreferences.nickname, 14, .medium))
      stack.addArrangedSubview(UI.avatar(ChatPreferences.nickname, side: 28))
    } else {
      if ChatPreferences.flag("chat.modelIcon", fallback: true) {
        let logo = UIImageView(image: assistantAvatar ?? UI.logo(model, size: 28))
        logo.contentMode = .scaleAspectFill
        logo.layer.cornerRadius = 14
        logo.clipsToBounds = true
        logo.tintColor = Ink.onSurface
        logo.snp.makeConstraints { $0.width.height.equalTo(28) }
        stack.addArrangedSubview(logo)
      }
      if ChatPreferences.flag("chat.modelName", fallback: true) {
        stack.addArrangedSubview(UI.label(model, 14, .medium, lines: 2))
      }
      stack.addArrangedSubview(UIView())
    }
    return stack
  }

  private func messageRow(_ item: MessageRecord) -> UIView {
    let user = item.role == "user"
    let info = infoByID[item.id] ?? MessageInfo()
    let row = UI.stack(spacing: 8)
    row.accessibilityIdentifier = "message." + item.id
    if info.hidden {
      row.alpha = 0.5
      row.addArrangedSubview(UI.label("已从上下文隐藏", 11, color: Ink.outline))
    }
    if item.role == "tool" {
      row.addArrangedSubview(UI.label("工具结果", 13, .medium, color: Ink.primary))
    } else if !user || ChatPreferences.flag("chat.userAvatar", fallback: true) {
      row.addArrangedSubview(authorHeader(user: user, model: info.model ?? provider.model))
    }
    if let thinking = info.reasoning, !thinking.isEmpty,
      ChatPreferences.flag("chat.showThinking", fallback: true)
    {
      let text = UI.label(thinking, 14, color: Ink.onSurfaceVariant, lines: 0)
      text.isHidden = ChatPreferences.flag("chat.foldThinking", fallback: true)
      let toggle = UI.pill("思考过程", symbol: "brain") { [weak text] in text?.isHidden.toggle() }
      row.addArrangedSubview(UI.stack([toggle, UIView()], axis: .horizontal))
      row.addArrangedSubview(text)
    }
    let picture = item.role == "assistant" ? StoredChatPayload.decode(item.content) : nil
    let bubble = user || ChatPreferences.flag("chat.assistantBubble")
    let text = makeRichTextView(
      renderMessageBody(picture?.displayText ?? item.content),
      inset: bubble ? UIEdgeInsets(top: 9, left: 12, bottom: 9, right: 12) : .zero)
    text.accessibilityIdentifier = "message.body." + item.role
    if bubble {
      text.layer.cornerRadius = 19
      text.layer.cornerCurve = .continuous
      text.backgroundColor = user ? Ink.primaryContainer : Ink.surfaceContainerHigh
    }
    if user {
      let wrap = UIView()
      wrap.addSubview(text)
      text.snp.makeConstraints {
        $0.top.bottom.trailing.equalToSuperview()
        $0.leading.greaterThanOrEqualToSuperview().inset(24)
        $0.width.lessThanOrEqualTo(wrap.snp.width).multipliedBy(0.9)
      }
      row.addArrangedSubview(wrap)
      if text.attributedText.length > 320 || text.text.filter({ $0.isNewline }).count > 8 {
        let expanded = expandedMessages.contains(item.id)
        text.textContainer.maximumNumberOfLines = expanded ? 0 : 6
        text.textContainer.lineBreakMode = expanded ? .byWordWrapping : .byTruncatingTail
        let toggle = UI.pill(expanded ? "收起" : "展开全文", symbol: expanded ? "chevron.up" : "chevron.down") {}
        toggle.addAction(UIAction { [weak self, weak text, weak toggle] _ in
          guard let self, let text else { return }
          let isOpen = self.expandedMessages.insert(item.id).inserted
          if !isOpen { self.expandedMessages.remove(item.id) }
          text.textContainer.maximumNumberOfLines = isOpen ? 0 : 6
          text.textContainer.lineBreakMode = isOpen ? .byWordWrapping : .byTruncatingTail
          text.invalidateIntrinsicContentSize()
          toggle?.configuration?.title = isOpen ? "收起" : "展开全文"
          toggle?.configuration?.image = UI.icon(isOpen ? "chevron.up" : "chevron.down", 14)
        }, for: .touchUpInside)
        toggle.accessibilityIdentifier = "message.expand"
        row.addArrangedSubview(UI.stack([UIView(), toggle], axis: .horizontal))
      }
    } else if let payload = picture, !payload.imageJPEGBase64.isEmpty {
      row.addArrangedSubview(text)
      for (index, encoded) in payload.imageJPEGBase64.enumerated() {
        guard let data = Data(base64Encoded: encoded), let image = UIImage(data: data) else { continue }
        let button = UIButton(type: .custom)
        button.accessibilityIdentifier = "message.image.\(index)"
        button.accessibilityLabel = "查看图片 \(index + 1)"
        button.layer.cornerRadius = 18
        button.layer.cornerCurve = .continuous
        button.clipsToBounds = true
        button.setImage(image, for: .normal)
        button.imageView?.contentMode = .scaleAspectFill
        button.addAction(UIAction { [weak self] _ in
          self?.withOriginals(payload) { chat, files in
            if let file = files[index] {
              chat.push(StudioPreview(file: file))
            } else {
              chat.push(StudioPreview(preview: image))
            }
          }
        }, for: .touchUpInside)
        let wrap = UIView()
        wrap.addSubview(button)
        button.snp.makeConstraints {
          $0.leading.top.bottom.equalToSuperview()
          $0.width.lessThanOrEqualToSuperview()
          $0.width.equalToSuperview().priority(998)
          $0.height.equalTo(button.snp.width).multipliedBy(image.size.height / max(1, image.size.width))
          $0.height.lessThanOrEqualTo(360)
        }
        row.addArrangedSubview(wrap)
      }
      let album = UI.pill("查看创作相册", symbol: "photo.on.rectangle") { [weak self] in
        let page = ImageGenerationViewController()
        page.showAlbum = true
        self?.push(page)
      }
      album.accessibilityIdentifier = "message.album"
      let edit = UI.pill("继续创作", symbol: "wand.and.stars", selected: true) { [weak self] in
        self?.withOriginals(payload) { chat, files in
          let page = ImageGenerationViewController()
          if chat.provider.isImageModel { page.initialModel = chat.provider }
          if let file = files[0], let data = await ImageService.referenceJPEG(at: file) {
            page.initialImages = [data]
          } else if let encoded = payload.imageJPEGBase64.first, let data = Data(base64Encoded: encoded) {
            page.initialImages = [data]
          }
          if chat.navigationController?.topViewController === chat { chat.push(page) }
        }
      }
      edit.accessibilityIdentifier = "message.remix"
      row.addArrangedSubview(UI.stack([edit, album, UIView()], axis: .horizontal))
    } else if item.role == "assistant", RichReply.needsRender(item.content),
      StoredAgentToolCallsPayload.decode(item.content) == nil
    {
      let rich = RichReply(item.content, fontSize: syntaxFont.pointSize, fallback: text)
      rich.didResize = { [weak self] in
        guard let self else { return }
        let scroll = self.transcriptScrollView
        let follow = scroll.contentSize.height - scroll.bounds.height - scroll.contentOffset.y < 80
        self.view.layoutIfNeeded()
        if follow && !scroll.isDragging { self.scrollTranscriptToBottom() }
      }
      row.addArrangedSubview(rich)
    } else {
      row.addArrangedSubview(text)
    }
    if item.role == "assistant", picture == nil {
      for url in Self.videoLinks(item.content).prefix(5) {
        let play = UI.pill("播放视频 · " + (url.host ?? ""), symbol: "play.circle") { [weak self] in
          let screen = AVPlayerViewController()
          screen.player = AVPlayer(url: url)
          self?.present(screen, animated: true) { screen.player?.play() }
        }
        row.addArrangedSubview(play)
      }
    }
    if let translation = info.translation {
      row.addArrangedSubview(UI.label(translation, 15, color: Ink.onSurfaceVariant, lines: 0))
    }
    if sendingTask == nil || cachedMessages.last?.id != item.id {
      row.addArrangedSubview(messageActions(item, info))
    }
    if let count = info.tokens, ChatPreferences.flag("chat.tokens", fallback: true) {
      let countLabel = UI.label("Tokens: \(count)", 11, color: Ink.outline)
      countLabel.textAlignment = .right
      row.addArrangedSubview(countLabel)
    }
    return row
  }

  private func withOriginals(_ picture: StoredChatPayload,
                             action: @escaping (ChatViewController, [Int: URL]) async -> Void) {
    let names = picture.studioFiles ?? []
    Task { [weak self] in
      let urls = await StudioStore.shared.originals(for: names)
      guard let self, self.navigationController?.topViewController === self,
        self.viewIfLoaded?.window != nil, self.presentedViewController == nil else { return }
      var indexed = [Int: URL]()
      for (index, name) in names.enumerated() { indexed[index] = urls[name] }
      await action(self, indexed)
    }
  }

  private func messageActions(_ item: MessageRecord, _ info: MessageInfo) -> UIView {
    let user = item.role == "user"
    let actions = UI.stack(axis: .horizontal, spacing: 6)
    if user { actions.addArrangedSubview(UIView()) }
    func action(_ name: String, _ symbol: String, _ handler: @escaping (ChatViewController) -> Void)
    {
      let button = UI.button(symbol, name, side: 32, size: 15) { [weak self] in
        if let self { handler(self) }
      }
      button.tintColor = Ink.onSurfaceVariant
      actions.addArrangedSubview(button)
    }
    let picture = item.role == "assistant" ? StoredChatPayload.decode(item.content) : nil
    if let picture, !picture.imageJPEGBase64.isEmpty {
      action("分享图片", "square.and.arrow.up") { chat in
        chat.withOriginals(picture) { chat, files in
          let images = picture.imageJPEGBase64.enumerated().compactMap { index, value -> Any? in
            if let file = files[index] { return file }
            return Data(base64Encoded: value).flatMap { UIImage(data: $0) }
          }
          if !images.isEmpty { chat.share(images) }
        }
      }
    } else {
      action("复制", "doc.on.doc") { UIPasteboard.general.string = $0.displayContent(item.content) }
    }
    if item.role != "tool" && StoredAgentToolCallsPayload.decode(item.content) == nil {
      action("重新生成", "arrow.clockwise") { $0.regenerate(item) }
    }
    if item.role == "assistant", picture == nil {
      action("朗读", "speaker.wave.2") { chat in
        if chat.speechSynthesizer.isSpeaking {
          chat.speechSynthesizer.stopSpeaking(at: .immediate)
        } else {
          chat.speakText(chat.displayContent(item.content))
        }
      }
      action("翻译", "character.book.closed") { $0.translate(item) }
    }
    action("更多选项", "ellipsis") { $0.messageOptions(item, info) }
    if info.alternatives.count > 1 {
      action("上一版", "chevron.left") { $0.selectReply(item, info, offset: -1) }
      actions.addArrangedSubview(UI.label("\(info.selectedIndex+1)/\(info.alternatives.count)", 11))
      action("下一版", "chevron.right") { $0.selectReply(item, info, offset: 1) }
    }
    if !user { actions.addArrangedSubview(UIView()) }
    if ChatPreferences.flag("chat.showDate") {
      actions.addArrangedSubview(
        UI.label(
          Date(timeIntervalSince1970: item.createdAt).formatted(date: .omitted, time: .shortened),
          10, color: Ink.outline))
    }
    return actions
  }

  func regenerate(_ item: MessageRecord) {
    guard !busy, requireProvider() else { return }
    if item.role == "user" {
      confirm("重新生成", detail: "将保留原聊天，并从这条消息创建分支。") { [weak self] in
        guard let self else { return }
        if let next = self.openBranch(through: item.id) {
          next.loadViewIfNeeded()
          next.startConversationRequest()
        }
      }
    } else {
      waitingForRegeneration = item
      startConversationRequest()
    }
  }

  func selectReply(_ item: MessageRecord, _ info: MessageInfo, offset: Int) {
    guard !busy, !info.alternatives.isEmpty else { return }
    var updated = info
    guard let content = updated.selectVersion(offset: offset) else { return }
    var message = item
    message.content = content
    updateMessage(message, updated)
  }

  func updateMessage(_ item: MessageRecord, _ info: MessageInfo) {
    do {
      try AppDatabase.shared.storeMessage(item, info: info, replace: true)
      renderSavedMessages()
    } catch { showError(error.localizedDescription) }
  }

  func messageOptions(_ item: MessageRecord, _ info: MessageInfo) {
    guard !busy else { return }
    var actions: [(String, () -> Void)] = []
    let text = displayContent(item.content)
    let tool = item.role == "tool" || StoredAgentToolCallsPayload.decode(item.content) != nil
    if !tool {
      actions.append(
        (
          "编辑消息",
          { [weak self] in
            let editor = LongEditor(
              title: "编辑消息", text: StoredChatPayload.decode(item.content)?.text ?? text
            ) { [weak self] updated in
              guard !updated.isEmpty else { return }
              var message = item
              if let original = StoredChatPayload.decode(item.content) {
                let payload = StoredChatPayload(
                  format: original.format, text: updated, imageJPEGBase64: original.imageJPEGBase64,
                  media: original.media, studioFiles: original.studioFiles)
                guard let data = try? JSONEncoder().encode(payload) else { return }
                message.content = String(decoding: data, as: UTF8.self)
              } else {
                message.content = updated
              }
              var metadata = info
              if !metadata.alternatives.isEmpty {
                metadata.alternatives[metadata.selectedIndex] = message.content
              }
              metadata.translation = nil
              self?.updateMessage(message, metadata)
            }
            self?.present(UINavigationController(rootViewController: editor), animated: true)
          }
        ))
      actions.append(
        (
          info.hidden ? "加入上下文" : "从上下文隐藏",
          { [weak self] in
            var updated = info
            updated.hidden.toggle()
            self?.updateMessage(item, updated)
          }
        ))
    }
    if item.role == "user" {
      actions.append(("创建分支", { [weak self] in self?.openBranch(through: item.id) }))
    }
    actions.append(
      (
        info.favorite ? "取消收藏" : "添加收藏",
        { [weak self] in
          var updated = info
          updated.favorite.toggle()
          self?.updateMessage(item, updated)
        }
      ))
    actions.append(("分享", { [weak self] in self?.share([text]) }))
    if let model = info.model {
      actions.append(
        (
          "模型信息",
          { [weak self] in
            self?.notice("模型信息", "请求模型\n\(model)\n\n服务返回的模型标识\n\(info.reportedModel ?? "未提供")")
          }
        ))
    }
    if !tool {
      actions.append(
        (
          "删除消息",
          { [weak self] in
            self?.confirm("删除此消息？", button: "删除") { [weak self] in
              do {
                try AppDatabase.shared.removeMessages([item], in: item.conversationID)
                self?.renderSavedMessages()
              } catch { self?.showError(error.localizedDescription) }
            }
          }
        ))
    }
    choose("消息操作", options: actions)
  }

  func translate(_ item: MessageRecord) {
    var choices: [(String, () -> Void)] = ["简体中文", "英语", "日语", "韩语", "法语", "德语", "西班牙语"].map {
      language in
      (
        language,
        { [weak self] in
          guard let self, !self.busy, self.requireProvider() else { return }
          self.draftTask = Task {
            defer {
              self.draftTask = nil
              self.updateSendButtonState()
            }
            do {
              let translator = ModelPurpose.translation.provider ?? self.provider
              let result = try await self.client.stream(
                provider: translator,
                turns: [
                  ChatTurn(
                    role: "user",
                    content: PromptTemplate.translation.render([
                      "source_text": self.displayContent(item.content), "source_lang": "自动检测",
                      "target_lang": language,
                    ]))
                ], selectedModel: translator.model
              ) { _ in }
              try Task.checkCancellation()
              var info = self.infoByID[item.id] ?? MessageInfo()
              info.translation = result.text
              self.updateMessage(item, info)
            } catch { if !Task.isCancelled { self.showError(error.localizedDescription) } }
          }
          self.updateSendButtonState()
        }
      )
    }
    if var info = infoByID[item.id], info.translation != nil {
      info.translation = nil
      choices.append(("清除翻译", { [weak self] in self?.updateMessage(item, info) }))
    }
    choose("翻译", options: choices)
  }

  func togglePreview() {
    if let previewList {
      previewList.removeFromSuperview()
      self.previewList = nil
      return
    }
    view.endEditing(true)
    let preview = ChatPreview(chat: self)
    view.addSubview(preview)
    preview.snp.makeConstraints { $0.edges.equalTo(transcriptScrollView) }
    previewList = preview
  }

  func jump(to index: Int) {
    if previewList != nil { togglePreview() }
    guard messageStack.arrangedSubviews.indices.contains(index) else { return }
    let row = messageStack.arrangedSubviews[index]
    transcriptScrollView.scrollRectToVisible(
      row.convert(row.bounds, to: transcriptScrollView).insetBy(dx: 0, dy: -12), animated: true)
  }
}

@MainActor
final class ChatPreview: UIView, UITableViewDelegate, UITableViewDataSource {
  private weak var chat: ChatViewController?
  private let list = UITableView()
  private var matches: [Int] = []
  private lazy var field = UI.search("搜索", target: self, action: #selector(refresh))

  init(chat: ChatViewController) {
    self.chat = chat
    super.init(frame: .zero)
    backgroundColor = Ink.surface
    list.backgroundColor = .clear
    list.delegate = self
    list.dataSource = self
    list.keyboardDismissMode = .onDrag
    addSubview(field)
    addSubview(list)
    field.snp.makeConstraints { $0.top.leading.trailing.equalToSuperview().inset(14) }
    list.snp.makeConstraints {
      $0.top.equalTo(field.snp.bottom).offset(8)
      $0.leading.trailing.bottom.equalToSuperview()
    }
    refresh()
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc func refresh() {
    guard let chat else { return }
    let query = field.text ?? ""
    matches = chat.cachedMessages.indices.filter {
      query.isEmpty
        || chat.displayContent(chat.cachedMessages[$0].content).localizedCaseInsensitiveContains(
          query)
    }
    list.reloadData()
  }
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    matches.count
  }
  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
    guard let chat, chat.cachedMessages.indices.contains(matches[indexPath.row]) else {
      return cell
    }
    let item = chat.cachedMessages[matches[indexPath.row]]
    cell.backgroundColor = .clear
    cell.textLabel?.text = chat.displayContent(item.content)
    cell.textLabel?.numberOfLines = 3
    cell.detailTextLabel?.text =
      item.role == "user"
      ? ChatPreferences.nickname : chat.infoByID[item.id]?.model ?? chat.provider.model
    cell.detailTextLabel?.textColor = Ink.primary
    return cell
  }
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    chat?.jump(to: matches[indexPath.row])
  }
}
