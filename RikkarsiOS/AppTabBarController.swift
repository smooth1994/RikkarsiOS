import UIKit

@MainActor
final class AppTabBarController: UITabBarController {
    override func viewDidLoad() {
        super.viewDidLoad()
        viewControllers = [
            makeTab(root: ViewController(), title: "对话", symbol: "bubble.left.and.bubble.right"),
            makeTab(root: ConversationListViewController(), title: "会话", symbol: "clock"),
            makeTab(root: PlaceholderViewController(title: "助手", symbol: "sparkles"), title: "助手", symbol: "sparkles"),
            makeTab(root: ProviderSettingsViewController(), title: "设置", symbol: "gearshape")
        ]
        tabBar.tintColor = .label
    }

    private func makeTab(root: UIViewController, title: String, symbol: String) -> UINavigationController {
        root.title = title
        let navigationController = UINavigationController(rootViewController: root)
        navigationController.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: symbol), tag: 0)
        return navigationController
    }
}

@MainActor
private final class PlaceholderViewController: UIViewController {
    private let symbol: String

    init(title: String, symbol: String) {
        self.symbol = symbol
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let imageView = UIImageView(image: UIImage(systemName: symbol))
        imageView.tintColor = .secondaryLabel
        imageView.contentMode = .scaleAspectFit

        let label = UILabel()
        label.text = "此功能将在迁移过程中逐步实现"
        label.textColor = .secondaryLabel
        label.font = .preferredFont(forTextStyle: .body)
        label.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [imageView, label])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        view.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        imageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 36),
            imageView.heightAnchor.constraint(equalToConstant: 36)
        ])
    }
}
