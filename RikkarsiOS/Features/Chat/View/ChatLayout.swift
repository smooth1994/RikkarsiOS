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
    let drawer = UI.button("sidebar.left", "打开会话抽屉", id: "chat.drawer", side: 44, size: 19) {
      [weak self] in self?.openDrawer()
    }
    let preview = UI.button("list.bullet", "对话预览", id: "chat.preview", side: 44, size: 19) {
      [weak self] in self?.togglePreview()
    }
    let newChat = UI.button("square.and.pencil", "新建对话", id: "home.newConversation", side: 44, size: 19) {
      [weak self] in self?.newConversationTapped()
    }
    retryButton = UI.button("arrow.clockwise", "重试", id: "chat.retry", side: 36) { [weak self] in
      self?.retryLastRequest()
    }
    retryButton.isHidden = true
    let heading = UI.stack([titleLabel, subtitleLabel], spacing: 3)
    heading.isUserInteractionEnabled = true
    heading.addGestureRecognizer(
      UITapGestureRecognizer(target: self, action: #selector(openHeading)))
    heading.addGestureRecognizer(
      UILongPressGestureRecognizer(target: self, action: #selector(headerHeld)))
    [titleLabel, subtitleLabel].forEach {
      $0.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    barButtons = [drawer, preview, newChat, retryButton]
    let items = UI.stack(
      [drawer, heading, retryButton, preview, newChat], axis: .horizontal, spacing: 0)
    [drawer, newChat].forEach { UI.card($0, radius: 22) }
    items.setCustomSpacing(14, after: drawer)
    items.setCustomSpacing(5, after: preview)
    topBar.addSubview(items)
    view.addSubview(topBar)
    topBar.snp.makeConstraints {
      $0.top.leading.trailing.equalTo(view.safeAreaLayoutGuide)
      $0.height.equalTo(64)
    }
    items.snp.makeConstraints {
      $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16))
    }

    transcriptScrollView.alwaysBounceVertical = true
    transcriptScrollView.keyboardDismissMode = .interactive
    transcriptScrollView.showsVerticalScrollIndicator = false
    messageStack.axis = .vertical
    messageStack.spacing = 22
    transcriptScrollView.addSubview(messageStack)
    view.addSubview(transcriptScrollView)
    view.addSubview(composer)
    UI.card(composer, radius: 26, elevated: true)
    composer.layer.borderWidth = 0.6
    composer.snp.makeConstraints {
      $0.centerX.equalTo(view.safeAreaLayoutGuide)
      $0.width.equalTo(view.safeAreaLayoutGuide).offset(-28).priority(999)
      $0.width.lessThanOrEqualTo(740)
      $0.bottom.equalTo(view.keyboardLayoutGuide.snp.top).offset(-9)
      $0.bottom.lessThanOrEqualTo(view.safeAreaLayoutGuide).offset(-9)
    }
    transcriptScrollView.snp.makeConstraints {
      $0.top.equalTo(topBar.snp.bottom)
      $0.centerX.equalTo(composer)
      $0.width.equalTo(composer).offset(28)
      $0.bottom.equalTo(composer.snp.top)
    }
    messageStack.snp.makeConstraints {
      $0.edges.equalTo(transcriptScrollView.contentLayoutGuide).inset(
        UIEdgeInsets(top: 12, left: 18, bottom: 24, right: 18))
      $0.width.equalTo(transcriptScrollView.frameLayoutGuide).offset(-36)
    }
    composer.addSubview(chrome)
    chrome.snp.makeConstraints {
      $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 4, left: 9, bottom: 8, right: 9))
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
    inputViewBox.textContainerInset = UIEdgeInsets(top: 13, left: 6, bottom: 12, right: 6)
    inputViewBox.accessibilityIdentifier = "chat.composer"
    inputViewBox.accessibilityLabel = "输入消息"
    inputViewBox.snp.makeConstraints {
      self.inputHeightConstraint = $0.height.equalTo(minimumComposerTextHeight).constraint
    }
    inputPlaceholder.text = "有什么想问的？"
    inputPlaceholder.font = inputViewBox.font
    inputViewBox.addSubview(inputPlaceholder)
    inputPlaceholder.snp.makeConstraints { $0.top.equalToSuperview().inset(13); $0.leading.equalToSuperview().inset(11) }
    expandButton = UI.button(
      "arrow.up.left.and.arrow.down.right", "全屏编辑", id: "chat.expand", side: 38
    ) { [weak self] in self?.expandDraft() }
    expandButton.isHidden = true
    dismissKeyboardButton = UI.button("keyboard.chevron.compact.down", "收起键盘", id: "chat.hideKeyboard", side: 40) {
      [weak self] in self?.inputViewBox.resignFirstResponder()
    }
    dismissKeyboardButton.isHidden = true
    quickButton = UI.button("bolt", "快捷消息", id: "chat.quick", side: 40, size: 18) { [weak self] in
      self?.quickMessages()
    }
    chrome.addArrangedSubview(UI.stack([inputViewBox, expandButton, dismissKeyboardButton], axis: .horizontal, spacing: 0))
    modelButton = UI.pill("选择模型", selected: true) { [weak self] in self?.pickModel() }
    modelButton.accessibilityIdentifier = "chat.model"
    modelButton.accessibilityLabel = "选择模型"
    modelButton.configuration?.contentInsets = .init(top: 8, leading: 10, bottom: 8, trailing: 10)
    modelButton.configuration?.titleLineBreakMode = .byTruncatingTail
    modelButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    modelButton.snp.makeConstraints { $0.width.lessThanOrEqualTo(210) }
    searchButton = UI.button("globe", "联网搜索", id: "chat.search", side: 40, size: 18) { [weak self] in
      guard let self else { return }
      if self.provider.isImageModel {
        self.presentImageOptions(self.provider) { [weak self] _ in
          self?.imageRequestID = UUID().uuidString
          self?.renderSavedMessages()
        }
      } else { self.toggleWebSearch() }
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
      button.snp.makeConstraints { $0.width.height.equalTo(40) }
    }
    sendButton.accessibilityIdentifier = "chat.send"
    sendButton.layer.cornerRadius = 19
    sendButton.addTarget(self, action: #selector(send), for: .touchUpInside)
    sendButton.addGestureRecognizer(
      UILongPressGestureRecognizer(target: self, action: #selector(sendOnly)))
    sendButton.snp.makeConstraints { $0.width.height.equalTo(38) }
    let left = UI.stack([modelButton, searchButton, reasoningButton, quickButton, draftButton, UIView()],
                        axis: .horizontal, spacing: 2)
    queueButton = UI.button("text.badge.plus", "加入队列", id: "chat.enqueue", side: 32) {
      [weak self] in self?.enqueue()
    }
    let toolbar = UI.stack(
      [attachButton, left, voiceButton, queueButton, sendButton], axis: .horizontal,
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
    composer.backgroundColor = Ink.surfaceBright
    composer.layer.borderColor =
      Ink.outlineVariant.withAlphaComponent(0.6).resolvedColor(with: traitCollection).cgColor
    titleLabel.textColor = Ink.onSurface
    subtitleLabel.textColor = Ink.onSurfaceVariant
    inputViewBox.textColor = Ink.onSurface
    inputPlaceholder.textColor = Ink.onSurfaceVariant
    inputViewBox.returnKeyType = ChatPreferences.flag("chat.sendOnEnter") ? .send : .default
    (barButtons + [attachButton, voiceButton, modelButton, expandButton, dismissKeyboardButton, quickButton, draftButton]).forEach {
      $0.tintColor = Ink.onSurface
    }
    modelButton.configuration?.baseForegroundColor = Ink.onPrimaryContainer
    modelButton.configuration?.background.backgroundColor = Ink.primaryContainer
  }

  @objc private func openHeading() {
    if cachedMessages.isEmpty { pickAssistant() }
    else { renameChat() }
  }

  func refreshHeader() {
    let isNew = cachedMessages.isEmpty && !isPersisted
    barButtons.first(where: { $0.accessibilityIdentifier == "chat.preview" })?.isHidden = isNew
    titleLabel.text = conversation.title.isEmpty ? "新聊天" : conversation.title
    let capabilities = ModelCapabilities.load(provider)
    subtitleLabel.text = isCompressingContext ? "正在压缩上下文…" :
      (assistant?.name ?? "默认助手") + (isNew ? " ›" : (provider.id.isEmpty ? "" : " · " + provider.name))
    let model = provider.id.isEmpty ? "选择模型" : capabilities.displayName
    modelButton.configuration?.title = model
    modelButton.configuration?.image = provider.id.isEmpty ? UI.icon("cube", 15) : UI.logo(provider.model, size: 17)
    modelButton.accessibilityValue = provider.id.isEmpty ? nil : "\(model) · \(provider.name)"
    let image = provider.isImageModel
    let options = ImageOptions.current(provider)
    inputPlaceholder.text = image ? "描述你想生成的图片…" : "有什么想问的？"
    if image {
      let size = provider.imageAPI == .chat ? "跟随描述" : options.customSize.isEmpty ? options.ratio : options.customSize
      subtitleLabel.text = "图像生成 · " + size + " · " + String(options.count) + " 张"
    }
    searchButton.setImage(UI.icon(image ? "slider.horizontal.3" : "globe", 18), for: .normal)
    searchButton.accessibilityIdentifier = image ? "chat.imageOptions" : "chat.search"
    searchButton.accessibilityLabel = image ? "生成设置" : "联网搜索"
    let search = !image && useWebSearch
    searchButton.tintColor = search ? Ink.primary : Ink.onSurface
    searchButton.backgroundColor = search ? Ink.primaryContainer : .clear
    searchButton.layer.cornerRadius = 20
    searchButton.accessibilityValue = image ? subtitleLabel.text : (search ? "已启用" : "已关闭")
    updateToolVisibility(reasoning: capabilities.reasoning)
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
    let hasReply = cachedMessages.contains { $0.role == "assistant" }
    let controls = ComposerPresenter.Controls(filled: filled, generating: generating, busy: busy,
      processing: isProcessingAttachments, queued: !queue.isEmpty, hasReply: hasReply, drafting: draftTask != nil)
    queueButton.isHidden = !controls.canEnqueue
    sendButton.isEnabled = controls.canSend
    sendButton.accessibilityLabel = generating ? "停止生成" : provider.isImageModel ? "生成图片" : "发送"
    sendButton.setImage(UI.icon(generating ? "stop.fill" : provider.isImageModel ? "sparkles" : "arrow.up", 17), for: .normal)
    sendButton.backgroundColor =
      generating
      ? Ink.errorContainer : sendButton.isEnabled ? Ink.primary : Ink.primaryContainer
    sendButton.tintColor =
      generating
      ? Ink.onErrorContainer
      : sendButton.isEnabled ? Ink.onPrimary : Ink.onPrimaryContainer
    modelButton.isEnabled = controls.canPickModel
    draftButton.isEnabled = controls.canDraft
    updateToolVisibility(reasoning: ModelCapabilities.load(provider).reasoning)
    draftButton.setImage(UI.icon(draftTask == nil ? "wand.and.stars" : "xmark", 18), for: .normal)
    attachButton.isEnabled = !isProcessingAttachments
  }

  // Reserve one contextual slot next to web search. The + sheet also exposes the
  // shortcuts so a long model name never pushes a control off a narrow screen.
  private func updateToolVisibility(reasoning: Bool) {
    if provider.isImageModel {
      reasoningButton.isHidden = true
      draftButton.isHidden = true
      quickButton.isHidden = true
      searchButton.isEnabled = !busy
      return
    }
    searchButton.isEnabled = true
    let drafting = draftTask != nil
    let occupied = !queueButton.isHidden
    reasoningButton.isHidden = !reasoning || occupied || drafting
    draftButton.isHidden = !drafting && (reasoning || occupied || !draftButton.isEnabled)
    quickButton.isHidden = occupied || !reasoningButton.isHidden || !draftButton.isHidden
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

  func newConversationTapped() {
    guard !isPersisted, !busy, !inputViewBox.text.isEmpty else {
      startNew()
      return
    }
    confirm("清空草稿并新建对话？", detail: "当前助手未发送的文字、附件和会话设置将被清除。",
            button: "新建对话") { [weak self] in
      guard let self, !self.busy else { return }
      self.composerPresenter.changed("")
      ChatPreferences.removeConversationSettings(self.conversation.id)
      self.showChat(Self.newChat())
    }
  }

  func startNew(assistant: AssistantRecord? = nil) {
    confirmSwitch { [weak self] in
      if let assistant { UserDefaults.standard.set(assistant.id, forKey: "chat.assistant") }
      self?.showChat(Self.newChat(assistant: assistant))
    }
  }

  func confirmSwitch(_ action: @escaping () -> Void) {
    let presenter = appWorkspace?.visiblePage ?? navigationController?.topViewController ?? self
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
      && (overridePrompt != nil || assistantAvatar != nil
        || backdrop.image != nil))
      || !pendingMedia.isEmpty || !pendingDocumentContext.isEmpty || !pendingImages.isEmpty
      || !queue.isEmpty
    {
      presenter.confirm(
        "切换会话并放弃未保存的内容？", detail: "未发送的附件、队列及新会话设置会被清除。文字草稿会保留。", button: "切换", action: proceed)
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
    guard !busy, queue.isEmpty else { return }
    let picker = ModelPicker(current: provider) { [weak self] selected in
      guard let self else { return }
      self.useModel(selected)
    }
    picker.configure = { [weak self] in self?.push(ProviderSettingsViewController()) }
    present(picker, animated: true)
  }

  func useModel(_ selected: ProviderRecord, recovering: Bool = false) {
    guard !busy else { return }
    do {
      var updated = conversation
      updated.providerID = selected.id
      updated.selectedModel = selected.model
      if isPersisted { try AppDatabase.shared.save(updated) }
      if recovering { ImageOptions.carrySelection(from: provider, to: selected) }
      ChatPreferences.rememberModel(selected)
      provider = selected
      imageRequestID = UUID().uuidString
      conversation = updated
      if !recovering { imageIssue = nil }
      renderSavedMessages()
    } catch { showError(error.localizedDescription) }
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
