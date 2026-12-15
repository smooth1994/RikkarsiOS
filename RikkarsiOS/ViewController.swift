import UIKit

@MainActor
final class ViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.title = "RikkaRs"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "square.and.pencil"),
            style: .plain,
            target: self,
            action: #selector(startConversation)
        )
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
            let providers = try AppDatabase.shared.providers().sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            guard !providers.isEmpty else {
                let alert = UIAlertController(
                    title: "尚未配置 Provider",
                    message: "先添加兼容 OpenAI 的 API 地址和模型。",
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "稍后", style: .cancel))
                alert.addAction(UIAlertAction(title: "去设置", style: .default) { [weak self] _ in
                    self?.tabBarController?.selectedIndex = 3
                })
                present(alert, animated: true)
                return
            }
            if providers.count == 1, let provider = providers.first {
                try createConversation(using: provider)
                return
            }

            let chooser = UIAlertController(title: "选择 Provider 和模型", message: nil, preferredStyle: .actionSheet)
            for provider in providers {
                chooser.addAction(UIAlertAction(title: "\(provider.name) · \(provider.model)", style: .default) { [weak self] _ in
                    do {
                        try self?.createConversation(using: provider)
                    } catch {
                        self?.showCreationError(error)
                    }
                })
            }
            chooser.addAction(UIAlertAction(title: "取消", style: .cancel))
            if let popover = chooser.popoverPresentationController {
                popover.barButtonItem = navigationItem.rightBarButtonItem
            }
            present(chooser, animated: true)
        } catch {
            showCreationError(error)
        }
    }

    private func createConversation(using provider: ProviderRecord) throws {
        let conversation = ConversationRecord(
            id: UUID().uuidString,
            title: "新对话",
            providerID: provider.id,
            createdAt: Date().timeIntervalSince1970
        )
        try AppDatabase.shared.save(conversation)
        navigationController?.pushViewController(ChatViewController(conversation: conversation, provider: provider), animated: true)
    }

    private func showCreationError(_ error: Error) {
        let alert = UIAlertController(title: "无法创建对话", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}
