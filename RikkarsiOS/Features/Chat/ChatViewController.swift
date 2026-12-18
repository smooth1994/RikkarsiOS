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
    var sendingTask: Task<Void, Never>?
    var compressionTask: Task<Void, Never>?
    var isCompressingContext = false
    var compressionPolicy = CompressionPolicy()
    var inputHeightConstraint: Constraint?
    let titleLabel = UI.label("", 14)
    let subtitleLabel = UI.label("", 8, .medium, color: Ink.onSurfaceVariant)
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
    var draftButton = UIButton()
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

    var draftPreference: String { "draft." + conversation.id }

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
    let minimumComposerTextHeight: CGFloat = 54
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
        title = conversation.title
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

    override func viewDidLoad() {
        super.viewDidLoad()
        buildChat()
        inputViewBox.text = UserDefaults.standard.string(forKey: draftPreference) ?? ""
        inputPlaceholder.isHidden = !inputViewBox.text.isEmpty
        refreshHeader()
        updateSendButtonState()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if !busy {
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
        composer.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        DispatchQueue.main.async { [weak self] in self?.scrollTranscriptToBottom() }
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        expandButton.isHidden = true
        composer.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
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
        if isPersisted { UserDefaults.standard.set(textView.text, forKey: draftPreference) }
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

    @objc func chooseImages() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image, .pdf, .plainText, .rtf, .audio, .movie], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard !urls.isEmpty else { return }
        isProcessingAttachments = true
        updateSendButtonState()
        Task { [weak self] in
            guard let self else { return }
            var failures: [String] = []
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    let ext = url.pathExtension.lowercased()
                    if self.provider.astraVideo, UTType(filenameExtension: ext)?.conforms(to: .movie) == true {
                        guard pendingMedia.isEmpty, let movie = InlineMedia.shortMovie(url) else {
                            throw AttachmentError.unsupported("每条消息可添加一个不超过 14 MB 的 MP4、MOV 或 M4V 视频。")
                        }
                        pendingMedia.append(movie)
                    } else if self.provider.api == .google, let type = UTType(filenameExtension:ext),
                       type.conforms(to:.movie) || type.conforms(to:.audio), let mime = type.preferredMIMEType {
                        let bytes = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
                        guard (1...14_000_000).contains(bytes) else { throw AttachmentError.unsupported("内嵌音视频不能超过 14 MB。") }
                        self.pendingMedia.append(InlineMedia(name:url.lastPathComponent,mime:mime,data:try Data(contentsOf:url)))
                    } else if ["mp3", "m4a", "wav", "aiff", "aif", "caf", "aac", "mp4", "mov", "m4v"].contains(ext) {
                        let transcription = try await self.transcribeMedia(at: url, isVideo: ["mp4", "mov", "m4v"].contains(ext))
                        self.pendingDocumentContext.append("[\(["mp4", "mov", "m4v"].contains(ext) ? "视频" : "音频")转写：\(url.lastPathComponent)]\n\(String(transcription.prefix(60_000)))")
                    } else {
                        let data = try Data(contentsOf: url)
                        if let image = UIImage(data: data) {
                            guard let jpeg = image.jpegData(compressionQuality: 0.68), jpeg.count <= 8 * 1024 * 1024 else { throw AttachmentError.unsupported("图片无法读取或压缩后仍超过 8 MB。") }
                            self.pendingImages.append(jpeg)
                        } else if ext == "pdf", let document = PDFDocument(url: url) {
                            var extracted = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
                            if extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { extracted = (try? DocumentOCR.recognize(document)) ?? "" }
                            guard !extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AttachmentError.unsupported("PDF 没有可提取的文字，OCR 也未识别出内容。") }
                            self.pendingDocumentContext.append("[PDF 附件：\(url.lastPathComponent)]\n\(String(extracted.prefix(60_000)))")
                        } else if let text = Self.readTextDocument(data: data, fileExtension: ext) {
                            self.pendingDocumentContext.append("[文档附件：\(url.lastPathComponent)]\n\(String(text.prefix(60_000)))")
                        } else {
                            throw AttachmentError.unsupported("暂不支持读取该格式。")
                        }
                    }
                } catch { failures.append("\(url.lastPathComponent)：\(error.localizedDescription)") }
            }
            self.isProcessingAttachments = false
            self.refreshAttachments()
            self.updateSendButtonState()
            if !failures.isEmpty { self.showError("部分附件未能加入会话。\n" + failures.joined(separator: "\n")) }
        }
    }

    enum AttachmentError: LocalizedError {
        case unsupported(String)
        var errorDescription: String? { if case let .unsupported(message) = self { return message }; return nil }
    }

    func transcribeMedia(at sourceURL: URL, isVideo: Bool) async throws -> String {
        guard let recognizer = speechRecognizer, recognizer.isAvailable else { throw AttachmentError.unsupported("此设备当前无法进行语音识别。") }
        var audioURL = sourceURL
        var temporaryURL: URL?
        if isVideo {
            let asset = AVURLAsset(url: sourceURL)
            _ = try await asset.load(.tracks)
            guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw AttachmentError.unsupported("无法提取视频中的音轨。") }
            let destination = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
            exporter.outputURL = destination
            exporter.outputFileType = .m4a
            exporter.shouldOptimizeForNetworkUse = false
            await exporter.export()
            switch exporter.status {
            case .completed: break
            case .cancelled: throw CancellationError()
            default: throw exporter.error ?? AttachmentError.unsupported("视频音轨导出失败。")
            }
            audioURL = destination
            temporaryURL = destination
        }
        defer { if let temporaryURL { try? FileManager.default.removeItem(at: temporaryURL) } }
        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        let status = await withCheckedContinuation { result in
            SFSpeechRecognizer.requestAuthorization { result.resume(returning:$0) }
        }
        guard status == .authorized else { throw AttachmentError.unsupported("请在设置中允许语音识别。") }
        return try await withCheckedThrowingContinuation { continuation in
            recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.isEmpty { continuation.resume(throwing: AttachmentError.unsupported("没有识别出语音内容。")) }
                    else { continuation.resume(returning: text) }
                } else if let error { continuation.resume(throwing: error) }
            }
        }
    }

    static func readTextDocument(data: Data, fileExtension: String) -> String? {
        if fileExtension.lowercased() == "rtf" {
            return try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil).string
        }
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { return nil }
        return text
    }

    @objc func toggleVoiceInput() {
        if audioEngine.isRunning {
            endVoiceMode()
            return
        }
        guard speechRecognizer?.isAvailable == true else { endVoiceMode(); showError("当前设备的语音识别服务不可用。"); return }
        let id = UUID()
        voiceSessionID = id
        SFSpeechRecognizer.requestAuthorization { [weak self] speechStatus in
            guard let self else { return }
            let onPermission: @Sendable (Bool) -> Void = { microphoneAllowed in
                DispatchQueue.main.async {
                    guard self.voiceSessionID == id else { return }
                    guard speechStatus == .authorized, microphoneAllowed else {
                        self.endVoiceMode()
                        self.showError("语音输入需要语音识别和麦克风权限，请在系统设置中允许后重试。")
                        return
                    }
                    self.startVoiceInput()
                }
            }
            if #available(iOS 17.0, *) {
                AVAudioApplication.requestRecordPermission(completionHandler: onPermission)
            } else {
                AVAudioSession.sharedInstance().requestRecordPermission(onPermission)
            }
        }
    }

    func startVoiceInput() {
        guard let id = voiceSessionID else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            speechRequest = request
            voiceDraftPrefix = inputViewBox.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw AttachmentError.unsupported("麦克风不可用") }
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                request.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            voiceButton.setImage(UIImage(systemName: "stop.circle.fill"), for: .normal)
            voiceButton.tintColor = .systemRed
            renderQueue()
            speechTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self, self.voiceSessionID == id else { return }
                    if let result {
                        let phrase = result.bestTranscription.formattedString
                        self.inputViewBox.text = [self.voiceDraftPrefix, phrase].filter { !$0.isEmpty }.joined(separator: " ")
                        self.textViewDidChange(self.inputViewBox)
                        if self.voiceMode {
                            self.voiceTimeout?.cancel()
                            self.voiceTimeout = Task { [weak self] in
                                try? await Task.sleep(nanoseconds: 1_600_000_000)
                                if !Task.isCancelled { self?.finishPhrase(id) }
                            }
                        }
                    }
                    if error != nil { self.endVoiceMode() }
                    else if result?.isFinal == true {
                        if self.voiceMode { self.finishPhrase(id) } else { self.stopVoiceInput() }
                    }
                }
            }
        } catch {
            endVoiceMode()
            showError("无法启动语音输入：\(error.localizedDescription)")
        }
    }

    func stopVoiceInput() {
        voiceSessionID = nil
        voiceTimeout?.cancel()
        voiceTimeout = nil
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        speechRequest?.endAudio()
        speechRequest = nil
        speechTask?.cancel()
        speechTask = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        voiceButton.setImage(UIImage(systemName: "mic"), for: .normal)
        voiceButton.tintColor = Ink.onSurface
    }

    @objc func createBranch() {
        do {
            let userMessages = try AppDatabase.shared.messages(for: conversation.id).filter { $0.role == "user" }
            guard !userMessages.isEmpty else { showError("当前会话还没有用户消息可作为分支起点。"); return }
            let picker = UIAlertController(title: "选择分支起点", message: "新会话会复制所选用户消息之前的对话，并保留该条消息。", preferredStyle: .actionSheet)
            for message in userMessages.reversed() {
                let excerptSource = StoredChatPayload.decode(message.content)?.text ?? message.content
                let excerpt = String(excerptSource.replacingOccurrences(of: "\n", with: " ").prefix(48))
                picker.addAction(UIAlertAction(title: excerpt, style: .default) { [weak self] _ in self?.openBranch(through: message.id) })
            }
            picker.addAction(UIAlertAction(title: "取消", style: .cancel))
            if let popover = picker.popoverPresentationController { popover.sourceView = attachButton; popover.sourceRect = attachButton.bounds }
            present(picker, animated: true)
        } catch { showError("读取会话消息失败：\(error.localizedDescription)") }
    }

    @discardableResult
    func openBranch(through messageID: String) -> ChatViewController? {
        guard !busy else { return nil }
        do {
            let (branch, assistantID) = try AppDatabase.shared.createConversationBranch(from: conversation.id, through: messageID)
            let branchAssistant = (try AppDatabase.shared.assistants()).first { $0.id == assistantID }
            let next = ChatViewController(conversation: branch, provider: provider, assistant: branchAssistant)
            navigationController?.pushViewController(next, animated: true)
            return next
        } catch { showError("创建分支失败：\(error.localizedDescription)"); return nil }
    }

    @objc func showPromptPresets() {
        let presets = (try? JSONDecoder().decode([ChatPromptPreset].self, from: Data(contentsOf: Self.promptPresetURL))) ?? []
        let menu = UIAlertController(title: "提示词预设", message: "点选插入输入框。", preferredStyle: .actionSheet)
        for preset in presets {
            menu.addAction(UIAlertAction(title: preset.name, style: .default) { [weak self] _ in
                guard let self else { return }
                self.inputViewBox.text = [self.inputViewBox.text, preset.prompt].filter { !$0.isEmpty }.joined(separator: "\n")
                self.textViewDidChange(self.inputViewBox)
            })
        }
        menu.addAction(UIAlertAction(title: "保存当前输入为预设…", style: .default) { [weak self] _ in self?.savePromptPreset() })
        if !presets.isEmpty {
            menu.addAction(UIAlertAction(title: "删除预设…", style: .destructive) { [weak self] _ in self?.deletePromptPreset(presets) })
        }
        menu.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = menu.popoverPresentationController { popover.sourceView = attachButton; popover.sourceRect = attachButton.bounds }
        present(menu, animated: true)
    }

    static var promptPresetURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("chat-prompt-presets.json")
    }

    func savePromptPreset() {
        let prompt = inputViewBox.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { showError("先在输入框中填写要保存的提示词。"); return }
        let alert = UIAlertController(title: "保存提示词预设", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "预设名称" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self, let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return }
            var presets = (try? JSONDecoder().decode([ChatPromptPreset].self, from: Data(contentsOf: Self.promptPresetURL))) ?? []
            presets.append(ChatPromptPreset(id: UUID().uuidString, name: name, prompt: prompt))
            do { try JSONEncoder().encode(presets).write(to: Self.promptPresetURL, options: .atomic) }
            catch { self.showError("保存预设失败：\(error.localizedDescription)") }
        })
        present(alert, animated: true)
    }

    func deletePromptPreset(_ presets: [ChatPromptPreset]) {
        let menu = UIAlertController(title: "删除提示词预设", message: nil, preferredStyle: .actionSheet)
        presets.forEach { preset in menu.addAction(UIAlertAction(title: preset.name, style: .destructive) { [weak self] _ in
            let remaining = presets.filter { $0.id != preset.id }
            do { try JSONEncoder().encode(remaining).write(to: Self.promptPresetURL, options: .atomic) }
            catch { self?.showError("删除失败：\(error.localizedDescription)") }
        }) }
        menu.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = menu.popoverPresentationController { popover.sourceView = attachButton; popover.sourceRect = attachButton.bounds }
        present(menu, animated: true)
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

    func compressContext(keep: Int, size: Int, instructions: String) {
        guard sendingTask == nil, compressionTask == nil else { showError("请等当前请求完成后再压缩上下文。"); return }
        do {
            guard requireProvider() else { return }
            let all = try AppDatabase.shared.messages(for: conversation.id).filter { infoByID[$0.id]?.hidden != true }
            var messages = all.dropLast(min(keep, all.count))
            while messages.count < all.count && all[messages.count].role == "tool" && !messages.isEmpty { messages = messages.dropLast() }
            guard messages.count >= 2, let last = messages.last else { notice("消息数量不足", "请减少保留的消息数量或添加更多消息。"); return }
            let transcript = messages.map { message -> String in
                let content: String
                if let stored = StoredChatPayload.decode(message.content) { content = stored.text + (stored.imageJPEGBase64.isEmpty ? "" : " [含图片附件]") }
                else if let calls = StoredAgentToolCallsPayload.decode(message.content) { content = calls.displayText }
                else if let result = StoredToolResultPayload.decode(message.content) { content = result.displayText }
                else { content = message.content }
                let role = ["user": "用户", "assistant": "助手", "tool": "工具"][message.role] ?? message.role
                return "\(role)：\(content)"
            }.joined(separator: "\n")
            let prompt = PromptTemplate.compression.render(["content":String(transcript.suffix(36000)), "target_tokens":String(size),"additional_context":instructions])
            isCompressingContext = true
            updateNavigationActions()
            updateSendButtonState()
            compressionTask = Task { [weak self] in
                guard let self else { return }
                defer {
                    self.compressionTask = nil
                    self.isCompressingContext = false
                    self.updateNavigationActions()
                    self.updateSendButtonState()
                }
                do {
                    var generated = ""
                    let model = ModelPurpose.compression.provider ?? self.provider
                    _ = try await self.client.stream(provider: model, turns: [ChatTurn(role: "user", content: prompt)], selectedModel: model.model) { generated += $0 }
                    let summary = generated.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !summary.isEmpty else { throw OpenAICompatibleClient.ClientError.invalidStream }
                    try AppDatabase.shared.save(ConversationSummaryRecord(conversationID: self.conversation.id, summary: String(summary.suffix(12_000)), coveredThrough: last.createdAt, updatedAt: Date().timeIntervalSince1970))
                    self.showNotice(title: "上下文已压缩", message: "后续请求会携带摘要和压缩后的新消息。")
                } catch is CancellationError {
                    return
                } catch {
                    self.showError("压缩失败：\(error.localizedDescription)")
                }
            }
            updateSendButtonState()
        } catch { showError("读取对话失败：\(error.localizedDescription)") }
    }

    @objc func send() { submit(generate: true) }

    func submit(generate: Bool, queued: PendingTurn? = nil) {
        if let sendingTask {
            pendingApprovalBox?.resolve(false)
            pendingApprovalAlert?.dismiss(animated: true)
            sendingTask.cancel()
            return
        }
        guard compressionTask == nil else {
            showNotice(title: "正在压缩上下文", message: "压缩完成后即可发送。当前输入和附件已保留。")
            return
        }
        guard draftTask == nil, requireProvider() else { return }
        if audioEngine.isRunning { stopVoiceInput() }
        let item = queued ?? pendingTurn
        guard !item.empty, !isProcessingAttachments else { return }
        guard item.media.isEmpty || provider.api == .google || (provider.astraVideo && item.media.count == 1 && item.media[0].mime.hasPrefix("video/")) else { notice("请切换到支持该附件的模型或移除附件"); return }
        let text = item.content
        let images = item.images
        var updatedConversation = conversation
        do {
            if cachedMessages.isEmpty && ["新聊天","新对话"].contains(updatedConversation.title) {
                let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "新对话"
                updatedConversation.title = String(firstLine.prefix(40))
            }
            let storedContent: String
            if images.isEmpty && item.media.isEmpty { storedContent = text }
            else {
                let payload = StoredChatPayload(format: "rikkars-chat-v1", text: text, imageJPEGBase64: images.map { $0.base64EncodedString() }, media:item.media.isEmpty ? nil : item.media)
                storedContent = String(data: try JSONEncoder().encode(payload), encoding: .utf8) ?? text
            }
            let message = MessageRecord(id: UUID().uuidString, conversationID: conversation.id, role: "user", content: storedContent, createdAt: Date().timeIntervalSince1970)
            try AppDatabase.shared.save(updatedConversation, appending: message, assistantID: assistant?.id)
            isPersisted = true
            if previewList != nil { togglePreview() }
            conversation = updatedConversation
            if let queued {
                queue.removeAll { $0.id == queued.id }
                renderQueue()
            } else { clearInput() }
            title = conversation.title
            refreshHeader()
        } catch {
            showError(error.localizedDescription)
            return
        }

        inputViewBox.resignFirstResponder()
        if generate { startConversationRequest(normalSend:true) }
        else { renderSavedMessages(); updateSendButtonState() }
    }

    @objc func retryLastRequest() {
        guard lastRequestFailed, sendingTask == nil else { return }
        startConversationRequest()
    }

    func startConversationRequest(normalSend:Bool = false) {
        guard !busy, requireProvider() else { return }
        suggestionTask?.cancel()
        suggestions = []
        lastRequestFailed = false
        liveStreamingText = ""
        liveStreamingStartedAt = Date()
        sendingTask = Task { [weak self] in
            guard let self else { return }
            let app = UIApplication.shared
            var backgroundID = UIBackgroundTaskIdentifier.invalid
            backgroundID = app.beginBackgroundTask(withName:"Chat reply") { [weak self] in
                self?.sendingTask?.cancel()
                if backgroundID != .invalid {
                    app.endBackgroundTask(backgroundID)
                    backgroundID = .invalid
                }
            }
            var completed = false
            defer {
                if backgroundID != .invalid { app.endBackgroundTask(backgroundID); backgroundID = .invalid }
                self.pendingApprovalBox?.resolve(false)
                self.pendingApprovalAlert?.dismiss(animated: true)
                self.pendingApprovalBox = nil
                self.pendingApprovalAlert = nil
                self.sendingTask = nil
                self.liveStreamingText = ""
                self.liveStreamingStartedAt = nil
                self.liveRender?.cancel()
                self.liveRender = nil
                self.liveReasoning = ""
                self.waitingForRegeneration = nil
                self.renderSavedMessages()
                self.updateNavigationActions()
                self.updateSendButtonState()
                if !completed {
                    self.queuePaused = !self.queue.isEmpty
                    self.endVoiceMode()
                }
                self.renderQueue()
                if completed && !self.queuePaused && !self.queue.isEmpty {
                    Task { @MainActor [weak self] in self?.nextQueuedTurn() }
                } else if completed && self.voiceMode && !self.speechSynthesizer.isSpeaking {
                    self.resumeVoice()
                } else if completed && self.queue.isEmpty && !self.voiceMode { self.requestSuggestions() }
            }
            var partialResponse = ""
            do {
                let toolset = await AgentRuntime.buildToolset(assistantID: self.assistant?.id, conversationID: self.conversation.id, enableTools: ModelCapabilities.load(self.provider).tools)
                var summary = self.waitingForRegeneration == nil ? try AppDatabase.shared.conversationSummary(id: self.conversation.id) : nil
                if normalSend { summary = try await self.compressAutomatically(previous:summary,context:toolset.context) }
                let prompt = self.overridePrompt
                let requestContext = [toolset.context, prompt, summary.map { "Earlier conversation summary. Use it as context, and prefer newer messages if there is a conflict.\n\($0.summary)" }]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
                var executedToolCalls = 0
                var finishedByTool = false

                for _ in 0...(AgentRuntime.maxToolCallsPerTurn + 1) {
                    try Task.checkCancellation()
                    let saved = try AppDatabase.shared.messages(for: self.conversation.id)
                    let turns = self.visibleTurns(saved, summary: summary)
                    let availableTools = waitingForRegeneration == nil && executedToolCalls < AgentRuntime.maxToolCallsPerTurn ? toolset.tools : []
                    let response = try await self.client.stream(
                        provider: self.provider,
                        turns: turns,
                        assistant: self.requestAssistant,
                        additionalSystemContext: requestContext,
                        tools: availableTools,
                        selectedModel: self.provider.model,
                        reasoning: ModelCapabilities.load(self.provider).reasoning ? UserDefaults.standard.string(forKey: "reasoning." + self.provider.id) : nil,
                        search: self.useWebSearch,
                        allowVideoUpload: true,
                        onReasoning: { [weak self] delta in
                            self?.liveReasoning += delta
                            self?.appendToTranscript("")
                        }
                    ) { [weak self] delta in
                        partialResponse += delta
                        self?.appendToTranscript(delta)
                    }

                    if response.toolCalls.isEmpty {
                        guard !response.text.isEmpty else { throw OpenAICompatibleClient.ClientError.invalidStream }
                        try Task.checkCancellation()
                        try self.saveReply(response)
                        ReplyNotifications.postIfNeeded(for:self.conversation.id)
                        completed = true
                        if self.voiceMode || UserDefaults.standard.bool(forKey: "chat.autoSpeak") {
                            self.speakText(response.text)
                        }
                        break
                    }

                    let callsPayload = StoredAgentToolCallsPayload(format: "rikkars-tool-calls-v1", text: response.text, toolCalls: response.toolCalls, signedThinking:response.signedThinking)
                    let encodedCalls = String(data: try JSONEncoder().encode(callsPayload), encoding: .utf8) ?? response.text
                    try AppDatabase.shared.append(MessageRecord(
                        id: UUID().uuidString,
                        conversationID: self.conversation.id,
                        role: "assistant",
                        content: encodedCalls,
                        createdAt: Date().timeIntervalSince1970
                    ))
                    partialResponse = ""
                    liveStreamingText = ""
                    liveReasoning = ""
                    self.renderSavedMessages()

                    for call in response.toolCalls {
                        try Task.checkCancellation()
                        let result: String
                        if let tool = toolset.tools.first(where: { $0.name == call.function.name }) {
                            if executedToolCalls >= AgentRuntime.maxToolCallsPerTurn && tool.name != "finish_work" {
                                result = "Tool call budget reached. Complete the response without calling more tools."
                            } else {
                                result = await AgentRuntime.run(tool, call: call) { [weak self] prompt in
                                    guard let self else { return false }
                                    return await self.requestToolApproval(prompt)
                                }
                                executedToolCalls += 1
                                if tool.name == "finish_work" { finishedByTool = true }
                            }
                        } else {
                            result = "Tool error: the requested tool is not available in this conversation."
                        }
                        let payload = StoredToolResultPayload(format: "rikkars-tool-result-v1", toolCallID: call.id, name: call.function.name, result: result)
                        let stored = String(data: try JSONEncoder().encode(payload), encoding: .utf8) ?? result
                        try AppDatabase.shared.append(MessageRecord(
                            id: UUID().uuidString,
                            conversationID: self.conversation.id,
                            role: "tool",
                            content: stored,
                            createdAt: Date().timeIntervalSince1970
                        ))
                    }
                    if finishedByTool { completed = true; break }
                    self.renderSavedMessages()
                }
            } catch {
                let cancelled = Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled
                if self.waitingForRegeneration == nil && !partialResponse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let content = cancelled ? partialResponse + "\n\n（已停止生成）" : partialResponse
                    try? AppDatabase.shared.append(MessageRecord(id: UUID().uuidString, conversationID: self.conversation.id, role: "assistant", content: content, createdAt: Date().timeIntervalSince1970))
                }
                guard !cancelled else { return }
                self.lastRequestFailed = true
                self.showRequestError(error)
            }
        }
        renderSavedMessages()
        updateNavigationActions()
        updateSendButtonState()
    }

    func requestToolApproval(_ prompt: String) async -> Bool {
        guard viewIfLoaded?.window != nil else { return false }
        let box = ToolApprovalContinuationBox()
        pendingApprovalBox = box
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                box.install(continuation)
                let alert = UIAlertController(title: "确认工具操作", message: prompt, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "拒绝", style: .cancel) { _ in box.resolve(false) })
                alert.addAction(UIAlertAction(title: "允许一次", style: .default) { _ in box.resolve(true) })
                box.onResolve = { [weak self, weak alert] _ in
                    if self?.pendingApprovalBox === box {
                        self?.pendingApprovalBox = nil
                        self?.pendingApprovalAlert = nil
                    }
                    if alert?.presentingViewController != nil { alert?.dismiss(animated: true) }
                }
                pendingApprovalAlert = alert
                present(alert, animated: true)
            }
        } onCancel: {
            Task { @MainActor in box.resolve(false) }
        }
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

