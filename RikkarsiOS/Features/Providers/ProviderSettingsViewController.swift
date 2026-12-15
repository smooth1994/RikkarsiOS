import SnapKit
import UIKit

@MainActor
final class ProviderSettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var providers: [ProviderRecord] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        navigationItem.title = "Provider"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add,
            target: self,
            action: #selector(addProvider)
        )
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "ProviderCell")
        view.addSubview(tableView)
        tableView.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
        reloadProviders()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadProviders()
    }

    private func reloadProviders() {
        do {
            providers = try AppDatabase.shared.providers().sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        } catch {
            showError("读取 Provider 失败：\(error.localizedDescription)")
        }
        tableView.reloadData()
    }

    @objc private func addProvider() {
        presentEditor(for: nil)
    }

    private func presentEditor(for provider: ProviderRecord?) {
        let apiKey: String
        let requestConfiguration: ProviderRequestConfigurationRecord
        do {
            apiKey = try provider.flatMap { try KeychainStore().value(for: "provider.\($0.id).api_key") } ?? ""
            requestConfiguration = try provider.flatMap { try AppDatabase.shared.requestConfiguration(providerID: $0.id) }
                ?? ProviderRequestConfigurationRecord(providerID: provider?.id ?? "", headersJSON: "{}", bodyJSON: "{}")
        } catch {
            showError("读取 API Key 失败：\(error.localizedDescription)")
            return
        }
        let editor = ProviderEditorViewController(provider: provider, apiKey: apiKey, requestConfiguration: requestConfiguration)
        editor.onSave = { [weak self] record, newAPIKey, headersJSON, bodyJSON in
            do {
                try AppDatabase.shared.save(record)
                try AppDatabase.shared.save(ProviderRequestConfigurationRecord(
                    providerID: record.id,
                    headersJSON: headersJSON,
                    bodyJSON: bodyJSON
                ))
                if newAPIKey.isEmpty {
                    try KeychainStore().removeValue(for: "provider.\(record.id).api_key")
                } else {
                    try KeychainStore().set(newAPIKey, for: "provider.\(record.id).api_key")
                }
                self?.reloadProviders()
                self?.navigationController?.popViewController(animated: true)
            } catch {
                self?.showError("保存失败：\(error.localizedDescription)")
            }
        }
        navigationController?.pushViewController(editor, animated: true)
    }

    private func confirmDelete(_ provider: ProviderRecord) {
        do {
            guard try !AppDatabase.shared.hasConversations(using: provider.id) else {
                showError("此 Provider 仍被会话使用。请先删除相关会话，再移除 Provider。")
                return
            }
        } catch {
            showError("检查 Provider 使用情况失败：\(error.localizedDescription)")
            return
        }
        let alert = UIAlertController(
            title: "删除 Provider？",
            message: "“\(provider.name)”及其钥匙串中的 API Key 将被删除。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            do {
                try AppDatabase.shared.deleteProvider(id: provider.id)
                try KeychainStore().removeValue(for: "provider.\(provider.id).api_key")
                self?.reloadProviders()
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

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { providers.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ProviderCell", for: indexPath)
        var content = cell.defaultContentConfiguration()
        let provider = providers[indexPath.row]
        content.text = provider.name
        content.secondaryText = "\(provider.model)  ·  \(provider.baseURL)"
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        presentEditor(for: providers[indexPath.row])
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let provider = providers[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, completion in
            completion(true)
            self?.confirmDelete(provider)
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }
}

@MainActor
private final class ProviderEditorViewController: UIViewController {
    var onSave: ((ProviderRecord, String, String, String) -> Void)?
    private let provider: ProviderRecord?

    private let nameField = ProviderEditorViewController.field(placeholder: "例如 OpenAI")
    private let urlField = ProviderEditorViewController.field(placeholder: "https://api.example.com/v1", keyboard: .URL)
    private let modelField = ProviderEditorViewController.field(placeholder: "例如 gpt-4o")
    private let keyField: UITextField = {
        let field = ProviderEditorViewController.field(placeholder: "留空将清除已保存的 Key", secure: true)
        field.textContentType = .password
        return field
    }()
    private let headersView = UITextView()
    private let bodyView = UITextView()

    init(provider: ProviderRecord?, apiKey: String, requestConfiguration: ProviderRequestConfigurationRecord) {
        self.provider = provider
        super.init(nibName: nil, bundle: nil)
        nameField.text = provider?.name
        urlField.text = provider?.baseURL
        modelField.text = provider?.model
        keyField.text = apiKey
        headersView.text = requestConfiguration.headersJSON
        bodyView.text = requestConfiguration.bodyJSON
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = provider == nil ? "添加 Provider" : "编辑 Provider"
        view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "保存", style: .done, target: self, action: #selector(save))

        let stack = UIStackView(arrangedSubviews: [
            Self.label("名称"), nameField,
            Self.label("兼容 OpenAI 的 API 地址"), urlField,
            Self.label("模型 ID"), modelField,
            Self.label("API Key（保存在钥匙串）"), keyField,
            Self.label("自定义请求 Headers（JSON 对象）"), headersView,
            Self.label("自定义请求 Body（JSON 对象）"), bodyView
        ])
        stack.axis = .vertical
        stack.spacing = 10
        let scrollView = UIScrollView()
        view.addSubview(scrollView)
        scrollView.addSubview(stack)
        scrollView.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
        stack.snp.makeConstraints {
            $0.edges.equalTo(scrollView.contentLayoutGuide).inset(20)
            $0.width.equalTo(scrollView.frameLayoutGuide).offset(-40)
        }
        [nameField, urlField, modelField, keyField].forEach { field in
            field.snp.makeConstraints { $0.height.equalTo(46) }
            field.backgroundColor = .secondarySystemGroupedBackground
            field.layer.cornerRadius = 10
            field.clearButtonMode = .whileEditing
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.setLeftPadding(12)
        }
        [headersView, bodyView].forEach { textView in
            textView.font = .preferredFont(forTextStyle: .body)
            textView.backgroundColor = .secondarySystemGroupedBackground
            textView.layer.cornerRadius = 10
            textView.snp.makeConstraints { $0.height.equalTo(120) }
        }
    }

    @objc private func save() {
        let name = (nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let url = (urlField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let model = (modelField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !model.isEmpty,
              let components = URLComponents(string: url),
              ["https", "http"].contains(components.scheme?.lowercased() ?? ""),
              components.host != nil else {
            let alert = UIAlertController(title: "请检查配置", message: "名称、有效的 HTTP(S) 地址和模型 ID 均为必填项。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            present(alert, animated: true)
            return
        }
        let record = ProviderRecord(
            id: provider?.id ?? UUID().uuidString,
            name: name,
            baseURL: url.trimmingCharacters(in: CharacterSet(charactersIn: "/")),
            model: model,
            createdAt: provider?.createdAt ?? Date().timeIntervalSince1970
        )
        let headersJSON = headersView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let bodyJSON = bodyView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isHeadersJSONObject(headersJSON), Self.isJSONObject(bodyJSON) else {
            let alert = UIAlertController(title: "JSON 格式无效", message: "Headers 必须是字符串键值的 JSON 对象，Body 必须是合法的 JSON 对象。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            present(alert, animated: true)
            return
        }
        onSave?(record, (keyField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines), headersJSON, bodyJSON)
    }

    private static func label(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = .secondaryLabel
        return label
    }

    private static func field(placeholder: String, keyboard: UIKeyboardType = .default, secure: Bool = false) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.keyboardType = keyboard
        field.isSecureTextEntry = secure
        field.borderStyle = .none
        return field
    }

    private static func isJSONObject(_ string: String) -> Bool {
        guard let data = string.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else { return false }
        return object is [String: Any]
    }

    private static func isHeadersJSONObject(_ string: String) -> Bool {
        guard let data = string.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return object.values.allSatisfy { $0 is String }
    }
}

private extension UITextField {
    func setLeftPadding(_ amount: CGFloat) {
        leftView = UIView(frame: CGRect(x: 0, y: 0, width: amount, height: 1))
        leftViewMode = .always
    }
}
