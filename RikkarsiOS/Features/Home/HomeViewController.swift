import UIKit

@MainActor
final class HomeViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.title = "RikkaRs"
        let newConversationButton = UIBarButtonItem(
            image: UIImage(systemName: "square.and.pencil"),
            style: .plain,
            target: self,
            action: #selector(startConversation)
        )
        newConversationButton.accessibilityLabel = "新建对话"
        newConversationButton.accessibilityIdentifier = "home.newConversation"
        navigationItem.rightBarButtonItem = newConversationButton
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "图片生成", style: .plain, target: self, action: #selector(startImageGeneration))
        showWelcome()
    }

    private func showWelcome() {
        let imageView = UIImageView(image: UIImage(systemName: "bubble.left.and.text.bubble.right"))
        imageView.tintColor = .secondaryLabel
        imageView.contentMode = .scaleAspectFit

        let titleLabel = UILabel()
        titleLabel.text = "开始一段新对话"
        titleLabel.font = .preferredFont(forTextStyle: .title2)
        titleLabel.textAlignment = .center

        let detailLabel = UILabel()
        detailLabel.text = "配置 Provider 后即可选择模型并开始聊天。"
        detailLabel.textColor = .secondaryLabel
        detailLabel.font = .preferredFont(forTextStyle: .body)
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [imageView, titleLabel, detailLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        view.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        imageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -28),
            stack.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 48),
            imageView.heightAnchor.constraint(equalToConstant: 48)
        ])
    }

    @objc private func startConversation() {
        do {
            let assistants = try AppDatabase.shared.assistants().filter { !$0.isArchived }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            let providers = try AppDatabase.shared.providers()
            guard !providers.isEmpty else { showSetupPrompt(); return }
            let usableAssistants = assistants.filter { assistant in providers.contains { $0.id == assistant.providerID } }
            if usableAssistants.isEmpty {
                guard providers.count > 1 else {
                    guard let provider = providers.first else { showSetupPrompt(); return }
                    try createConversation(using: provider, assistant: nil)
                    return
                }
                let chooser = UIAlertController(title: "选择 Provider", message: "尚未配置助手，可以直接使用 Provider 开始对话。", preferredStyle: .actionSheet)
                for provider in providers {
                    chooser.addAction(UIAlertAction(title: "\(provider.name) · \(provider.model)", style: .default) { [weak self] _ in
                        do { try self?.createConversation(using: provider, assistant: nil) }
                        catch { self?.showCreationError(error) }
                    })
                }
                chooser.addAction(UIAlertAction(title: "前往助手", style: .default) { [weak self] _ in self?.tabBarController?.selectedIndex = 2 })
                chooser.addAction(UIAlertAction(title: "取消", style: .cancel))
                if let popover = chooser.popoverPresentationController { popover.barButtonItem = navigationItem.rightBarButtonItem }
                present(chooser, animated: true)
                return
            }
            if usableAssistants.count == 1, let assistant = usableAssistants.first, let provider = providers.first(where: { $0.id == assistant.providerID }) {
                try createConversation(using: provider, assistant: assistant); return
            }
            let chooser = UIAlertController(title: "选择助手", message: nil, preferredStyle: .actionSheet)
            for assistant in usableAssistants {
                guard let provider = providers.first(where: { $0.id == assistant.providerID }) else { continue }
                chooser.addAction(UIAlertAction(title: "\(assistant.name) · \(provider.model)", style: .default) { [weak self] _ in
                    do { try self?.createConversation(using: provider, assistant: assistant) } catch { self?.showCreationError(error) }
                })
            }
            chooser.addAction(UIAlertAction(title: "取消", style: .cancel))
            if let popover = chooser.popoverPresentationController { popover.barButtonItem = navigationItem.rightBarButtonItem }
            present(chooser, animated: true)
        } catch { showCreationError(error) }
    }

    @objc private func startImageGeneration() {
        do {
            let providers = try AppDatabase.shared.providers()
            guard !providers.isEmpty else { showSetupPrompt(); return }
            let chooser = UIAlertController(title: "选择图片 Provider", message: "需支持 OpenAI 兼容的 /images/generations 接口。", preferredStyle: .actionSheet)
            providers.forEach { provider in
                chooser.addAction(UIAlertAction(title: "\(provider.name) · \(provider.model)", style: .default) { [weak self] _ in
                    self?.navigationController?.pushViewController(ImageGenerationViewController(provider: provider), animated: true)
                })
            }
            chooser.addAction(UIAlertAction(title: "取消", style: .cancel))
            if let popover = chooser.popoverPresentationController { popover.barButtonItem = navigationItem.leftBarButtonItem }
            present(chooser, animated: true)
        } catch { showCreationError(error) }
    }

    private func showSetupPrompt() {
        let alert = UIAlertController(title: "尚未配置 Provider", message: "请先在设置中添加 API 地址和模型，再创建助手。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "去设置", style: .default) { [weak self] _ in self?.tabBarController?.selectedIndex = 4 })
        present(alert, animated: true)
    }

    private func createConversation(using provider: ProviderRecord, assistant: AssistantRecord?) throws {
        let conversation = ConversationRecord(
            id: UUID().uuidString,
            title: "新对话",
            providerID: provider.id,
            createdAt: Date().timeIntervalSince1970
        )
        try AppDatabase.shared.save(conversation, assistantID: assistant?.id)
        navigationController?.pushViewController(ChatViewController(conversation: conversation, provider: provider, assistant: assistant), animated: true)
    }

    private func showCreationError(_ error: Error) {
        let alert = UIAlertController(title: "无法创建对话", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}
