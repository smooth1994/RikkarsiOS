import SnapKit

import UIKit

@MainActor
final class AppTabBarController: UITabBarController {
    override func viewDidLoad() {
        super.viewDidLoad()
        viewControllers = [
            makeTab(root: HomeViewController(), title: "对话", symbol: "bubble.left.and.bubble.right"),
            makeTab(root: ConversationListViewController(), title: "会话", symbol: "clock"),
            makeTab(root: AssistantListViewController(), title: "助手", symbol: "sparkles"),
            makeTab(root: NativeExtensionsViewController(), title: "扩展", symbol: "puzzlepiece.extension"),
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

@MainActor
final class AssistantListViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let scope = UISegmentedControl(items: ["使用中", "已归档"])
    private var assistants: [AssistantRecord] = []
    private var providers: [ProviderRecord] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "助手"
        view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addAssistant))
        scope.selectedSegmentIndex = 0
        scope.addTarget(self, action: #selector(reload), for: .valueChanged)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Assistant")
        view.addSubview(scope)
        view.addSubview(tableView)
        scope.snp.makeConstraints { $0.top.equalTo(view.safeAreaLayoutGuide).offset(8); $0.leading.trailing.equalTo(view.layoutMarginsGuide) }
        tableView.snp.makeConstraints { $0.top.equalTo(scope.snp.bottom).offset(8); $0.leading.trailing.bottom.equalTo(view.safeAreaLayoutGuide) }
    }

    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reload() }

    @objc private func reload() {
        assistants = ((try? AppDatabase.shared.assistants()) ?? []).filter { $0.isArchived == (scope.selectedSegmentIndex == 1) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        providers = (try? AppDatabase.shared.providers()) ?? []
        tableView.reloadData()
    }

    @objc private func addAssistant() { edit(nil) }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { assistants.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Assistant", for: indexPath)
        let item = assistants[indexPath.row]
        var c = cell.defaultContentConfiguration()
        c.text = item.name
        c.secondaryText = providers.first { $0.id == item.providerID }.map { "\($0.name) · \($0.model)" } ?? "Provider 不存在"
        cell.contentConfiguration = c
        cell.accessoryType = .disclosureIndicator
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { tableView.deselectRow(at: indexPath, animated: true); edit(assistants[indexPath.row]) }
    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let item = assistants[indexPath.row]
        let archive = UIContextualAction(style: .normal, title: item.isArchived ? "恢复" : "归档") { [weak self] _, _, done in
            do { var updated = item; updated.isArchived.toggle(); try AppDatabase.shared.save(updated); self?.reload() } catch { self?.showError(error.localizedDescription) }
            done(true)
        }
        archive.backgroundColor = .systemOrange
        let delete = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in
            do {
                guard try !AppDatabase.shared.assistantIsInUse(id: item.id) else { self?.showError("已有会话关联此助手，请先删除相关会话。"); done(false); return }
                try AppDatabase.shared.deleteAssistant(id: item.id); self?.reload(); done(true)
            } catch { self?.showError(error.localizedDescription); done(false) }
        }
        return UISwipeActionsConfiguration(actions: [delete, archive])
    }

    private func edit(_ existing: AssistantRecord?) {
        guard !providers.isEmpty else { showError("请先在设置中添加 Provider。"); return }
        let editor = AssistantEditorViewController(assistant: existing, providers: providers)
        editor.onSave = { [weak self] record in do { try AppDatabase.shared.save(record); self?.reload(); self?.navigationController?.popViewController(animated: true) } catch { self?.showError(error.localizedDescription) } }
        navigationController?.pushViewController(editor, animated: true)
    }
    private func showError(_ message: String) { let a = UIAlertController(title: "助手操作失败", message: message, preferredStyle: .alert); a.addAction(UIAlertAction(title: "好", style: .default)); present(a, animated: true) }
}

@MainActor
private final class AssistantEditorViewController: UIViewController {
    var onSave: ((AssistantRecord) -> Void)?
    private let existing: AssistantRecord?
    private let providers: [ProviderRecord]
    private var providerIndex = 0
    private let name = UITextField()
    private let prompt = UITextView()
    private let temperature = UITextField()
    private let topP = UITextField()
    private let contextLimit = UITextField()
    private let providerButton = UIButton(type: .system)

