import UIKit
import SnapKit
@preconcurrency import AVFoundation
import UniformTypeIdentifiers
import PDFKit
import Speech

@MainActor
final class ChatViewController: UIViewController, UIDocumentPickerDelegate, UITextViewDelegate {
    var conversation: ConversationRecord
    var provider: ProviderRecord
    var assistant: AssistantRecord?
    let client: OpenAICompatibleClient
    let transcriptScrollView = UIScrollView()
    let messageStack = UIStackView()
    let inputViewBox = UITextView()
    let inputPlaceholder = UILabel()
    let composer = UIView()
    let sendButton = UIButton(type: .system)
    let attachButton = UIButton(type: .system)
    let voiceButton = UIButton(type: .system)
    let audioEngine = AVAudioEngine()
    let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: Locale.preferredLanguages.first ?? "zh-CN"))
    var speechRequest: SFSpeechAudioBufferRecognitionRequest?
    var speechTask: SFSpeechRecognitionTask?
    var voiceDraftPrefix = ""
    var pendingImages: [Data] = []
    var pendingMedia: [InlineMedia] = []
    var isProcessingAttachments = false
    var imageIssue: ImageChannelIssue?
    var failedRegeneration: MessageRecord?
    var expandedMessages: Set<String> = []
    var imageRequestID = UUID().uuidString
    var sendingTask: Task<Void, Never>?
    var compressionTask: Task<Void, Never>?
    var isCompressingContext = false
    var compressionPolicy = CompressionPolicy()
    var inputHeightConstraint: Constraint?
    let titleLabel = UI.label("", 17, .semibold)
    let subtitleLabel = UI.label("", 12, .regular, color: Ink.onSurfaceVariant)
    let topBar = UIView()
    let backdrop = UIImageView()
    var assistantAvatar: UIImage?
    var pickingImage: ChatImage?
    var barButtons: [UIButton] = []
    var isPersisted = false
    var queue: [PendingTurn] = []
    let queuePanel = UI.stack(spacing: 4)
    var queueButton = UIButton()
    var suggestions: [String] = []
    var suggestionTask: Task<Void,Never>?
    var queuePaused = false
    var queueExpanded = false
    var voiceMode = false
    var voiceSessionID: UUID?
    var voiceTimeout: Task<Void, Never>?
    var jumpTarget: String?
    var transcriptRevision = 0
    let attachmentBar = UI.stack(axis: .horizontal)
    let chrome = UI.stack(spacing: 2)
    var modelButton = UIButton()
    var expandButton = UIButton()
    var dismissKeyboardButton = UIButton()
    var draftButton = UIButton()
    var quickButton = UIButton()
    var searchButton = UIButton()
    var reasoningButton = UIButton()
    var retryButton = UIButton()
    var activeDrawer: ChatDrawer?
    var previewList: ChatPreview?
    var draftTask: Task<Void, Never>?
    var waitingForRegeneration: MessageRecord?
    var cachedMessages: [MessageRecord] = []
    var infoByID: [String: MessageInfo] = [:]
    var liveBody: UITextView?
    var liveStatus: UILabel?
    var liveReasoning = ""
    var liveRender: Task<Void, Never>?
    var liveRow: UIView?

    var overridePrompt: String? {
        guard let value = UserDefaults.standard.string(forKey: "chat.prompt." + conversation.id), !value.isEmpty else { return nil }
        return value
    }
    var requestAssistant: AssistantRecord? {
        var record = assistant
        if overridePrompt != nil { record?.systemPrompt = "" }
        return record
    }

    lazy var welcomePresenter = WelcomePresenter(view: self, source: AppDatabase.shared)
    lazy var composerPresenter = ComposerPresenter(view: self,
        scope: isPersisted ? .conversation(conversation.id) : .newChat(assistantID: assistant?.id),
        store: DraftStore())

    var busy: Bool { sendingTask != nil || compressionTask != nil || draftTask != nil || isProcessingAttachments }
    var syntaxFont: UIFont {
        let size = UserDefaults.standard.integer(forKey: "chat.textSize")
        return .systemFont(ofSize: CGFloat(size == 0 ? 16 : size))
    }
    var lastRequestFailed = false
    let speechSynthesizer = AVSpeechSynthesizer()
    var pendingDocumentContext: [String] = []
    var pendingApprovalAlert: UIAlertController?
    var pendingApprovalBox: ToolApprovalContinuationBox?
    var liveStreamingText = ""
    var liveStreamingStartedAt: Date?
    let minimumComposerTextHeight: CGFloat = 46
    let maximumComposerTextHeight: CGFloat = 130

    static func newChat(assistant: AssistantRecord? = nil) -> ChatViewController {
        let selected = assistant ?? ChatPreferences.currentAssistant()
        let provider = ChatPreferences.currentProvider(for: selected) ?? ProviderRecord(id: "", name: "", baseURL: "", model: "", createdAt: 0)
        let thread = ConversationRecord(id: UUID().uuidString, title: "新聊天", providerID: provider.id, createdAt: Date().timeIntervalSince1970)
        return ChatViewController(conversation: thread, provider: provider, assistant: selected)
    }

    init(conversation: ConversationRecord, provider: ProviderRecord, assistant: AssistantRecord? = nil, client: OpenAICompatibleClient? = nil) {
        self.conversation = conversation
        self.provider = provider
        self.assistant = assistant
        self.client = client ?? OpenAICompatibleClient()
        super.init(nibName: nil, bundle: nil)
        navigationItem.title = conversation.title
        self.isPersisted = (try? AppDatabase.shared.conversations().contains { $0.id == conversation.id }) == true
        self.provider = resolved(provider)
    }

    func resolved(_ latest: ProviderRecord) -> ProviderRecord {
        var result = latest
        if let model = conversation.selectedModel ?? (assistant?.providerID == latest.id ? assistant?.preferredModel : nil) { result.model = model }
        return result
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        suggestionTask?.cancel()
        sendingTask?.cancel()
        compressionTask?.cancel()
        speechTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if inputViewBox.bounds.width > 0, inputViewBox.bounds.width != lastInputWidth {
            lastInputWidth = inputViewBox.bounds.width
            updateComposerTextHeight()
        }
    }

    private var lastInputWidth: CGFloat = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        buildChat()
        composerPresenter.restore()
        refreshHeader()
        updateSendButtonState()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if !busy {
            if !isPersisted, conversation.selectedModel != nil,
               (try? ChatPreferences.providers().contains(where: { $0.id == conversation.providerID })) == false {
                conversation.selectedModel = nil
            }
            if !isPersisted && conversation.selectedModel == nil {
                assistant = ChatPreferences.currentAssistant()
                provider = ChatPreferences.currentProvider(for: assistant) ?? ProviderRecord(id: "", name: "", baseURL: "", model: "", createdAt: 0)
                conversation.providerID = provider.id
            } else {
                if let id = assistant?.id { assistant = try? AppDatabase.shared.assistants().first { $0.id == id } }
                if let current = try? AppDatabase.shared.provider(id: conversation.providerID) {
                    provider = resolved(current)
                }
                if isPersisted, let thread = try? AppDatabase.shared.conversations().first(where: { $0.id == conversation.id }) {
                    conversation = thread
                }
            }
        }
        composerPresenter.switchAssistant(assistant?.id)
        applyChatAppearance()
        refreshHeader()
        renderSavedMessages()
        updateSendButtonState()
        updateComposerTextHeight()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // A pending history deletion may have committed during the pop transition.
        if isPersisted && !busy, navigationController?.topViewController === self,
           (try? AppDatabase.shared.conversations().contains { $0.id == conversation.id }) == false {
            navigationController?.setViewControllers([Self.newChat()], animated:false)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        endVoiceMode()
        if isMovingFromParent || isBeingDismissed { speechSynthesizer.stopSpeaking(at: .immediate) }
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        expandButton.isHidden = false
        dismissKeyboardButton.isHidden = false
        if !cachedMessages.isEmpty {
            DispatchQueue.main.async { [weak self] in self?.scrollTranscriptToBottom() }
        }
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        expandButton.isHidden = true
        dismissKeyboardButton.isHidden = true
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if text == "\n", ChatPreferences.flag("chat.sendOnEnter"), !busy || sendingTask != nil {
            if sendingTask != nil { enqueue() } else { send() }
            return false
        }
        return true
    }

    func textViewDidChange(_ textView: UITextView) {
        inputPlaceholder.isHidden = !textView.text.isEmpty
        composerPresenter.changed(textView.text)
        updateComposerTextHeight()
        updateSendButtonState()
    }

    func updateComposerTextHeight() {
        guard inputViewBox.bounds.width > 0 else { return }
        let fittingSize = CGSize(width: inputViewBox.bounds.width, height: .greatestFiniteMagnitude)
        let measuredHeight = inputViewBox.sizeThatFits(fittingSize).height
        let targetHeight = min(maximumComposerTextHeight, max(minimumComposerTextHeight, measuredHeight))
        inputViewBox.isScrollEnabled = measuredHeight > maximumComposerTextHeight
        inputHeightConstraint?.update(offset: targetHeight)
        UIView.animate(withDuration: 0.12) { self.view.layoutIfNeeded() }
    }

    func makeRichTextView(_ attributedText: NSAttributedString, inset: UIEdgeInsets) -> UITextView {
        let textView = UITextView()
        textView.attributedText = attributedText
        textView.backgroundColor = .clear
        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        textView.textContainerInset = inset
        textView.textContainer.lineFragmentPadding = 0
        textView.setContentHuggingPriority(.required, for: .vertical)
        textView.setContentCompressionResistancePriority(.required, for: .vertical)
        return textView
    }

    func displayContent(_ stored: String) -> String {
        if let calls = StoredAgentToolCallsPayload.decode(stored) { return calls.displayText }
        if let result = StoredToolResultPayload.decode(stored) { return result.displayText }
        guard let payload = StoredChatPayload.decode(stored) else { return stored }
        return payload.displayText
    }

    func renderMessageBody(_ stored: String) -> NSAttributedString {
        if let calls = StoredAgentToolCallsPayload.decode(stored) {
            return MarkdownMessageRenderer.render(calls.displayText, baseFont: syntaxFont, textColor: Ink.onSurface)
        }
        if let result = StoredToolResultPayload.decode(stored) {
            return MarkdownMessageRenderer.render(result.displayText, baseFont: .preferredFont(forTextStyle: .body), textColor: .secondaryLabel)
        }
        guard let payload = StoredChatPayload.decode(stored) else {
            return MarkdownMessageRenderer.render(stored, baseFont: syntaxFont, textColor: Ink.onSurface)
        }
        let result = NSMutableAttributedString(string: "")
        if !payload.displayText.isEmpty {
            result.append(MarkdownMessageRenderer.render(payload.displayText, baseFont: syntaxFont, textColor: Ink.onSurface))
        }
        let maximumWidth = max(150, (view.bounds.width - 32) * 0.9 - 24)
        for encoded in payload.imageJPEGBase64 {
            guard let data = Data(base64Encoded: encoded), let image = UIImage(data: data) else { continue }
            let attachment = NSTextAttachment()
            attachment.image = image
            let scale = min(1, maximumWidth / max(image.size.width, 1))
            attachment.bounds = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
            if result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            result.append(NSAttributedString(attachment: attachment))
        }
        return result
    }

    @objc func speakLatestReply() {
        if speechSynthesizer.isSpeaking { speechSynthesizer.stopSpeaking(at: .immediate); return }
        guard let message = (try? AppDatabase.shared.messages(for: conversation.id).last(where: { $0.role == "assistant" })) else {
            showError("当前会话没有可朗读的回复。"); return
        }
        speakText(displayContent(message.content))
    }

    @objc func toggleAutoSpeak() {
        let enabled = !UserDefaults.standard.bool(forKey: "chat.autoSpeak")
        UserDefaults.standard.set(enabled, forKey: "chat.autoSpeak")
        updateNavigationActions()
        showNotice(title: enabled ? "已开启自动朗读" : "已关闭自动朗读", message: enabled ? "新的助手回复完成后会自动朗读。" : "助手回复仍可通过“朗读”手动播放。")
    }

    func speakText(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if speechSynthesizer.isSpeaking { speechSynthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: UserDefaults.standard.string(forKey: "speech.language") ?? Locale.preferredLanguages.first ?? "zh-CN")
        let rate = UserDefaults.standard.float(forKey: "speech.speed")
        if rate > 0 { utterance.rate = rate }
        if voiceMode {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        }
        speechSynthesizer.speak(utterance)
    }

    func updateNavigationActions() {
        retryButton.isHidden = !lastRequestFailed
        refreshHeader()
    }

    func showRequestError(_ error: Error) {
        let alert = UIAlertController(title: "请求未完成", message: error.localizedDescription, preferredStyle: .alert)
        if lastRequestFailed {
            let retry = UIAlertAction(title: "重新发送", style: .default) { [weak self] _ in self?.retryLastRequest() }
            retry.accessibilityIdentifier = "chat.retryFromAlert"
            alert.addAction(retry)
        }
        alert.addAction(UIAlertAction(title: "好", style: .cancel))
        present(alert, animated: true)
    }

    func scrollTranscriptToBottom() {
        let bottom = max(-transcriptScrollView.adjustedContentInset.top, transcriptScrollView.contentSize.height - transcriptScrollView.bounds.height + transcriptScrollView.adjustedContentInset.bottom)
        transcriptScrollView.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
    }

    func showError(_ message: String) {
        let alert = UIAlertController(title: "对话请求失败", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }

    func showNotice(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}

extension ChatViewController: ComposerView {
    func displayDraft(_ text: String) {
        inputViewBox.text = text
        inputPlaceholder.isHidden = !text.isEmpty
        updateComposerTextHeight()
        updateSendButtonState()
    }
}

extension ChatViewController: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.resumeVoice() }
    }
}
