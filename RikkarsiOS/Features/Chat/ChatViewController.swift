import SnapKit
import UIKit
import AVFoundation
import UniformTypeIdentifiers
import PDFKit
import IQKeyboardManagerSwift
import Speech

@MainActor
final class ConversationListViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let scopeControl = UISegmentedControl(items: ["会话", "已归档"])
    private var conversations: [ConversationRecord] = []
    private var archivedConversationIDs = Set<String>()
    private var selectedFolder: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "会话"
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "文件夹", style: .plain, target: self, action: #selector(chooseFolder))
        scopeControl.selectedSegmentIndex = 0
        scopeControl.addTarget(self, action: #selector(scopeChanged), for: .valueChanged)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "ConversationCell")
        view.addSubview(scopeControl)
        view.addSubview(tableView)
        scopeControl.snp.makeConstraints {
            $0.top.equalTo(view.safeAreaLayoutGuide).offset(8)
            $0.leading.trailing.equalTo(view.layoutMarginsGuide)
        }
        tableView.snp.makeConstraints {
            $0.top.equalTo(scopeControl.snp.bottom).offset(8)
            $0.leading.trailing.bottom.equalTo(view.safeAreaLayoutGuide)
        }
        reloadConversations()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadConversations()
    }

    private func reloadConversations() {
        do {
            let metadata = try AppDatabase.shared.conversationMetadata()
            archivedConversationIDs = Set(metadata.filter(\.isArchived).map(\.conversationID))
            conversations = try AppDatabase.shared.conversations().filter { conversation in
                archivedConversationIDs.contains(conversation.id) == (scopeControl.selectedSegmentIndex == 1)
                    && (selectedFolder == nil || (selectedFolder == "" ? metadata.first { $0.conversationID == conversation.id }?.folderName == nil : metadata.first { $0.conversationID == conversation.id }?.folderName == selectedFolder))
            }
        } catch {
            conversations = []
            showError("读取会话失败：\(error.localizedDescription)")
        }
        tableView.reloadData()
    }

    @objc private func scopeChanged() {
        title = scopeControl.selectedSegmentIndex == 0 ? "会话" : "已归档"
        reloadConversations()
    }

    @objc private func chooseFolder() {
        let folders = (try? AppDatabase.shared.folderNames()) ?? []
        let alert = UIAlertController(title: "筛选文件夹", message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "全部会话", style: .default) { [weak self] _ in self?.selectedFolder = nil; self?.reloadConversations() })
        alert.addAction(UIAlertAction(title: "未分类", style: .default) { [weak self] _ in self?.selectedFolder = ""; self?.reloadConversations() })
        folders.forEach { name in
            alert.addAction(UIAlertAction(title: name, style: .default) { [weak self] _ in self?.selectedFolder = name; self?.reloadConversations() })
        }
        alert.addAction(UIAlertAction(title: "管理文件夹…", style: .default) { [weak self] _ in self?.manageFolders() })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = alert.popoverPresentationController { popover.barButtonItem = navigationItem.leftBarButtonItem }
        present(alert, animated: true)
    }

    private func manageFolders() {
        let folders = (try? AppDatabase.shared.folderNames()) ?? []
        guard !folders.isEmpty else { showError("还没有文件夹。可在会话菜单中创建文件夹。"); return }
        let menu = UIAlertController(title: "管理文件夹", message: "删除文件夹会将其中的会话移到未分类。", preferredStyle: .actionSheet)
        for folder in folders {
            menu.addAction(UIAlertAction(title: "重命名「\(folder)」", style: .default) { [weak self] _ in self?.renameFolder(folder) })
            menu.addAction(UIAlertAction(title: "删除「\(folder)」", style: .destructive) { [weak self] _ in self?.confirmDeleteFolder(folder) })
        }
        menu.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = menu.popoverPresentationController { popover.barButtonItem = navigationItem.leftBarButtonItem }
        present(menu, animated: true)
    }

    private func renameFolder(_ oldName: String) {
        let alert = UIAlertController(title: "重命名文件夹", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.text = oldName }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self, let name = alert?.textFields?.first?.text else { return }
            do { try AppDatabase.shared.renameFolder(oldName, to: name); if self.selectedFolder == oldName { self.selectedFolder = name }; self.reloadConversations() }
            catch { self.showError("重命名失败：\(error.localizedDescription)") }
        })
        present(alert, animated: true)
    }

    private func confirmDeleteFolder(_ name: String) {
        let alert = UIAlertController(title: "删除文件夹？", message: "文件夹中的会话会保留并移到未分类。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            do { try AppDatabase.shared.deleteFolder(name); if self?.selectedFolder == name { self?.selectedFolder = nil }; self?.reloadConversations() }
            catch { self?.showError("删除失败：\(error.localizedDescription)") }
        })
        present(alert, animated: true)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { conversations.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ConversationCell", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = conversations[indexPath.row].title
        let item = conversations[indexPath.row]
        let date = Date(timeIntervalSince1970: item.createdAt).formatted(date: .abbreviated, time: .shortened)
        let folder = (try? AppDatabase.shared.conversationMetadata().first { $0.conversationID == item.id }?.folderName) ?? nil
        content.secondaryText = folder.map { "\(date) · 📁 \($0)" } ?? date
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let conversation = conversations[indexPath.row]
        guard let provider = try? AppDatabase.shared.providers().first(where: { $0.id == conversation.providerID }) else { return }
        let assistantID = try? AppDatabase.shared.assistantID(forConversation: conversation.id)
        let assistant = (try? AppDatabase.shared.assistants())?.first { $0.id == assistantID }
        navigationController?.pushViewController(ChatViewController(conversation: conversation, provider: provider, assistant: assistant), animated: true)
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let conversation = conversations[indexPath.row]
        let rename = UIContextualAction(style: .normal, title: "重命名") { [weak self] _, _, completion in
            completion(true)
            self?.rename(conversation)
        }
        rename.backgroundColor = .systemBlue
        let delete = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, completion in
            completion(true)
            self?.confirmDelete(conversation)
        }
        return UISwipeActionsConfiguration(actions: [delete, rename])
    }

    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        let conversation = conversations[indexPath.row]
        let isArchived = archivedConversationIDs.contains(conversation.id)
        return UIContextMenuConfiguration(identifier: conversation.id as NSString, previewProvider: nil) { [weak self] _ in
            let archiveTitle = isArchived ? "移出归档" : "归档"
            let archiveSymbol = isArchived ? "tray.and.arrow.up" : "archivebox"
            let archive = UIAction(title: archiveTitle, image: UIImage(systemName: archiveSymbol)) { _ in
                do {
                    try AppDatabase.shared.setArchived(!isArchived, conversationID: conversation.id)
                    self?.reloadConversations()
                } catch {
                    self?.showError("更新归档状态失败：\(error.localizedDescription)")
                }
            }
            let rename = UIAction(title: "重命名", image: UIImage(systemName: "pencil")) { _ in
                self?.rename(conversation)
            }
            let delete = UIAction(title: "删除", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                self?.confirmDelete(conversation)
            }
            let folderNames = (try? AppDatabase.shared.folderNames()) ?? []
            let folderActions = folderNames.map { name in
                UIAction(title: name, image: UIImage(systemName: "folder")) { _ in
                    do { try AppDatabase.shared.setFolder(name, conversationID: conversation.id); self?.reloadConversations() }
                    catch { self?.showError("移动会话失败：\(error.localizedDescription)") }
                }
            }
            let createFolder = UIAction(title: "新建文件夹…", image: UIImage(systemName: "folder.badge.plus")) { _ in self?.createFolder(for: conversation) }
            let folderMenu = UIMenu(title: "移动到文件夹", image: UIImage(systemName: "folder"), children: folderActions + [createFolder])
            var actions: [UIMenuElement] = [archive, rename, folderMenu]
            let currentFolder = (try? AppDatabase.shared.conversationMetadata())?.first { $0.conversationID == conversation.id }?.folderName
            if currentFolder != nil {
                actions.append(UIAction(title: "移出文件夹", image: UIImage(systemName: "folder.badge.minus")) { _ in
                    do { try AppDatabase.shared.setFolder(nil, conversationID: conversation.id); self?.reloadConversations() }
                    catch { self?.showError("更新文件夹失败：\(error.localizedDescription)") }
                })
            }
            actions.append(delete)
            return UIMenu(children: actions)
        }
    }

    private func createFolder(for conversation: ConversationRecord) {
        let alert = UIAlertController(title: "新建文件夹", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "文件夹名称"; $0.autocapitalizationType = .words }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "创建并移动", style: .default) { [weak self, weak alert] _ in
            guard let self, let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return }
            do { try AppDatabase.shared.setFolder(name, conversationID: conversation.id); self.reloadConversations() }
            catch { self.showError("创建文件夹失败：\(error.localizedDescription)") }
        })
        present(alert, animated: true)
    }

    private func rename(_ conversation: ConversationRecord) {
        let alert = UIAlertController(title: "重命名会话", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.text = conversation.title; $0.clearButtonMode = .whileEditing }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self,
                  let title = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty else { return }
            var updated = conversation
            updated.title = title
            do {
                try AppDatabase.shared.save(updated)
                self.reloadConversations()
            } catch {
                self.showError("重命名失败：\(error.localizedDescription)")
            }
        })
        present(alert, animated: true)
    }

    private func confirmDelete(_ conversation: ConversationRecord) {
        let alert = UIAlertController(title: "删除会话？", message: "“\(conversation.title)”及其中的消息将被永久删除。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            do {
                try AppDatabase.shared.deleteConversation(id: conversation.id)
                self?.reloadConversations()
            } catch {
                self?.showError("删除失败：\(error.localizedDescription)")
            }
        })
        present(alert, animated: true)
    }

    private func showError(_ message: String) {
        let alert = UIAlertController(title: "操作失败", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}

@MainActor
final class ChatViewController: UIViewController, UIDocumentPickerDelegate, UITextViewDelegate {
    private var conversation: ConversationRecord
    private let provider: ProviderRecord
    private let assistant: AssistantRecord?
    private let transcriptScrollView = UIScrollView()
    private let messageStack = UIStackView()
    private let transcriptView = UITextView()
    private let inputViewBox = UITextView()
    private let inputPlaceholder = UILabel()
    private let composer = UIView()
    private let sendButton = UIButton(type: .system)
    private let attachButton = UIButton(type: .system)
    private let voiceButton = UIButton(type: .system)
    private let audioEngine = AVAudioEngine()
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: Locale.preferredLanguages.first ?? "zh-CN"))
    private var speechRequest: SFSpeechAudioBufferRecognitionRequest?
    private var speechTask: SFSpeechRecognitionTask?
    private var voiceDraftPrefix = ""
    private var pendingImages: [Data] = []
    private var isProcessingAttachments = false
    private var sendingTask: Task<Void, Never>?
    private var compressionTask: Task<Void, Never>?
    private var isCompressingContext = false
    private var inputHeightConstraint: Constraint?
    private var composerSafeAreaBottomConstraint: Constraint?
    private var composerKeyboardBottomConstraints: [Constraint] = []
    private var lastRequestFailed = false
    private lazy var retryButtonItem = UIBarButtonItem(title: "重试", style: .plain, target: self, action: #selector(retryLastRequest))
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var pendingDocumentContext: [String] = []
    private var pendingApprovalAlert: UIAlertController?
    private var pendingApprovalBox: ToolApprovalContinuationBox?
    private var liveStreamingText = ""
    private var liveStreamingStartedAt: Date?
    private let minimumComposerTextHeight: CGFloat = 52
    private let maximumComposerTextHeight: CGFloat = 132

    init(conversation: ConversationRecord, provider: ProviderRecord, assistant: AssistantRecord? = nil) {
        self.conversation = conversation
        self.provider = provider
        self.assistant = assistant
        super.init(nibName: nil, bundle: nil)
        title = conversation.title
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        sendingTask?.cancel()
        compressionTask?.cancel()
        speechTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(title: "压缩", style: .plain, target: self, action: #selector(compressContext)),
            UIBarButtonItem(title: "朗读", style: .plain, target: self, action: #selector(speakLatestReply)),
            UIBarButtonItem(title: "创建分支", style: .plain, target: self, action: #selector(createBranch))
        ]
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "提示词", style: .plain, target: self, action: #selector(showPromptPresets))
        transcriptScrollView.alwaysBounceVertical = true
        transcriptScrollView.keyboardDismissMode = .interactive
        transcriptScrollView.showsVerticalScrollIndicator = false
        messageStack.axis = .vertical
        messageStack.alignment = .fill
        messageStack.spacing = 26
        transcriptScrollView.addSubview(messageStack)

        // This remains as an accessibility and UI-test mirror. The visible transcript is the message stack above.
        transcriptView.isEditable = false
        transcriptView.isSelectable = false
        transcriptView.isUserInteractionEnabled = false
        transcriptView.backgroundColor = .clear
        transcriptView.textColor = .clear
        transcriptView.tintColor = .clear
        transcriptView.alpha = 0.01
        transcriptView.font = .preferredFont(forTextStyle: .body)
        transcriptView.accessibilityIdentifier = "chat.transcript"
        inputViewBox.font = .preferredFont(forTextStyle: .body)
        inputViewBox.backgroundColor = .secondarySystemBackground
        inputViewBox.layer.cornerRadius = 12
        inputViewBox.textContainerInset = UIEdgeInsets(top: 14, left: 8, bottom: 14, right: 8)
        inputViewBox.isScrollEnabled = false
        inputViewBox.delegate = self
        inputViewBox.returnKeyType = .default
        inputViewBox.text = ""
        inputViewBox.accessibilityIdentifier = "chat.composer"
        inputPlaceholder.text = "发送消息…"
        inputPlaceholder.font = .preferredFont(forTextStyle: .body)
        inputPlaceholder.textColor = .placeholderText
        inputPlaceholder.isUserInteractionEnabled = false
        inputViewBox.addSubview(inputPlaceholder)
        inputPlaceholder.snp.makeConstraints {
            $0.top.equalToSuperview().offset(inputViewBox.textContainerInset.top)
            $0.leading.equalToSuperview().offset(inputViewBox.textContainerInset.left + 5)
            $0.trailing.lessThanOrEqualToSuperview().inset(8)
        }
        sendButton.setImage(UIImage(systemName: "arrow.up.circle.fill"), for: .normal)
        sendButton.tintColor = .systemBlue
        sendButton.accessibilityLabel = "发送"
        sendButton.accessibilityIdentifier = "chat.send"
        sendButton.addTarget(self, action: #selector(send), for: .touchUpInside)
        attachButton.setImage(UIImage(systemName: "paperclip"), for: .normal)
        attachButton.accessibilityLabel = "添加图片或文档"
        attachButton.accessibilityIdentifier = "chat.attach"
        attachButton.addTarget(self, action: #selector(chooseImages), for: .touchUpInside)
        voiceButton.setImage(UIImage(systemName: "mic"), for: .normal)
        voiceButton.tintColor = .secondaryLabel
        voiceButton.accessibilityLabel = "语音输入"
        voiceButton.accessibilityIdentifier = "chat.voiceInput"
        voiceButton.addTarget(self, action: #selector(toggleVoiceInput), for: .touchUpInside)

        composer.addSubview(inputViewBox)
        composer.addSubview(attachButton)
        composer.addSubview(voiceButton)
        composer.addSubview(sendButton)
        view.addSubview(transcriptScrollView)
        view.addSubview(transcriptView)
        view.addSubview(composer)
        transcriptScrollView.snp.makeConstraints {
            $0.top.leading.trailing.equalTo(view.safeAreaLayoutGuide)
            $0.bottom.equalTo(composer.snp.top)
        }
        messageStack.snp.makeConstraints {
            $0.edges.equalTo(transcriptScrollView.contentLayoutGuide).inset(UIEdgeInsets(top: 18, left: 18, bottom: 24, right: 18))
            $0.width.equalTo(transcriptScrollView.frameLayoutGuide).offset(-36)
        }
        transcriptView.snp.makeConstraints {
            $0.top.leading.equalTo(view.safeAreaLayoutGuide)
            $0.width.height.equalTo(1)
        }
        composer.snp.makeConstraints {
            $0.leading.trailing.equalTo(view.safeAreaLayoutGuide)
            $0.height.greaterThanOrEqualTo(74)
            self.composerSafeAreaBottomConstraint = $0.bottom.equalTo(view.safeAreaLayoutGuide).constraint
        }
        view.keyboardLayoutGuide.followsUndockedKeyboard = true
        composerKeyboardBottomConstraints = composer.snp.prepareConstraints {
            $0.bottom.equalTo(view.keyboardLayoutGuide.snp.top).offset(-8)
        }
        composerKeyboardBottomConstraints.forEach { $0.deactivate() }
        inputViewBox.snp.makeConstraints {
            $0.top.equalToSuperview().offset(8)
            $0.leading.equalTo(voiceButton.snp.trailing).offset(2)
            $0.bottom.equalToSuperview().inset(8)
            self.inputHeightConstraint = $0.height.equalTo(minimumComposerTextHeight).constraint
        }
        attachButton.snp.makeConstraints { $0.leading.equalToSuperview().offset(8); $0.centerY.equalTo(inputViewBox); $0.width.height.equalTo(38) }
        voiceButton.snp.makeConstraints { $0.leading.equalTo(attachButton.snp.trailing).offset(1); $0.centerY.equalTo(inputViewBox); $0.width.height.equalTo(38) }
        sendButton.snp.makeConstraints {
            $0.leading.equalTo(inputViewBox.snp.trailing).offset(8)
            $0.trailing.equalToSuperview().inset(16)
            $0.centerY.equalTo(inputViewBox)
            $0.width.height.equalTo(42)
        }
        updateSendButtonState()
        renderSavedMessages()
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillShow(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if audioEngine.isRunning { stopVoiceInput() }
        if isMovingFromParent || isBeingDismissed { speechSynthesizer.stopSpeaking(at: .immediate) }
    }

    @objc private func keyboardWillShow(_ notification: Notification) { setComposerForKeyboard(isVisible: true, notification: notification) }
    @objc private func keyboardWillHide(_ notification: Notification) { setComposerForKeyboard(isVisible: false, notification: notification) }

    private func setComposerForKeyboard(isVisible: Bool, notification: Notification) {
        if isVisible {
            composerSafeAreaBottomConstraint?.deactivate()
            composerKeyboardBottomConstraints.forEach { $0.activate() }
        } else {
            composerKeyboardBottomConstraints.forEach { $0.deactivate() }
            composerSafeAreaBottomConstraint?.activate()
        }
        let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        let curve = notification.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 7
        UIView.animate(withDuration: duration, delay: 0, options: UIView.AnimationOptions(rawValue: curve << 16)) {
            self.view.layoutIfNeeded()
        }
    }

    func textViewDidChange(_ textView: UITextView) {
        inputPlaceholder.isHidden = !textView.text.isEmpty
        updateComposerTextHeight()
        updateSendButtonState()
    }

    private func updateComposerTextHeight() {
        guard inputViewBox.bounds.width > 0 else { return }
        let fittingSize = CGSize(width: inputViewBox.bounds.width, height: .greatestFiniteMagnitude)
        let measuredHeight = inputViewBox.sizeThatFits(fittingSize).height
        let targetHeight = min(maximumComposerTextHeight, max(minimumComposerTextHeight, measuredHeight))
        inputViewBox.isScrollEnabled = measuredHeight > maximumComposerTextHeight
        inputHeightConstraint?.update(offset: targetHeight)
        UIView.animate(withDuration: 0.12) { self.view.layoutIfNeeded() }
    }

    private func updateSendButtonState() {
        if sendingTask != nil {
            sendButton.setImage(UIImage(systemName: "stop.circle.fill"), for: .normal)
            sendButton.accessibilityLabel = "停止生成"
            sendButton.isEnabled = true
            sendButton.alpha = 1
            return
        }
        sendButton.setImage(UIImage(systemName: "arrow.up.circle.fill"), for: .normal)
        sendButton.accessibilityLabel = "发送"
        let hasText = !inputViewBox.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        sendButton.isEnabled = compressionTask == nil && !isProcessingAttachments && (hasText || !pendingImages.isEmpty || !pendingDocumentContext.isEmpty)
        sendButton.alpha = sendButton.isEnabled ? 1 : 0.45
    }

    private func renderSavedMessages() {
        let messages = (try? AppDatabase.shared.messages(for: conversation.id)) ?? []
        messageStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        var accessibilityParts: [String] = []
        for message in messages {
            let visible = displayContent(message.content)
            accessibilityParts.append((message.role == "user" ? "你" : message.role == "tool" ? "工具" : provider.name) + "\n" + visible)
            messageStack.addArrangedSubview(makeMessageRow(role: message.role, storedContent: message.content))
        }

        if sendingTask != nil || !liveStreamingText.isEmpty {
            let elapsed = liveStreamingStartedAt.map { max(1, Int(Date().timeIntervalSince($0).rounded())) }
            let liveContent = liveStreamingText.isEmpty ? "" : liveStreamingText
            messageStack.addArrangedSubview(makeMessageRow(role: "assistant", storedContent: liveContent, isLive: true, thinkingDuration: elapsed))
            if !liveContent.isEmpty { accessibilityParts.append("\(provider.name)\n\(liveContent)") }
        }

        transcriptView.text = accessibilityParts.joined(separator: "\n\n")
        DispatchQueue.main.async { [weak self] in
            self?.transcriptScrollView.layoutIfNeeded()
            self?.scrollTranscriptToBottom()
        }
    }

    private func makeMessageRow(role: String, storedContent: String, isLive: Bool = false, thinkingDuration: Int? = nil) -> UIView {
        let row = UIView()
        row.backgroundColor = .clear

        if role == "user" {
            let bubble = makeRichTextView(renderMessageBody(storedContent), inset: UIEdgeInsets(top: 11, left: 16, bottom: 12, right: 16))
            bubble.backgroundColor = UIColor(red: 0.93, green: 0.95, blue: 1.0, alpha: 1)
            bubble.layer.cornerRadius = 24
            bubble.layer.cornerCurve = .continuous
            row.addSubview(bubble)
            bubble.snp.makeConstraints {
                $0.top.bottom.trailing.equalToSuperview()
                $0.leading.greaterThanOrEqualToSuperview().offset(52)
                $0.width.lessThanOrEqualTo(row.snp.width).multipliedBy(0.82)
            }
            return row
        }

        let content = UIStackView()
        content.axis = .vertical
        content.alignment = .fill
        content.spacing = 9
        row.addSubview(content)
        content.snp.makeConstraints { $0.edges.equalToSuperview() }

        let duration = thinkingDuration ?? 1
        let thinking = UIButton(type: .system)
        thinking.contentHorizontalAlignment = .left
        thinking.titleLabel?.font = .preferredFont(forTextStyle: .body)
        thinking.setTitle(isLive && liveStreamingText.isEmpty ? "正在思考…" : "已思考（用时 \(duration) 秒）  ›", for: .normal)
        thinking.setTitleColor(.secondaryLabel, for: .normal)
        thinking.accessibilityLabel = isLive && liveStreamingText.isEmpty ? "正在思考" : "已思考，用时 \(duration) 秒"
        thinking.isUserInteractionEnabled = false
        content.addArrangedSubview(thinking)

        if !storedContent.isEmpty {
            let body = makeRichTextView(renderMessageBody(storedContent), inset: .zero)
            content.addArrangedSubview(body)
        }
        return row
    }

    private func makeRichTextView(_ attributedText: NSAttributedString, inset: UIEdgeInsets) -> UITextView {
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

    private func displayContent(_ stored: String) -> String {
        if let calls = StoredAgentToolCallsPayload.decode(stored) { return calls.displayText }
        if let result = StoredToolResultPayload.decode(stored) { return result.displayText }
        guard let payload = StoredChatPayload.decode(stored) else { return stored }
        return payload.text
    }

    private func renderMessageBody(_ stored: String) -> NSAttributedString {
        if let calls = StoredAgentToolCallsPayload.decode(stored) {
            return MarkdownMessageRenderer.render(calls.displayText, baseFont: .preferredFont(forTextStyle: .body), textColor: .label)
        }
        if let result = StoredToolResultPayload.decode(stored) {
            return MarkdownMessageRenderer.render(result.displayText, baseFont: .preferredFont(forTextStyle: .body), textColor: .secondaryLabel)
        }
        guard let payload = StoredChatPayload.decode(stored) else {
            return MarkdownMessageRenderer.render(stored, baseFont: .preferredFont(forTextStyle: .body), textColor: .label)
        }
        let result = NSMutableAttributedString(string: "")
        if !payload.text.isEmpty {
            result.append(MarkdownMessageRenderer.render(payload.text, baseFont: .preferredFont(forTextStyle: .body), textColor: .label))
        }
        let maximumWidth = max(180, UIScreen.main.bounds.width - 72)
        for encoded in payload.imageJPEGBase64 {
            guard let data = Data(base64Encoded: encoded), let image = UIImage(data: data) else { continue }
            let attachment = NSTextAttachment()
            attachment.image = image
            let scale = min(1, maximumWidth / max(image.size.width, 1))
            attachment.bounds = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
            result.append(NSAttributedString(string: "\n"))
            result.append(NSAttributedString(attachment: attachment))
        }
        return result
    }

    @objc private func chooseImages() {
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
                    if ["mp3", "m4a", "wav", "aiff", "aif", "caf", "aac", "mp4", "mov", "m4v"].contains(ext) {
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
            let count = self.pendingImages.count + self.pendingDocumentContext.count
            self.title = count == 0 ? self.conversation.title : "\(self.conversation.title) · 已选 \(count) 个附件"
            self.updateSendButtonState()
            if !failures.isEmpty { self.showError("部分附件未能加入会话。\n" + failures.joined(separator: "\n")) }
        }
    }

    private enum AttachmentError: LocalizedError {
        case unsupported(String)
        var errorDescription: String? { if case let .unsupported(message) = self { return message }; return nil }
    }

    private func transcribeMedia(at sourceURL: URL, isVideo: Bool) async throws -> String {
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
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                exporter.exportAsynchronously {
                    switch exporter.status {
                    case .completed: continuation.resume()
                    case .cancelled: continuation.resume(throwing: CancellationError())
                    default: continuation.resume(throwing: exporter.error ?? AttachmentError.unsupported("视频音轨导出失败。"))
                    }
                }
            }
            audioURL = destination
            temporaryURL = destination
        }
        defer { if let temporaryURL { try? FileManager.default.removeItem(at: temporaryURL) } }
        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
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

    private static func readTextDocument(data: Data, fileExtension: String) -> String? {
        if fileExtension.lowercased() == "rtf" {
            return try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil).string
        }
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { return nil }
        return text
    }

    @objc private func toggleVoiceInput() {
        if audioEngine.isRunning {
            stopVoiceInput()
            return
        }
        guard speechRecognizer?.isAvailable == true else { showError("当前设备的语音识别服务不可用。"); return }
        SFSpeechRecognizer.requestAuthorization { [weak self] speechStatus in
            guard let self else { return }
            AVAudioSession.sharedInstance().requestRecordPermission { microphoneAllowed in
                DispatchQueue.main.async {
                    guard speechStatus == .authorized, microphoneAllowed else {
                        self.showError("语音输入需要语音识别和麦克风权限，请在系统设置中允许后重试。")
                        return
                    }
                    self.startVoiceInput()
                }
            }
        }
    }

    private func startVoiceInput() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            speechRequest = request
            voiceDraftPrefix = inputViewBox.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let input = audioEngine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                request.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            voiceButton.setImage(UIImage(systemName: "stop.circle.fill"), for: .normal)
            voiceButton.tintColor = .systemRed
            speechTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let result {
                        let phrase = result.bestTranscription.formattedString
                        self.inputViewBox.text = [self.voiceDraftPrefix, phrase].filter { !$0.isEmpty }.joined(separator: " ")
                        self.textViewDidChange(self.inputViewBox)
                    }
                    if error != nil || result?.isFinal == true { self.stopVoiceInput() }
                }
            }
        } catch {
            stopVoiceInput()
            showError("无法启动语音输入：\(error.localizedDescription)")
        }
    }

    private func stopVoiceInput() {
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
        voiceButton.tintColor = .secondaryLabel
    }

    @objc private func createBranch() {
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
            if let popover = picker.popoverPresentationController { popover.barButtonItem = navigationItem.rightBarButtonItem }
            present(picker, animated: true)
        } catch { showError("读取会话消息失败：\(error.localizedDescription)") }
    }

    private func openBranch(through messageID: String) {
        do {
            let (branch, assistantID) = try AppDatabase.shared.createConversationBranch(from: conversation.id, through: messageID)
            let branchAssistant = (try AppDatabase.shared.assistants()).first { $0.id == assistantID }
            navigationController?.pushViewController(ChatViewController(conversation: branch, provider: provider, assistant: branchAssistant), animated: true)
        } catch { showError("创建分支失败：\(error.localizedDescription)") }
    }

    @objc private func showPromptPresets() {
        let presets = (try? JSONDecoder().decode([ChatPromptPreset].self, from: Data(contentsOf: Self.promptPresetURL))) ?? []
        let menu = UIAlertController(title: "提示词预设", message: "点选插入输入框。", preferredStyle: .actionSheet)
        for preset in presets {
            menu.addAction(UIAlertAction(title: preset.name, style: .default) { [weak self] _ in
                guard let self else { return }
                self.inputViewBox.text = [self.inputViewBox.text, preset.prompt].filter { !$0.isEmpty }.joined(separator: "\n")
            })
        }
        menu.addAction(UIAlertAction(title: "保存当前输入为预设…", style: .default) { [weak self] _ in self?.savePromptPreset() })
        if !presets.isEmpty {
            menu.addAction(UIAlertAction(title: "删除预设…", style: .destructive) { [weak self] _ in self?.deletePromptPreset(presets) })
        }
        menu.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = menu.popoverPresentationController { popover.barButtonItem = navigationItem.leftBarButtonItem }
        present(menu, animated: true)
    }

    private static var promptPresetURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("chat-prompt-presets.json")
    }

    private func savePromptPreset() {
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

    private func deletePromptPreset(_ presets: [ChatPromptPreset]) {
        let menu = UIAlertController(title: "删除提示词预设", message: nil, preferredStyle: .actionSheet)
        presets.forEach { preset in menu.addAction(UIAlertAction(title: preset.name, style: .destructive) { [weak self] _ in
            let remaining = presets.filter { $0.id != preset.id }
            do { try JSONEncoder().encode(remaining).write(to: Self.promptPresetURL, options: .atomic) }
            catch { self?.showError("删除失败：\(error.localizedDescription)") }
        }) }
        menu.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = menu.popoverPresentationController { popover.barButtonItem = navigationItem.leftBarButtonItem }
        present(menu, animated: true)
    }

    @objc private func speakLatestReply() {
        if speechSynthesizer.isSpeaking { speechSynthesizer.stopSpeaking(at: .immediate); return }
        guard let message = (try? AppDatabase.shared.messages(for: conversation.id).last(where: { $0.role == "assistant" })) else {
            showError("当前会话没有可朗读的回复。"); return
        }
        speakText(displayContent(message.content))
    }

    @objc private func toggleAutoSpeak() {
        let enabled = !UserDefaults.standard.bool(forKey: "chat.autoSpeak")
        UserDefaults.standard.set(enabled, forKey: "chat.autoSpeak")
        updateNavigationActions()
        showNotice(title: enabled ? "已开启自动朗读" : "已关闭自动朗读", message: enabled ? "新的助手回复完成后会自动朗读。" : "助手回复仍可通过“朗读”手动播放。")
    }

    private func speakText(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if speechSynthesizer.isSpeaking { speechSynthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.preferredLanguages.first ?? "zh-CN")
        speechSynthesizer.speak(utterance)
    }

    @objc private func compressContext() {
        guard sendingTask == nil, compressionTask == nil else { showError("请等当前请求完成后再压缩上下文。"); return }
        do {
            let messages = try AppDatabase.shared.messages(for: conversation.id)
            guard messages.count >= 4, let last = messages.last else { showError("至少需要两轮消息后才能压缩上下文。"); return }
            let transcript = messages.map { message -> String in
                let content: String
                if let stored = StoredChatPayload.decode(message.content) { content = stored.text + (stored.imageJPEGBase64.isEmpty ? "" : " [含图片附件]") }
                else if let calls = StoredAgentToolCallsPayload.decode(message.content) { content = calls.displayText }
                else if let result = StoredToolResultPayload.decode(message.content) { content = result.displayText }
                else { content = message.content }
                let role = ["user": "用户", "assistant": "助手", "tool": "工具"][message.role] ?? message.role
                return "\(role)：\(content)"
            }.joined(separator: "\n")
            let prompt = "请把以下对话压缩成可供后续模型继续使用的事实摘要。保留用户目标、约束、已做决定、未完成事项、关键名称和数字。区分事实与推测，不要补充不存在的信息，使用用户所用语言。只返回摘要。\n\n对话记录：\n\(String(transcript.suffix(36_000)))"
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
                    _ = try await OpenAICompatibleClient().stream(provider: self.provider, turns: [ChatTurn(role: "user", content: prompt)]) { generated += $0 }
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

    @objc private func send() {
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
        let typedText = inputViewBox.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = ([typedText] + pendingDocumentContext).filter { !$0.isEmpty }.joined(separator: "\n\n")
        guard (!text.isEmpty || !pendingImages.isEmpty), sendingTask == nil, !isProcessingAttachments else { return }
        let images = pendingImages
        var updatedConversation = conversation
        do {
            if updatedConversation.title == "新对话" {
                let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "新对话"
                updatedConversation.title = String(firstLine.prefix(40))
            }
            let storedContent: String
            if images.isEmpty { storedContent = text }
            else {
                let payload = StoredChatPayload(format: "rikkars-chat-v1", text: text, imageJPEGBase64: images.map { $0.base64EncodedString() })
                storedContent = String(data: try JSONEncoder().encode(payload), encoding: .utf8) ?? text
            }
            let message = MessageRecord(id: UUID().uuidString, conversationID: conversation.id, role: "user", content: storedContent, createdAt: Date().timeIntervalSince1970)
            try AppDatabase.shared.save(updatedConversation, appending: message, assistantID: assistant?.id)
            conversation = updatedConversation
            pendingImages.removeAll()
            pendingDocumentContext.removeAll()
            inputViewBox.text = ""
            inputPlaceholder.isHidden = false
            updateComposerTextHeight()
            title = conversation.title
            renderSavedMessages()
            updateSendButtonState()
        } catch {
            showError(error.localizedDescription)
            return
        }

        inputViewBox.resignFirstResponder()
        startConversationRequest()
    }

    @objc private func retryLastRequest() {
        guard lastRequestFailed, sendingTask == nil else { return }
        renderSavedMessages()
        startConversationRequest()
    }

    private func startConversationRequest() {
        guard sendingTask == nil, compressionTask == nil else { return }
        lastRequestFailed = false
        liveStreamingText = ""
        liveStreamingStartedAt = Date()
        updateNavigationActions()
        sendingTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.pendingApprovalBox?.resolve(false)
                self.pendingApprovalAlert?.dismiss(animated: true)
                self.pendingApprovalBox = nil
                self.pendingApprovalAlert = nil
                self.sendingTask = nil
                self.updateNavigationActions()
                self.updateSendButtonState()
            }
            var partialResponse = ""
            do {
                let toolset = await AgentRuntime.buildToolset(assistantID: self.assistant?.id)
                let summary = try AppDatabase.shared.conversationSummary(id: self.conversation.id)
                let requestContext = [toolset.context, summary.map { "Earlier conversation summary. Use it as context, and prefer newer messages if there is a conflict.\n\($0.summary)" }]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
                var executedToolCalls = 0
                var finishedByTool = false

                for _ in 0...(AgentRuntime.maxToolCallsPerTurn + 1) {
                    try Task.checkCancellation()
                    let saved = try AppDatabase.shared.messages(for: self.conversation.id)
                    let turns = saved.filter { message in summary == nil || message.createdAt > summary!.coveredThrough }.map(OpenAICompatibleClient.storedTurn)
                    let availableTools = executedToolCalls < AgentRuntime.maxToolCallsPerTurn ? toolset.tools : []
                    let response = try await OpenAICompatibleClient().stream(
                        provider: self.provider,
                        turns: turns,
                        assistant: self.assistant,
                        additionalSystemContext: requestContext,
                        tools: availableTools
                    ) { [weak self] delta in
                        partialResponse += delta
                        self?.appendToTranscript(delta)
                    }

                    if response.toolCalls.isEmpty {
                        guard !response.text.isEmpty else { throw OpenAICompatibleClient.ClientError.invalidStream }
                        try AppDatabase.shared.append(MessageRecord(
                            id: UUID().uuidString,
                            conversationID: self.conversation.id,
                            role: "assistant",
                            content: response.text,
                            createdAt: Date().timeIntervalSince1970
                        ))
                        partialResponse = ""
                        liveStreamingText = ""
                        liveStreamingStartedAt = nil
                        self.lastRequestFailed = false
                        self.renderSavedMessages()
                        if UserDefaults.standard.bool(forKey: "chat.autoSpeak") {
                            self.speakText(response.text)
                        }
                        break
                    }

                    let callsPayload = StoredAgentToolCallsPayload(format: "rikkars-tool-calls-v1", text: response.text, toolCalls: response.toolCalls)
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
                    self.renderSavedMessages()
                    if finishedByTool { break }
                }
                self.lastRequestFailed = false
            } catch is CancellationError {
                if !partialResponse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    try? AppDatabase.shared.append(MessageRecord(id: UUID().uuidString, conversationID: self.conversation.id, role: "assistant", content: partialResponse + "\n\n（已停止生成）", createdAt: Date().timeIntervalSince1970))
                }
                liveStreamingText = ""
                liveStreamingStartedAt = nil
                self.renderSavedMessages()
                return
            } catch {
                if !partialResponse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    try? AppDatabase.shared.append(MessageRecord(id: UUID().uuidString, conversationID: self.conversation.id, role: "assistant", content: partialResponse, createdAt: Date().timeIntervalSince1970))
                    partialResponse = ""
                }
                liveStreamingText = ""
                liveStreamingStartedAt = nil
                self.lastRequestFailed = true
                self.renderSavedMessages()
                self.updateNavigationActions()
                self.showRequestError(error)
            }
        }
        updateSendButtonState()
    }

    private func requestToolApproval(_ prompt: String) async -> Bool {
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
        } onCancel: { [weak self] in
            Task { @MainActor in
                self?.pendingApprovalBox?.resolve(false)
            }
        }
    }

    private func updateNavigationActions() {
        var actions: [UIBarButtonItem] = []
        if lastRequestFailed {
            retryButtonItem.accessibilityIdentifier = "chat.retry"
            actions.append(retryButtonItem)
        }
        let compress = UIBarButtonItem(title: isCompressingContext ? "压缩中…" : "压缩", style: .plain, target: self, action: #selector(compressContext))
        compress.isEnabled = !isCompressingContext && sendingTask == nil
        actions.append(compress)
        actions.append(UIBarButtonItem(title: "朗读", style: .plain, target: self, action: #selector(speakLatestReply)))
        actions.append(UIBarButtonItem(title: UserDefaults.standard.bool(forKey: "chat.autoSpeak") ? "自动朗读✓" : "自动朗读", style: .plain, target: self, action: #selector(toggleAutoSpeak)))
        actions.append(UIBarButtonItem(title: "创建分支", style: .plain, target: self, action: #selector(createBranch)))
        navigationItem.rightBarButtonItems = actions
    }

    private func showRequestError(_ error: Error) {
        let alert = UIAlertController(title: "请求未完成", message: error.localizedDescription, preferredStyle: .alert)
        if lastRequestFailed {
            let retry = UIAlertAction(title: "重新发送", style: .default) { [weak self] _ in self?.retryLastRequest() }
            retry.accessibilityIdentifier = "chat.retryFromAlert"
            alert.addAction(retry)
        }
        alert.addAction(UIAlertAction(title: "好", style: .cancel))
        present(alert, animated: true)
    }

    private func appendToTranscript(_ text: String) {
        liveStreamingText += text
        renderSavedMessages()
    }

    private func scrollTranscriptToBottom() {
        let bottom = max(-transcriptScrollView.adjustedContentInset.top, transcriptScrollView.contentSize.height - transcriptScrollView.bounds.height + transcriptScrollView.adjustedContentInset.bottom)
        transcriptScrollView.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
    }

    private func showError(_ message: String) {
        let alert = UIAlertController(title: "对话请求失败", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }

    private func showNotice(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}

@MainActor
private final class ToolApprovalContinuationBox {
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

private struct ChatPromptPreset: Codable {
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
        for run in parsed.runs {
            let text = String(parsed[run.range].characters)
            guard !text.isEmpty else { continue }
            let componentNames = run.presentationIntent?.components.map { String(describing: $0.kind) } ?? []
            let isCodeBlock = componentNames.contains { $0.hasPrefix("codeBlock") }
            let header = componentNames.first(where: { $0.hasPrefix("header ") }).flatMap { Int($0.replacingOccurrences(of: "header ", with: "")) }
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
            if header != nil { attributes[.paragraphStyle] = headingParagraphStyle() }
            if componentNames.contains(where: { $0.hasPrefix("listItem") }), output.length == 0 || output.string.hasSuffix("\n") {
                output.append(NSAttributedString(string: "• ", attributes: [.font: baseFont, .foregroundColor: textColor]))
            }
            output.append(NSAttributedString(string: text, attributes: attributes))
        }
        return output
    }

    private static func headingParagraphStyle() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacingBefore = 8
        style.paragraphSpacing = 4
        return style
    }
}

private extension UIFontDescriptor {
    func withTraits(_ traits: UIFontDescriptor.SymbolicTraits) -> UIFontDescriptor? {
        self.withSymbolicTraits(symbolicTraits.union(traits))
    }
}

private extension UIFont {
    func withTraits(_ traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        UIFont(descriptor: fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(traits)) ?? fontDescriptor, size: pointSize)
    }
}
