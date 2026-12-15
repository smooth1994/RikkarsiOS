import SnapKit
import UIKit

@MainActor
final class ConversationListViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let scopeControl = UISegmentedControl(items: ["会话", "已归档"])
    private var conversations: [ConversationRecord] = []
    private var archivedConversationIDs = Set<String>()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "会话"
        view.backgroundColor = .systemGroupedBackground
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

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { conversations.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ConversationCell", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = conversations[indexPath.row].title
        content.secondaryText = Date(timeIntervalSince1970: conversations[indexPath.row].createdAt).formatted(date: .abbreviated, time: .shortened)
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let conversation = conversations[indexPath.row]
        guard let provider = try? AppDatabase.shared.providers().first(where: { $0.id == conversation.providerID }) else { return }
        navigationController?.pushViewController(ChatViewController(conversation: conversation, provider: provider), animated: true)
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
            return UIMenu(children: [archive, rename, delete])
        }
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
final class ChatViewController: UIViewController {
    private var conversation: ConversationRecord
    private let provider: ProviderRecord
    private let transcriptView = UITextView()
    private let inputViewBox = UITextView()
    private let sendButton = UIButton(type: .system)
    private var sendingTask: Task<Void, Never>?

    init(conversation: ConversationRecord, provider: ProviderRecord) {
        self.conversation = conversation
        self.provider = provider
        super.init(nibName: nil, bundle: nil)
        title = conversation.title
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { sendingTask?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        transcriptView.isEditable = false
        transcriptView.font = .preferredFont(forTextStyle: .body)
        transcriptView.accessibilityIdentifier = "chat.transcript"
        inputViewBox.font = .preferredFont(forTextStyle: .body)
        inputViewBox.backgroundColor = .secondarySystemBackground
        inputViewBox.layer.cornerRadius = 12
        inputViewBox.text = ""
        inputViewBox.accessibilityIdentifier = "chat.composer"
        sendButton.setImage(UIImage(systemName: "arrow.up.circle.fill"), for: .normal)
        sendButton.tintColor = .systemBlue
        sendButton.accessibilityLabel = "发送"
        sendButton.accessibilityIdentifier = "chat.send"
        sendButton.addTarget(self, action: #selector(send), for: .touchUpInside)

        let composer = UIView()
        composer.addSubview(inputViewBox)
        composer.addSubview(sendButton)
        view.addSubview(transcriptView)
        view.addSubview(composer)
        transcriptView.snp.makeConstraints {
            $0.top.leading.trailing.equalTo(view.safeAreaLayoutGuide)
            $0.bottom.equalTo(composer.snp.top)
        }
        composer.snp.makeConstraints {
            $0.leading.trailing.bottom.equalTo(view.safeAreaLayoutGuide)
            $0.height.greaterThanOrEqualTo(74)
        }
        inputViewBox.snp.makeConstraints {
            $0.top.equalToSuperview().offset(8)
            $0.leading.equalToSuperview().offset(16)
            $0.bottom.equalToSuperview().inset(8)
            $0.height.greaterThanOrEqualTo(52)
        }
        sendButton.snp.makeConstraints {
            $0.leading.equalTo(inputViewBox.snp.trailing).offset(8)
            $0.trailing.equalToSuperview().inset(16)
            $0.centerY.equalTo(inputViewBox)
            $0.width.height.equalTo(42)
        }
        renderSavedMessages()
    }

    private func renderSavedMessages() {
        let messages = (try? AppDatabase.shared.messages(for: conversation.id)) ?? []
        transcriptView.text = messages.map { message in
            "\(message.role == "user" ? "你" : provider.name)\n\(message.content)"
        }.joined(separator: "\n\n────────\n\n")
    }

    @objc private func send() {
        let text = inputViewBox.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, sendingTask == nil else { return }
        inputViewBox.text = ""
        inputViewBox.resignFirstResponder()
        sendButton.isEnabled = false
        appendToTranscript("你\n\(text)\n\n\(provider.name)\n")
        do {
            if conversation.title == "新对话" {
                let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "新对话"
                conversation.title = String(firstLine.prefix(40))
                try AppDatabase.shared.save(conversation)
                title = conversation.title
            }
            try AppDatabase.shared.append(MessageRecord(id: UUID().uuidString, conversationID: conversation.id, role: "user", content: text, createdAt: Date().timeIntervalSince1970))
        } catch {
            showError(error.localizedDescription)
            sendButton.isEnabled = true
            return
        }

        sendingTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.sendingTask = nil
                self.sendButton.isEnabled = true
            }
            do {
                let saved = try AppDatabase.shared.messages(for: self.conversation.id)
                let turns = saved.map { ChatTurn(role: $0.role, content: $0.content) }
                var response = ""
                try await OpenAICompatibleClient().stream(provider: self.provider, turns: turns) { [weak self] delta in
                    response += delta
                    self?.appendToTranscript(delta)
                }
                try AppDatabase.shared.append(MessageRecord(id: UUID().uuidString, conversationID: self.conversation.id, role: "assistant", content: response, createdAt: Date().timeIntervalSince1970))
                if response.isEmpty { self.showError("模型返回了空内容。") }
            } catch is CancellationError {
                return
            } catch {
                self.appendToTranscript("\n\n请求失败：\(error.localizedDescription)")
                self.showError(error.localizedDescription)
            }
        }
    }

    private func appendToTranscript(_ text: String) {
        transcriptView.text += text
        let end = NSRange(location: max(0, transcriptView.text.utf16.count - 1), length: 1)
        transcriptView.scrollRangeToVisible(end)
    }

    private func showError(_ message: String) {
        let alert = UIAlertController(title: "对话请求失败", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}
