import AVFoundation
import SnapKit
import Speech
import UIKit

struct PendingTurn {
  let id = UUID()
  var text: String
  let images: [Data]
  let documents: [String]
  let media: [InlineMedia]
  var content: String {
    ([text.trimmingCharacters(in: .whitespacesAndNewlines)] + documents).filter { !$0.isEmpty }
      .joined(separator: "\n\n")
  }
  var empty: Bool { content.isEmpty && images.isEmpty && media.isEmpty }
}

extension ChatViewController {
  var pendingTurn: PendingTurn {
    PendingTurn(
      text: inputViewBox.text, images: pendingImages, documents: pendingDocumentContext,
      media: pendingMedia)
  }
  func clearInput() {
    pendingImages.removeAll()
    pendingMedia.removeAll()
    pendingDocumentContext.removeAll()
    inputViewBox.text = ""
    inputPlaceholder.isHidden = false
    UserDefaults.standard.removeObject(forKey: draftPreference)
    refreshAttachments()
    updateComposerTextHeight()
  }
  func enqueue() {
    let item = pendingTurn
    guard !item.empty, !isProcessingAttachments else { return }
    if audioEngine.isRunning { stopVoiceInput() }
    queue.append(item)
    clearInput()
    renderQueue()
  }
  func nextQueuedTurn() {
    guard !queue.isEmpty, !queuePaused, !busy else { return }
    submit(generate: true, queued: queue.first)
  }
  func renderQueue() {
    queuePanel.arrangedSubviews.forEach { $0.removeFromSuperview() }
    queuePanel.isHidden = queue.isEmpty && !voiceMode
    if voiceMode {
      let status = audioEngine.isRunning ? "正在聆听" : (speechSynthesizer.isSpeaking ? "正在朗读" : "语音模式")
      let exit = UI.pill("退出语音模式", symbol: "xmark") { [weak self] in self?.endVoiceMode() }
      queuePanel.addArrangedSubview(
        UI.stack([UI.label(status, 14, color: Ink.primary), exit], axis: .horizontal))
    }
    guard !queue.isEmpty else { return }
    let label = (queuePaused ? "队列已暂停" : "待发送") + " · \(queue.count)"
    let summary = UI.pill(label, symbol: queueExpanded ? "chevron.up" : "chevron.down") {
      [weak self] in
      self?.queueExpanded.toggle()
      self?.renderQueue()
    }
    let header = UI.stack([summary, UIView()], axis: .horizontal)
    if queuePaused || sendingTask == nil {
      header.addArrangedSubview(
        UI.pill("继续发送", symbol: "play") { [weak self] in
          self?.queuePaused = false
          self?.renderQueue()
          self?.nextQueuedTurn()
        })
    }
    queuePanel.addArrangedSubview(header)
    guard queueExpanded else { return }
    let scroll = UIScrollView()
    let stack = UI.stack(spacing: 0)
    scroll.addSubview(stack)
    stack.snp.makeConstraints {
      $0.edges.equalTo(scroll.contentLayoutGuide)
      $0.width.equalTo(scroll.frameLayoutGuide)
    }
    scroll.snp.makeConstraints { $0.height.equalTo(34 * min(3, queue.count)).priority(999) }
    for turn in queue {
      let label =
        (turn.images.isEmpty ? "" : "[图片] ")
        + (turn.documents.isEmpty && turn.media.isEmpty ? "" : "[文件] ") + turn.text
      let edit = UIButton(type: .system)
      edit.setTitle(label, for: .normal)
      edit.contentHorizontalAlignment = .leading
      edit.titleLabel?.lineBreakMode = .byTruncatingTail
      edit.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      edit.addAction(UIAction { [weak self] _ in self?.editQueued(turn) }, for: .touchUpInside)
      let remove = UI.button("xmark", "撤销", side: 34, size: 14) { [weak self] in
        self?.queue.removeAll { $0.id == turn.id }
        if self?.queue.isEmpty == true { self?.queuePaused = false }
        self?.renderQueue()
        self?.updateSendButtonState()
      }
      stack.addArrangedSubview(UI.stack([edit, remove], axis: .horizontal))
    }
    queuePanel.addArrangedSubview(scroll)
  }
  func editQueued(_ turn: PendingTurn) {
    queuePaused = true
    renderQueue()
    let editor = LongEditor(title: "编辑待发送消息", text: turn.text) { [weak self] text in
      guard let self, let i = self.queue.firstIndex(where: { $0.id == turn.id }) else { return }
      self.queue[i].text = text
      if self.queue[i].empty { self.queue.remove(at: i) }
      self.renderQueue()
      self.updateSendButtonState()
    }
    present(UINavigationController(rootViewController: editor), animated: true)
  }
  func toggleVoiceMode() {
    if voiceMode {
      endVoiceMode()
      return
    }
    guard !busy, pendingTurn.empty, queue.isEmpty, requireProvider() else {
      if !pendingTurn.empty || !queue.isEmpty { notice("请先处理输入框或队列中的消息") }
      return
    }
    confirm("开始语音模式？", detail: "说话停顿后会自动发送识别出的文字。回复朗读完成后会继续聆听。", button: "开始") { [weak self] in
      guard let self else { return }
      self.voiceMode = true
      self.speechSynthesizer.delegate = self
      self.renderQueue()
      self.toggleVoiceInput()
    }
  }
  func endVoiceMode() {
    if voiceMode { speechSynthesizer.stopSpeaking(at: .immediate) }
    voiceMode = false
    if voiceSessionID != nil || audioEngine.isRunning { stopVoiceInput() }
    renderQueue()
  }
  func finishPhrase(_ id: UUID) {
    guard voiceMode, voiceSessionID == id else { return }
    stopVoiceInput()
    if pendingTurn.empty {
      endVoiceMode()
      return
    }
    if sendingTask == nil { send() } else { enqueue() }
    renderQueue()
  }
  func resumeVoice() {
    guard voiceMode, viewIfLoaded?.window != nil, !busy, !audioEngine.isRunning, pendingTurn.empty,
      presentedViewController == nil
    else {
      if voiceMode { endVoiceMode() }
      return
    }
    toggleVoiceInput()
  }
}