@MainActor
final class ToolApprovalContinuationBox {
    private var continuation: CheckedContinuation<Bool, Never>?
    private var resolvedValue: Bool?
    var onResolve: ((Bool) -> Void)?

    func install(_ continuation: CheckedContinuation<Bool, Never>) {
        if let resolvedValue {
            continuation.resume(returning: resolvedValue)
        } else {
            self.continuation = continuation
        }
    }

    func resolve(_ value: Bool) {
        guard resolvedValue == nil else { return }
        resolvedValue = value
        let continuation = self.continuation
        self.continuation = nil
        continuation?.resume(returning: value)
        onResolve?(value)
    }
}

struct ChatPromptPreset: Codable {
    let id: String
    let name: String
    let prompt: String
}


struct MarkdownMessageRenderer {
    static func render(_ source: String, baseFont: UIFont, textColor: UIColor) -> NSAttributedString {
        guard let parsed = try? AttributedString(markdown: source, options: .init(interpretedSyntax: .full)) else {
            return NSAttributedString(string: source, attributes: [.font: baseFont, .foregroundColor: textColor])
        }
        let output = NSMutableAttributedString()
        var lastBlock: Int?
        for run in parsed.runs {
            let text = String(parsed[run.range].characters)
            guard !text.isEmpty else { continue }
            let components = run.presentationIntent?.components ?? []
            var header: Int?
            var listNumber: Int?
            var ordered = false
            var quote = false
            var isCodeBlock = false
            for part in components {
                switch part.kind {
                case .header(let level): header = level
                case .listItem(let index): if listNumber == nil { listNumber = index }
                case .orderedList: ordered = true
                case .blockQuote: quote = true
                case .codeBlock: isCodeBlock = true
                default: break
                }
            }
            let block = components.first?.identity
            let startsBlock = output.length == 0 || lastBlock != block
            if startsBlock && output.length > 0 && !output.string.hasSuffix("\n") {
                output.append(NSAttributedString(string:"\n",attributes:[.font:baseFont]))
            }
            lastBlock = block
            var font = baseFont
            var traits: UIFontDescriptor.SymbolicTraits = []
            if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true { traits.insert(.traitBold) }
            if run.inlinePresentationIntent?.contains(.emphasized) == true { traits.insert(.traitItalic) }
            if run.inlinePresentationIntent?.contains(.code) == true || isCodeBlock { font = UIFont.monospacedSystemFont(ofSize: baseFont.pointSize * (isCodeBlock ? 0.94 : 0.96), weight: .regular) }
            else if let header { font = UIFont.systemFont(ofSize: baseFont.pointSize + CGFloat(max(1, 5 - header)), weight: .bold) }
            else if !traits.isEmpty, let descriptor = baseFont.fontDescriptor.withSymbolicTraits(baseFont.fontDescriptor.symbolicTraits.union(traits)) { font = UIFont(descriptor: descriptor, size: baseFont.pointSize) }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
            if run.inlinePresentationIntent?.contains(.code) == true || isCodeBlock { attributes[.backgroundColor] = UIColor.secondarySystemBackground }
            if let link = run.link { attributes[.link] = link; attributes[.foregroundColor] = UIColor.link }
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 3
            style.paragraphSpacing = listNumber != nil ? 3 : 7
            if header != nil { style.paragraphSpacingBefore = 6 }
            if quote { style.headIndent = 15; attributes[.foregroundColor] = Ink.onSurfaceVariant }
            if let listNumber, startsBlock {
                style.headIndent = 20
                let marker = ordered ? "\(listNumber). " : "• "
                output.append(NSAttributedString(string:marker,attributes:[.font:baseFont,.foregroundColor:textColor,.paragraphStyle:style]))
            } else if quote && startsBlock {
                output.append(NSAttributedString(string:"▏",attributes:[.font:baseFont,.foregroundColor:Ink.primary]))
            }
            if run.inlinePresentationIntent?.contains(.strikethrough) == true { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            attributes[.paragraphStyle] = style
            output.append(NSAttributedString(string: text, attributes: attributes))
        }
        return output
    }

}

extension ChatViewController: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.resumeVoice() }
    }
}