    init(assistant: AssistantRecord?, providers: [ProviderRecord]) {
        existing = assistant; self.providers = providers
        providerIndex = max(0, providers.firstIndex { $0.id == assistant?.providerID } ?? 0)
        super.init(nibName: nil, bundle: nil)
        name.text = assistant?.name
        prompt.text = assistant?.systemPrompt ?? ""
        temperature.text = assistant?.temperature.map { String($0) } ?? ""
        topP.text = assistant?.topP.map { String($0) } ?? ""
        contextLimit.text = assistant.map { String($0.contextMessageLimit) } ?? "0"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad(); title = existing == nil ? "新建助手" : "编辑助手"; view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "保存", style: .done, target: self, action: #selector(save))
        providerButton.contentHorizontalAlignment = .left; providerButton.addTarget(self, action: #selector(chooseProvider), for: .touchUpInside); updateProviderTitle()
        name.placeholder = "助手名称"; name.borderStyle = .roundedRect; name.clearButtonMode = .whileEditing
        [temperature, topP, contextLimit].forEach { $0.borderStyle = .roundedRect; $0.keyboardType = .decimalPad }
        temperature.placeholder = "温度（留空使用 Provider 默认值）"; topP.placeholder = "Top-p（可选）"; contextLimit.placeholder = "上下文消息上限，0 表示不限制"; contextLimit.keyboardType = .numberPad
        prompt.font = .preferredFont(forTextStyle: .body); prompt.backgroundColor = .secondarySystemGroupedBackground; prompt.layer.cornerRadius = 10
        let stack = UIStackView(arrangedSubviews: [label("名称"), name, label("使用 Provider 和模型"), providerButton, label("系统提示词"), prompt, label("采样参数"), temperature, topP, label("上下文消息上限"), contextLimit])
        stack.axis = .vertical; stack.spacing = 10
        let scroll = UIScrollView(); view.addSubview(scroll); scroll.addSubview(stack)
        scroll.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
        stack.snp.makeConstraints { $0.edges.equalTo(scroll.contentLayoutGuide).inset(18); $0.width.equalTo(scroll.frameLayoutGuide).offset(-36) }
        [name, providerButton, temperature, topP, contextLimit].forEach { $0.snp.makeConstraints { $0.height.greaterThanOrEqualTo(44) } }
        prompt.snp.makeConstraints { $0.height.equalTo(160) }
    }
    private func label(_ text: String) -> UILabel { let l = UILabel(); l.text = text; l.font = .preferredFont(forTextStyle: .footnote); l.textColor = .secondaryLabel; return l }
    private func updateProviderTitle() { let p = providers[providerIndex]; providerButton.setTitle("\(p.name) · \(p.model)  ▾", for: .normal) }
    @objc private func chooseProvider() {
        let a = UIAlertController(title: "选择 Provider", message: nil, preferredStyle: .actionSheet)
        providers.enumerated().forEach { index, p in a.addAction(UIAlertAction(title: "\(p.name) · \(p.model)", style: .default) { [weak self] _ in self?.providerIndex = index; self?.updateProviderTitle() }) }
        a.addAction(UIAlertAction(title: "取消", style: .cancel)); if let pop = a.popoverPresentationController { pop.sourceView = providerButton; pop.sourceRect = providerButton.bounds }; present(a, animated: true)
    }
    @objc private func save() {
        let cleanName = (name.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let temp = Double((temperature.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        let p = Double((topP.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        let limit = Int(contextLimit.text ?? "0") ?? -1
        guard !cleanName.isEmpty, limit == 0 || limit >= 20, temp == nil || (0...2).contains(temp!), p == nil || (0...1).contains(p!) else {
            let a = UIAlertController(title: "请检查设置", message: "名称必填，上下文上限应为 0 或至少 20，温度范围为 0–2，Top-p 范围为 0–1。", preferredStyle: .alert); a.addAction(UIAlertAction(title: "好", style: .default)); present(a, animated: true); return
        }
        let selected = providers[providerIndex]
        onSave?(AssistantRecord(id: existing?.id ?? UUID().uuidString, name: cleanName, providerID: selected.id, systemPrompt: prompt.text.trimmingCharacters(in: .whitespacesAndNewlines), temperature: temp, topP: p, contextMessageLimit: limit, isArchived: existing?.isArchived ?? false))
    }
}
