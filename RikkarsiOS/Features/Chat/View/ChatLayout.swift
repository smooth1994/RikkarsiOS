import PhotosUI
import SnapKit
import UIKit

extension ChatViewController {
  var useWebSearch: Bool { assistant?.webSearch ?? ChatPreferences.flag("chat.search") }

  func toggleWebSearch() {
    let enabled = !useWebSearch
    if var item = assistant {
      item.webSearch = enabled
      do {
        try AppDatabase.shared.save(item)
        assistant = item
      } catch {
        showError(error.localizedDescription)
        return
      }
    } else {
      UserDefaults.standard.set(enabled, forKey: "chat.search")
    }
    refreshHeader()
  }

  func buildChat() {
    backdrop.contentMode = .scaleAspectFill
    backdrop.clipsToBounds = true
    view.addSubview(backdrop)
    backdrop.snp.makeConstraints { $0.edges.equalToSuperview() }
    reloadImages()
    let drawer = UI.button("line.3.horizontal", "打开会话抽屉", id: "chat.drawer", side: 48, size: 21) {
      [weak self] in self?.openDrawer()
    }
    let preview = UI.button("list.bullet", "对话预览", id: "chat.preview", side: 48, size: 20) {
      [weak self] in self?.togglePreview()
    }
    let newChat = UI.button("plus.bubble", "新建对话", id: "home.newConversation", side: 48, size: 20) {
      [weak self] in self?.startNew()
    }
    retryButton = UI.button("arrow.clockwise", "重试", id: "chat.retry", side: 36) { [weak self] in
      self?.retryLastRequest()
    }
    retryButton.isHidden = true
    let heading = UI.stack([titleLabel, subtitleLabel], spacing: 3)
    heading.isUserInteractionEnabled = true
    heading.addGestureRecognizer(
      UITapGestureRecognizer(target: self, action: #selector(renameChat)))
    heading.addGestureRecognizer(
      UILongPressGestureRecognizer(target: self, action: #selector(headerHeld)))
    [titleLabel, subtitleLabel].forEach {
      $0.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    barButtons = [drawer, preview, newChat, retryButton]
    let items = UI.stack(
      [drawer, heading, retryButton, preview, newChat], axis: .horizontal, spacing: 0)
    items.setCustomSpacing(10, after: drawer)
    topBar.addSubview(items)
    view.addSubview(topBar)
    topBar.snp.makeConstraints {
      $0.top.leading.trailing.equalTo(view.safeAreaLayoutGuide)
      $0.height.equalTo(64)
    }
    items.snp.makeConstraints {
      $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 8, left: 4, bottom: 8, right: 4))
    }

    transcriptScrollView.alwaysBounceVertical = true
    transcriptScrollView.keyboardDismissMode = .interactive
    transcriptScrollView.showsVerticalScrollIndicator = false
    messageStack.axis = .vertical
    messageStack.spacing = 12
    transcriptScrollView.addSubview(messageStack)
    view.addSubview(transcriptScrollView)
    view.addSubview(composer)
    composer.layer.cornerRadius = 20
    composer.layer.borderWidth = 1
    composer.clipsToBounds = true
    composer.snp.makeConstraints {
      $0.leading.trailing.equalTo(view.safeAreaLayoutGuide).inset(8)
      $0.bottom.equalTo(view.keyboardLayoutGuide.snp.top).offset(-8)
    }
    transcriptScrollView.snp.makeConstraints {
      $0.top.equalTo(topBar.snp.bottom)
      $0.leading.trailing.equalTo(view.safeAreaLayoutGuide)
      $0.bottom.equalTo(composer.snp.top)
    }
    messageStack.snp.makeConstraints {
      $0.edges.equalTo(transcriptScrollView.contentLayoutGuide).inset(
        UIEdgeInsets(top: 16, left: 16, bottom: 32, right: 16))
      $0.width.equalTo(transcriptScrollView.frameLayoutGuide).offset(-32)
    }
    composer.addSubview(chrome)
    chrome.snp.makeConstraints {
      $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 4, left: 8, bottom: 5, right: 8))
    }
    queuePanel.isHidden = true
    chrome.addArrangedSubview(queuePanel)
    let attachments = UI.horizontalScroll(attachmentBar, height: 46)
    attachments.isHidden = true
    chrome.addArrangedSubview(attachments)

    inputViewBox.font = .systemFont(ofSize: 16)
    inputViewBox.isScrollEnabled = false
    inputViewBox.delegate = self
    inputViewBox.backgroundColor = .clear
    inputViewBox.textContainerInset = UIEdgeInsets(top: 16, left: 11, bottom: 16, right: 6)
    inputViewBox.accessibilityIdentifier = "chat.composer"
    inputViewBox.accessibilityLabel = "输入消息与AI聊天"
    inputViewBox.snp.makeConstraints {
      self.inputHeightConstraint = $0.height.equalTo(minimumComposerTextHeight).constraint
    }
    inputPlaceholder.text = "输入消息与AI聊天"
    inputPlaceholder.font = inputViewBox.font
    inputViewBox.addSubview(inputPlaceholder)
    inputPlaceholder.snp.makeConstraints { $0.top.leading.equalToSuperview().inset(16) }
    expandButton = UI.button(
      "arrow.up.left.and.arrow.down.right", "全屏编辑", id: "chat.expand", side: 38
    ) { [weak self] in self?.expandDraft() }
    expandButton.isHidden = true
    let quick = UI.button("bolt", "快捷消息", id: "chat.quick", side: 34) { [weak self] in
      self?.quickMessages()
    }
    quick.isHidden = TextLibrary.load("quick").isEmpty
    chrome.addArrangedSubview(
      UI.stack([quick, inputViewBox, expandButton], axis: .horizontal, spacing: 0))

    modelButton = UI.button("cube", "选择模型", id: "chat.model", side: 40) { [weak self] in
      self?.pickModel()
    }
    searchButton = UI.button("globe", "联网搜索", id: "chat.search", side: 36) { [weak self] in
      self?.toggleWebSearch()
    }
    reasoningButton = UI.button("brain", "推理强度", id: "chat.reasoning", side: 36) { [weak self] in
      self?.pickReasoning()
    }
    draftButton = UI.button("wand.and.stars", "生成回复草稿", id: "chat.draft", side: 34, size: 18) {
      [weak self] in self?.generateDraft()
    }
    attachButton.setImage(UI.icon("plus", 21), for: .normal)
    attachButton.accessibilityIdentifier = "chat.attach"
    attachButton.accessibilityLabel = "更多选项"
    attachButton.addTarget(self, action: #selector(moreOptions), for: .touchUpInside)
    voiceButton.setImage(UI.icon("mic", 19), for: .normal)
    voiceButton.accessibilityIdentifier = "chat.voiceInput"
    voiceButton.accessibilityLabel = "语音输入"
    voiceButton.addTarget(self, action: #selector(toggleVoiceInput), for: .touchUpInside)
    [voiceButton, attachButton].forEach { button in
      button.snp.makeConstraints { $0.width.height.equalTo(34) }
    }
    sendButton.accessibilityIdentifier = "chat.send"
    sendButton.layer.cornerRadius = 16
    sendButton.addTarget(self, action: #selector(send), for: .touchUpInside)
    sendButton.addGestureRecognizer(
      UILongPressGestureRecognizer(target: self, action: #selector(sendOnly)))
    sendButton.snp.makeConstraints { $0.width.height.equalTo(32) }
    let left = UI.horizontalScroll(
      UI.stack([modelButton, searchButton, reasoningButton], axis: .horizontal, spacing: 2),
      height: 40)
    queueButton = UI.button("text.badge.plus", "加入队列", id: "chat.enqueue", side: 32) {
      [weak self] in self?.enqueue()
    }
    let toolbar = UI.stack(
      [left, draftButton, attachButton, voiceButton, queueButton, sendButton], axis: .horizontal,
      spacing: 4)
    toolbar.isLayoutMarginsRelativeArrangement = true
    toolbar.layoutMargins = .init(top: 0, left: 4, bottom: 0, right: 4)
    chrome.addArrangedSubview(toolbar)
    for side in [UIRectEdge.left, .right] {
      let swipe = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeSwipe))
      swipe.edges = side
      view.addGestureRecognizer(swipe)
    }
    applyChatAppearance()
  }

  func applyChatAppearance() {
    view.backgroundColor = Ink.surface
    view.tintColor = Ink.primary
    composer.backgroundColor = Ink.surfaceContainerLow
    composer.layer.borderColor =
      Ink.outlineVariant.withAlphaComponent(0.6).resolvedColor(with: traitCollection).cgColor
    titleLabel.textColor = Ink.onSurface
    subtitleLabel.textColor = Ink.onSurfaceVariant
    inputViewBox.textColor = Ink.onSurface
    inputPlaceholder.textColor = Ink.onSurfaceVariant
    inputViewBox.returnKeyType = ChatPreferences.flag("chat.sendOnEnter") ? .send : .default
    (barButtons + [attachButton, voiceButton, modelButton, expandButton, draftButton]).forEach {
      $0.tintColor = Ink.onSurface
    }
    if let row = chrome.arrangedSubviews[2] as? UIStackView {
      row.arrangedSubviews.first?.isHidden = TextLibrary.load("quick").isEmpty
    }
  }

  func refreshHeader() {
    titleLabel.text = conversation.title.isEmpty ? "新聊天" : conversation.title
    let capabilities = ModelCapabilities.load(provider)
    subtitleLabel.text =
      isCompressingContext
      ? "正在压缩上下文…"
      : (provider.id.isEmpty
        ? "选择模型" : "\(assistant?.name ?? "默认助手") / \(capabilities.displayName) (\(provider.name))")
    subtitleLabel.isHidden = provider.id.isEmpty && !isCompressingContext
    modelButton.setImage(
      provider.id.isEmpty ? UI.icon("cube", 20) : UI.logo(provider.model, size: 24), for: .normal)
    modelButton.accessibilityValue = provider.model
    let search = useWebSearch
    searchButton.tintColor = search ? Ink.primary : Ink.onSurface
    searchButton.backgroundColor = search ? Ink.primaryContainer : .clear
    searchButton.layer.cornerRadius = 18
    searchButton.accessibilityValue = search ? "已启用" : "已关闭"
    reasoningButton.isHidden = !capabilities.reasoning
    reasoningButton.tintColor =
      UserDefaults.standard.string(forKey: "reasoning." + provider.id) == nil
      ? Ink.onSurface : Ink.primary
  }

  func refreshAttachments() {
    attachmentBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for (index, data) in pendingImages.enumerated() {
      let preview = UIButton(type: .custom)
      preview.setImage(UIImage(data: data), for: .normal)
      preview.imageView?.contentMode = .scaleAspectFill
      preview.clipsToBounds = true
      preview.layer.cornerRadius = 8
      preview.snp.makeConstraints { $0.width.height.equalTo(44) }
      preview.accessibilityLabel = "图片 \(index + 1)"
      preview.showsMenuAsPrimaryAction = true
      preview.menu = UIMenu(children: [
        UIAction(title: "识别文字", image: UI.icon("text.viewfinder")) { [weak self] _ in
          self?.recognizeImage(data)
        },
        UIAction(title: "移除图片", image: UI.icon("trash"), attributes: .destructive) {
          [weak self] _ in
          guard let self, self.pendingImages.indices.contains(index) else { return }
          self.pendingImages.remove(at: index)
          self.refreshAttachments()
        },
      ])
      attachmentBar.addArrangedSubview(preview)
    }
    for (index, item) in pendingMedia.enumerated() {
      attachmentBar.addArrangedSubview(
        UI.pill(String(item.name.prefix(20)), symbol: "xmark") { [weak self] in
          self?.pendingMedia.remove(at: index)
          self?.refreshAttachments()
        })
    }
    for (index, text) in pendingDocumentContext.enumerated() {
      let chip = UI.pill(String(text.prefix(while: { !$0.isNewline }).prefix(20)), symbol: "xmark")
      { [weak self] in
        self?.pendingDocumentContext.remove(at: index)
        self?.refreshAttachments()
      }
      attachmentBar.addArrangedSubview(chip)
    }
    chrome.arrangedSubviews[1].isHidden = attachmentBar.arrangedSubviews.isEmpty
    updateSendButtonState()
  }

  func updateSendButtonState() {
    let generating = sendingTask != nil
    let filled =
      !inputViewBox.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || !pendingImages.isEmpty || !pendingMedia.isEmpty || !pendingDocumentContext.isEmpty
    queueButton.isHidden = !filled || !generating || isProcessingAttachments
    sendButton.isEnabled = generating || (!busy && filled)
    sendButton.accessibilityLabel = generating ? "停止生成" : "发送"
    sendButton.setImage(UI.icon(generating ? "stop.fill" : "arrow.up", 17), for: .normal)
    sendButton.backgroundColor =
      generating
      ? Ink.errorContainer : sendButton.isEnabled ? Ink.primary : Ink.surfaceContainerHigh
    sendButton.tintColor =
      generating
      ? Ink.onErrorContainer
      : sendButton.isEnabled ? Ink.onPrimary : Ink.onSurface.withAlphaComponent(0.45)
    modelButton.isEnabled = !busy && queue.isEmpty
    draftButton.isEnabled =
      draftTask != nil || (!busy && cachedMessages.contains { $0.role == "assistant" })
    draftButton.setImage(UI.icon(draftTask == nil ? "wand.and.stars" : "xmark", 18), for: .normal)
    attachButton.isEnabled = !isProcessingAttachments
  }

  @objc func edgeSwipe(_ gesture: UIScreenEdgePanGestureRecognizer) {
    if gesture.state == .recognized, abs(gesture.translation(in: view).x) > 24 {
      openDrawer(right: gesture.edges == .right)
    }
  }

  @objc func headerHeld(_ gesture: UILongPressGestureRecognizer) {
    if gesture.state == .began { openDrawer(right: true) }
  }

  @objc func sendOnly(_ gesture: UILongPressGestureRecognizer) {
    if gesture.state == .began && !busy { submit(generate: false) }
  }

  @objc func renameChat() {
    guard !cachedMessages.isEmpty else {
      notice("请先聊天再编辑标题吧")
      return
    }
    choose(
      "对话标题",
      options: [
        ("编辑标题", { [weak self] in self?.editTitle() }),
        ("总结标题", { [weak self] in self?.summarizeTitle() }),
      ])
  }
  func editTitle() {
    ask("编辑标题", value: conversation.title) { [weak self] title in
      guard let self, !title.isEmpty else { return }
      var thread = self.conversation
      thread.title = title
      do {
        try AppDatabase.shared.save(thread)
        self.conversation = thread
        self.refreshHeader()
      } catch { self.showError(error.localizedDescription) }
    }
  }

  func startNew(assistant: AssistantRecord? = nil) {
    guard !busy else {
      notice("请先停止当前任务")
      return
    }
    confirmSwitch { [weak self] in
      if let assistant { UserDefaults.standard.set(assistant.id, forKey: "chat.assistant") }
      self?.navigationController?.setViewControllers(
        [Self.newChat(assistant: assistant)], animated: false)
    }
  }

  func confirmSwitch(_ action: @escaping () -> Void) {
    let presenter = navigationController?.topViewController ?? self
    guard !busy else {
      presenter.notice("请先停止当前任务")
      return
    }
    let isNew = !isPersisted
    let proceed = { [weak self] in
      if let self, isNew { ChatPreferences.removeConversationSettings(self.conversation.id) }
      action()
    }
    if (isNew
      && (!inputViewBox.text.isEmpty || overridePrompt != nil || assistantAvatar != nil
        || backdrop.image != nil))
      || !pendingMedia.isEmpty || !pendingDocumentContext.isEmpty || !pendingImages.isEmpty
      || !queue.isEmpty
    {
      presenter.confirm(
        "切换会话并放弃未保存的内容？", detail: "未发送的附件、队列及新会话草稿会被清除。", button: "切换", action: proceed)
    } else {
      proceed()
    }
  }

  func openDrawer(right: Bool = false) {
    guard activeDrawer == nil else { return }
    view.endEditing(true)
    let drawer = ChatDrawer(chat: self, right: right)
    activeDrawer = drawer
    drawer.show()
  }

  func requireProvider() -> Bool {
    if !provider.id.isEmpty, !ChatPreferences.strings("providers.disabled").contains(provider.id),
      let latest = try? AppDatabase.shared.provider(id: provider.id)
    {
      provider = resolved(latest)
      refreshHeader()
      return true
    }
    pickModel()
    return false
  }

  func pickModel() {
    guard !busy else { return }
    let picker = ModelPicker(current: provider) { [weak self] selected in
      guard let self else { return }
      do {
        ChatPreferences.rememberModel(selected)
        self.provider = selected
        self.conversation.providerID = selected.id
        self.conversation.selectedModel = selected.model
        if self.isPersisted { try AppDatabase.shared.save(self.conversation) }
        self.refreshHeader()
      } catch { self.showError(error.localizedDescription) }
    }
    picker.configure = { [weak self] in self?.push(ProviderSettingsViewController()) }
    present(picker, animated: true)
  }

  func pickReasoning() {
    let key = "reasoning." + provider.id
    let items = [("默认", ""), ("低", "low"), ("中", "medium"), ("高", "high")]
    choose(
      "推理强度",
      options: items.map { name, value in
        (
          name,
          { [weak self] in
            UserDefaults.standard.set(value.isEmpty ? nil : value, forKey: key)
            self?.refreshHeader()
          }
        )
      }, at: reasoningButton)
  }

  @objc func moreOptions() {
    view.endEditing(true)
    let sheet = FileOptionsPage()
    sheet.chat = self
    present(sheet, animated: true)
  }

  func quickMessages() {
    let items = TextLibrary.load("quick")
    var choices: [(String, () -> Void)] = items.map { item in
      (
        item.name,
        { [weak self] in
          guard let self else { return }
          self.inputViewBox.insertText(item.prompt)
          self.textViewDidChange(self.inputViewBox)
        }
      )
    }
    choices.append(
      ("管理快捷消息", { [weak self] in self?.push(TextLibrary(key: "quick", title: "快捷消息")) }))
    choose("快捷消息", options: choices)
  }

  func expandDraft() {
    let editor = LongEditor(title: "编辑消息", text: inputViewBox.text) { [weak self] text in
      guard let self else { return }
      self.inputViewBox.text = text
      self.textViewDidChange(self.inputViewBox)
    }
    present(UINavigationController(rootViewController: editor), animated: true)
  }

  func generateDraft() {
    if let task = draftTask {
      task.cancel()
      return
    }
    guard !busy, requireProvider(),
      let last = cachedMessages.last(where: { $0.role == "assistant" })
    else { return }
    let original = inputViewBox.text ?? ""
    let prompt =
      "根据下面的助手消息和我的草稿，帮我拟一条自然的用户回复。只返回回复文本。\n助手消息\n\(displayContent(last.content))\n草稿\n\(original)"
    draftTask = Task { [weak self] in
      guard let self else { return }
      defer {
        self.draftTask = nil
        self.updateSendButtonState()
      }
      do {
        let quick = ModelPurpose.quick.provider ?? self.provider
        let result = try await self.client.stream(
          provider: quick, turns: [ChatTurn(role: "user", content: prompt)],
          selectedModel: quick.model
        ) { _ in }
        try Task.checkCancellation()
        if self.inputViewBox.text == original {
          self.inputViewBox.text = result.text
          self.textViewDidChange(self.inputViewBox)
        } else {
          self.notice("回复草稿", result.text)
        }
      } catch { if !Task.isCancelled { self.showError(error.localizedDescription) } }
    }
    updateSendButtonState()
  }
}

extension ChatViewController: PHPickerViewControllerDelegate, UIImagePickerControllerDelegate,
  UINavigationControllerDelegate
{
  func pickPhotos(video: Bool = false) {
    var config = PHPickerConfiguration()
    config.filter = video ? .videos : .images
    config.selectionLimit = video || pickingImage != nil ? 1 : 0
    config.selection = .ordered
    let picker = PHPickerViewController(configuration: config)
    picker.delegate = self
    present(picker, animated: true)
  }
  func takePhoto() {
    guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
      notice("此设备无法使用相机")
      return
    }
    let camera = UIImagePickerController()
    camera.sourceType = .camera
    camera.delegate = self
    present(camera, animated: true)
  }
  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
  ) {
    picker.dismiss(animated: true)
    if let image = info[.originalImage] as? UIImage { addImage(image) }
  }
  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    let destination = pickingImage
    pickingImage = nil
    guard !results.isEmpty else { return }
    isProcessingAttachments = true
    updateSendButtonState()
    Task {
      defer {
        isProcessingAttachments = false
        refreshAttachments()
      }
      var failures = 0
      for result in results {
        if destination == nil, result.itemProvider.hasItemConformingToTypeIdentifier("public.movie") {
          let movie: InlineMedia? = await withCheckedContinuation { continuation in
            result.itemProvider.loadFileRepresentation(forTypeIdentifier: "public.movie") { url, _ in
              continuation.resume(returning: url.flatMap { InlineMedia.shortMovie($0) })
            }
          }
          if let movie, provider.api == .google || (provider.astraVideo && pendingMedia.isEmpty) {
            pendingMedia.append(movie)
          } else {
            notice("请检查当前模型和附件。Astra 每条消息限一个视频，支持 14 MB 内的 MP4、MOV 或 M4V。")
          }
          continue
        }
        let image: UIImage? = await withCheckedContinuation { continuation in
          result.itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
            continuation.resume(returning: object as? UIImage)
          }
        }
        guard let image else {
          failures += 1
          continue
        }
        if let destination {
          do {
            try destination.write(image, id: conversation.id)
            reloadImages()
            renderSavedMessages()
          } catch { failures += 1 }
        } else if let data = image.jpegData(compressionQuality: 0.72), data.count <= 8_388_608 {
          pendingImages.append(data)
        } else {
          failures += 1
        }
      }
      if failures > 0 { notice("有 \(failures) 张图片过大或无法读取") }
    }
  }
  func addImage(_ image: UIImage) {
    guard let data = image.jpegData(compressionQuality: 0.72), data.count <= 8_388_608 else {
      notice("图片过大，无法添加")
      return
    }
    pendingImages.append(data)
    refreshAttachments()
  }
}
