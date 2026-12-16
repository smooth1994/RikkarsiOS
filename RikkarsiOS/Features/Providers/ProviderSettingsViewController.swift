import SnapKit
import UIKit
import UniformTypeIdentifiers
import CoreImage.CIFilterBuiltins
import Vision

@MainActor
final class ProviderSettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate {
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var providers: [ProviderRecord] = []
    private var all: [ProviderRecord] = []
    private let tagRow = UI.stack(axis:.horizontal)
    private var selectedTag: String?
    private lazy var search = UI.search("搜索提供商", target:self, action:#selector(filter))

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Ink.surfaceContainer
        navigationItem.title = "提供商"
        let add = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addProvider))
        add.accessibilityIdentifier = "providers.add"
        let transfer = UIBarButtonItem(image:UI.icon("square.and.arrow.down"),style:.plain,target:self,action:#selector(showTransferMenu))
        transfer.accessibilityLabel = "导入和导出"
        let reorder = UIBarButtonItem(image:UI.icon("arrow.up.arrow.down"),primaryAction:UIAction { [weak self] _ in
            guard let self else { return }
            self.search.text = ""
            self.selectedTag = nil
            self.reloadProviders()
            self.tableView.setEditing(!self.tableView.isEditing,animated:true)
            self.search.isEnabled = !self.tableView.isEditing
            self.tagRow.isUserInteractionEnabled = !self.tableView.isEditing
        })
        reorder.accessibilityLabel = "排序"
        navigationItem.rightBarButtonItems = [add, transfer, reorder]
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier:"ProviderCell")
        tableView.separatorStyle = .none
        tableView.backgroundColor = .clear
        tableView.keyboardDismissMode = .onDrag
        tableView.rowHeight = UITableView.automaticDimension
        let manage = UI.pill("管理",symbol:"tag") { [weak self] in self?.manageTags() }
        let filters = UI.stack([UI.horizontalScroll(tagRow),manage],axis:.horizontal)
        let layout = UI.stack([search,filters,tableView])
        view.addSubview(layout)
        layout.snp.makeConstraints {
            $0.top.equalTo(view.safeAreaLayoutGuide).offset(12)
            $0.leading.trailing.equalTo(view.safeAreaLayoutGuide).inset(16)
            $0.bottom.equalTo(view.safeAreaLayoutGuide)
        }
        reloadProviders()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadProviders()
    }

    private var tags: [String] { Set(all.flatMap { ChatPreferences.strings("providerTags." + $0.id) }).sorted() }

    private func reloadProviders() {
        do {
            all = try ChatPreferences.providers(enabledOnly:false)
            if let selectedTag, !tags.contains(selectedTag) { self.selectedTag = nil }
            tagRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for name in [""] + tags {
                let active = name == (selectedTag ?? "")
                tagRow.addArrangedSubview(UI.pill(name.isEmpty ? "全部" : name,symbol:active ? "checkmark" : nil,selected:active) { [weak self] in
                    self?.selectedTag = name.isEmpty ? nil : name
                    self?.reloadProviders()
                })
            }
            filter()
        } catch { showError(error.localizedDescription) }
    }

    @objc private func filter() {
        let query = search.text ?? ""
        providers = all.filter { item in
            let matches = query.isEmpty || (item.name + " " + item.model + " " + item.baseURL).localizedCaseInsensitiveContains(query)
            return matches && (selectedTag.map { ChatPreferences.strings("providerTags." + item.id).contains($0) } ?? true)
        }
        tableView.backgroundView = nil
        if providers.isEmpty {
            let empty = UIButton(type:.system)
            empty.setTitle(all.isEmpty ? "＋ 添加提供商" : "未找到提供商",for:.normal)
            empty.isEnabled = all.isEmpty
            empty.addTarget(self,action:#selector(addProvider),for:.touchUpInside)
            tableView.backgroundView = empty
        }
        tableView.reloadData()
    }

    private func manageTags() {
        guard !tags.isEmpty else { notice("暂无标签","在提供商配置中可添加标签。"); return }
        choose("提供商标签",options:tags.map { tag in (tag,{ [weak self] in
            self?.choose(tag,options:[
                ("重命名",{ self?.ask("重命名标签",value:tag) { text in if !text.isEmpty { self?.replaceTag(tag,with:text) } } }),
                ("删除",{ self?.confirm("删除标签“\(tag)”？") { self?.replaceTag(tag,with:nil) } })
            ])
        }) })
    }

    private func replaceTag(_ old:String,with new:String?) {
        for provider in all {
            let key = "providerTags." + provider.id
            var names = Set(ChatPreferences.strings(key))
            guard names.remove(old) != nil else { continue }
            if let new { names.insert(new) }
            UserDefaults.standard.set(names.sorted(),forKey:key)
        }
        if selectedTag == old { selectedTag = new }
        reloadProviders()
    }

    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool { providers.count == all.count }
    func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle { .none }
    func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        guard providers.count == all.count else { return }
        let moved = providers.remove(at: sourceIndexPath.row)
        providers.insert(moved, at: destinationIndexPath.row)
        all = providers
        UserDefaults.standard.set(providers.map(\.id),forKey:"providers.order")
    }

    @objc private func addProvider() {
        presentEditor(for: nil)
    }

    @objc private func showTransferMenu() {
        let menu = UIAlertController(title: "导入与导出", message: "导出文件不含密钥和自定义请求头、请求体。", preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: "浏览已收藏模型", style: .default) { [weak self] _ in
            self?.navigationController?.pushViewController(FavoriteModelsViewController(), animated: true)
        })
        menu.addAction(UIAlertAction(title: "导出配置", style: .default) { [weak self] _ in self?.exportProviders() })
        menu.addAction(UIAlertAction(title: "扫描二维码",style:.default) { [weak self] _ in self?.scanCode() })
        menu.addAction(UIAlertAction(title: "从相册选择",style:.default) { [weak self] _ in self?.chooseCode() })
        menu.addAction(UIAlertAction(title: "从剪贴板粘贴",style:.default) { [weak self] _ in
            guard let text = UIPasteboard.general.string else { self?.notice("剪贴板中没有提供商配置"); return }
            self?.reviewImport(Data(text.utf8))
        })
        menu.addAction(UIAlertAction(title: "导入 JSON", style: .default) { [weak self] _ in self?.importProviders() })
        menu.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = menu.popoverPresentationController { popover.barButtonItem = navigationItem.rightBarButtonItems?[1] }
        present(menu, animated: true)
    }

    private func exportProviders() {
        do {
            let items = try AppDatabase.shared.providers().map { provider in
                ProviderTransferItem(provider)
            }
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(ProviderTransferDocument(version: 1, providers: items))
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("rikkars-providers.json")
            try data.write(to: file, options: .atomic)
            let share = UIActivityViewController(activityItems: [file], applicationActivities: nil)
            if let popover = share.popoverPresentationController { popover.barButtonItem = navigationItem.rightBarButtonItems?[1] }
            present(share, animated: true)
        } catch { showError("导出失败：\(error.localizedDescription)") }
    }

    private func importProviders() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .image], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        do {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            reviewImport(try url.pathExtension.lowercased() == "json" ? data : Self.decodeQR(data))
        } catch { showError("导入失败：\(error.localizedDescription)") }
    }

    func reviewImport(_ data:Data) {
        do {
            let document = try ProviderTransferDocument.decode(data)
            guard document.providers.allSatisfy({ (try? $0.provider.api.endpoint($0.provider.baseURL)) != nil }) else { throw OpenAICompatibleClient.ClientError.invalidURL }
            let preview = document.providers.map { $0.provider.name + "\n" + $0.provider.shareable.baseURL }.joined(separator:"\n\n")
            let alert = UIAlertController(title:"导入提供商配置",message:preview + "\n\n将新增提供商，保留现有配置。请单独设置 API Key。",preferredStyle:.alert)
            alert.addAction(UIAlertAction(title:"取消",style:.cancel))
            alert.addAction(UIAlertAction(title:"导入",style:.default) { [weak self] _ in
                do {
                    for item in document.providers {
                        var added = item.provider.shareable
                        added.id = UUID().uuidString
                        try AppDatabase.shared.save(added)
                        UserDefaults.standard.set(item.tags,forKey:"providerTags." + added.id)
                        UserDefaults.standard.set(item.models,forKey:"models." + added.id)
                        if item.enabled == false || added.model.isEmpty { ChatPreferences.toggle("providers.disabled",added.id) }
                    }
                    self?.reloadProviders()
                } catch { self?.showError("导入失败：\(error.localizedDescription)") }
            })
            present(alert,animated:true)
        } catch { showError("导入失败：\(error.localizedDescription)") }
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
        editor.onSave = { [weak self] record, newAPIKey, headersJSON, bodyJSON, tags in
            do {
                if let provider { ChatPreferences.rememberModel(provider) }
                try AppDatabase.shared.save(record)
                ChatPreferences.rememberModel(record)
                UserDefaults.standard.set(tags, forKey: "providerTags.\(record.id)")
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
        let tags = UserDefaults.standard.stringArray(forKey: "providerTags.\(provider.id)") ?? []
        var details = [provider.model, provider.baseURL]
        if !tags.isEmpty { details.append("🏷 " + tags.joined(separator: " · ")) }
        content.secondaryText = details.joined(separator: "\n")
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 0
        content.secondaryTextProperties.lineBreakMode = .byCharWrapping
        cell.accessoryType = .none
        let disabled = ChatPreferences.strings("providers.disabled").contains(provider.id)
        content.image = UI.logo(provider.name + " " + provider.model,size:40)
        content.imageProperties.tintColor = Ink.onSurface
        content.imageToTextPadding = 12
        content.textProperties.font = .systemFont(ofSize:16,weight:.medium)
        content.textProperties.color = Ink.onSurface
        content.secondaryTextProperties.font = .systemFont(ofSize:12)
        content.secondaryTextProperties.color = Ink.onSurfaceVariant
        content.textToSecondaryTextVerticalPadding = 4
        content.directionalLayoutMargins = .init(top:17,leading:16,bottom:17,trailing:8)
        cell.contentConfiguration = content
        var background = UIBackgroundConfiguration.clear()
        background.backgroundInsets = .init(top:4,leading:0,bottom:4,trailing:0)
        background.backgroundColor = disabled ? Ink.errorContainer : Ink.surfaceBright
        background.cornerRadius = 12
        cell.backgroundConfiguration = background
        cell.showsReorderControl = true
        let status = UIButton(type:.system)
        status.titleLabel?.font = .systemFont(ofSize:11,weight:.medium)
        status.setTitle((disabled ? "禁用" : "启用") + " · " + String(ChatPreferences.models(provider).count),for:.normal)
        status.setTitleColor(disabled ? Ink.onErrorContainer : Ink.onPrimaryContainer,for:.normal)
        status.backgroundColor = disabled ? Ink.surfaceBright : Ink.primaryContainer
        status.layer.cornerRadius = 7
        status.frame = CGRect(x:0,y:0,width:59,height:30)
        status.addAction(UIAction { [weak self] _ in
            ChatPreferences.toggle("providers.disabled",provider.id)
            self?.reloadProviders()
        },for:.touchUpInside)
        cell.accessoryView = status
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        presentEditor(for: providers[indexPath.row])
    }

    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        let provider = providers[indexPath.row]
        return UIContextMenuConfiguration(identifier: provider.id as NSString, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title:"模型",image:UI.icon("cube")) { [weak self] _ in
                    let picker = ModelPicker(current:provider) { [weak self] item in
                        do { try ChatPreferences.select(item); self?.reloadProviders() }
                        catch { self?.showError(error.localizedDescription) }
                    }
                    picker.filterID = provider.id
                    picker.configure = { [weak self] in self?.presentEditor(for:provider) }
                    self?.present(picker,animated:true)
                },
                UIAction(title: "二维码分享配置", image: UIImage(systemName: "qrcode")) { _ in self?.showQRCode(for: provider) },
                UIAction(title: "编辑", image: UIImage(systemName: "pencil")) { _ in self?.presentEditor(for: provider) },
                UIAction(title: "删除", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in self?.confirmDelete(provider) }
            ])
        }
    }

    private func showQRCode(for provider: ProviderRecord) {
        do {
            let item = ProviderTransferItem(provider)
            var compact = item
            var text = try compact.androidCode()
            if text.utf8.count > 2000 {
                compact.models = [provider.model]
                text = try compact.androidCode()
            }
            let data = Data(text.utf8)
            guard data.count <= 2000 else { throw ProviderTransferError.invalidQRCode }
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(text.utf8)
            filter.correctionLevel = "M"
            guard let output = filter.outputImage,
                  let cgImage = CIContext().createCGImage(output.transformed(by: CGAffineTransform(scaleX: 8, y: 8)), from: output.extent.applying(CGAffineTransform(scaleX: 8, y: 8))) else { throw ProviderTransferError.invalidQRCode }
            navigationController?.pushViewController(ProviderQRCodeViewController(image: UIImage(cgImage: cgImage), json: text), animated: true)
        } catch { showError("生成二维码失败：\(error.localizedDescription)") }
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
final class FavoriteModelsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private struct Item {
        let provider: ProviderRecord
        let model: String
    }
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var items: [Item] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "收藏模型"
        view.backgroundColor = Ink.surfaceContainer
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "FavoriteModel")
        view.addSubview(tableView)
        tableView.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
        reload()
    }

    private func reload() {
        let providers = (try? AppDatabase.shared.providers()) ?? []
        items = providers.flatMap { provider in
            (UserDefaults.standard.stringArray(forKey: "favoriteModels.\(provider.id)") ?? []).map { Item(provider: provider, model: $0) }
        }.sorted {
            let order = $0.provider.name.localizedCaseInsensitiveCompare($1.provider.name)
            return order == .orderedSame ? $0.model.localizedCaseInsensitiveCompare($1.model) == .orderedAscending : order == .orderedAscending
        }
        tableView.reloadData()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "FavoriteModel", for: indexPath)
        let item = items[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = item.model
        content.secondaryText = "\(item.provider.name) · 点按设为当前模型"
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        do {
            var updated = item.provider
            updated.model = item.model
            try ChatPreferences.select(updated)
            let alert = UIAlertController(title: "已切换模型", message: "\(item.provider.name) 当前模型已设为 \(item.model)。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            present(alert, animated: true)
        } catch { showError(error.localizedDescription) }
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let item = items[indexPath.row]
        let remove = UIContextualAction(style: .destructive, title: "取消收藏") { [weak self] _, _, complete in
            let key = "favoriteModels.\(item.provider.id)"
            let remaining = (UserDefaults.standard.stringArray(forKey: key) ?? []).filter { $0 != item.model }
            UserDefaults.standard.set(remaining, forKey: key)
            self?.reload()
            complete(true)
        }
        return UISwipeActionsConfiguration(actions: [remove])
    }

    private func showError(_ text: String) {
        let alert = UIAlertController(title: "模型操作失败", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}

@MainActor
private final class ProviderEditorViewController: UIViewController {
    var onSave: ((ProviderRecord, String, String, String, [String]) -> Void)?
    private let provider: ProviderRecord?
    private let draftProviderID = UUID().uuidString
    private var modelFavoritesKey: String { "favoriteModels.\(provider?.id ?? draftProviderID)" }

    private let nameField = ProviderEditorViewController.field(placeholder: "例如 OpenAI")
    private let urlField = ProviderEditorViewController.field(placeholder: "https://api.example.com/v1", keyboard: .URL)
    private let modelField = ProviderEditorViewController.field(placeholder: "例如 gpt-4o")
    private let tagsField = ProviderEditorViewController.field(placeholder: "标签，用逗号分隔")
    private let keyField: UITextField = {
        let field = ProviderEditorViewController.field(placeholder: "留空将清除已保存的 Key", secure: true)
        field.textContentType = .password
        return field
    }()
    private let headersView = UITextView()
    private let bodyView = UITextView()
    private let kind = UISegmentedControl(items: ProviderProtocol.allCases.map(\.title))
    private var api: ProviderProtocol { ProviderProtocol.allCases[kind.selectedSegmentIndex] }
    private let discoverModelsButton = UIButton(type: .system)

    init(provider: ProviderRecord?, apiKey: String, requestConfiguration: ProviderRequestConfigurationRecord) {
        self.provider = provider
        super.init(nibName: nil, bundle: nil)
        kind.selectedSegmentIndex = ProviderProtocol.allCases.firstIndex(of: provider?.api ?? .openAI) ?? 0
        nameField.text = provider?.name
        urlField.text = provider?.baseURL
        modelField.text = provider?.model
        tagsField.text = provider.flatMap { UserDefaults.standard.stringArray(forKey: "providerTags.\($0.id)")?.joined(separator: ", ") }
        discoverModelsButton.setTitle("获取模型目录", for: .normal)
        keyField.text = apiKey
        headersView.text = requestConfiguration.headersJSON
        bodyView.text = requestConfiguration.bodyJSON
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = provider == nil ? "添加提供商" : "配置提供商"
        nameField.accessibilityIdentifier = "provider.name"
        urlField.accessibilityIdentifier = "provider.url"
        modelField.accessibilityIdentifier = "provider.model"
        tagsField.accessibilityIdentifier = "provider.tags"
        view.backgroundColor = Ink.surfaceContainer
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "保存", style: .plain, target: self, action: #selector(save))
        discoverModelsButton.contentHorizontalAlignment = .left
        discoverModelsButton.addTarget(self, action: #selector(discoverModels), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [
            Self.label("提供商类型"), kind,
            Self.label("名称"), nameField,
            Self.label("API 地址"), urlField,
            Self.label("模型 ID"), modelField, discoverModelsButton,
            Self.label("标签（逗号分隔）"), tagsField,
            Self.label("API Key（保存在钥匙串）"), keyField,
            Self.label("自定义请求 Headers（JSON 对象）"), headersView,
            Self.label("自定义请求 Body（JSON 对象，model 以模型 ID 设置为准）"), bodyView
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
        [nameField, urlField, modelField, tagsField, keyField].forEach { field in
            field.snp.makeConstraints { $0.height.equalTo(46) }
            field.backgroundColor = Ink.surfaceBright
            field.layer.cornerRadius = 10
            field.clearButtonMode = .whileEditing
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.setLeftPadding(12)
        }
        [headersView, bodyView].forEach { textView in
            textView.font = .preferredFont(forTextStyle: .body)
            textView.backgroundColor = Ink.surfaceBright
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
            id: provider?.id ?? draftProviderID,
            name: name,
            baseURL: url.trimmingCharacters(in: CharacterSet(charactersIn: "/")),
            model: model,
            createdAt: provider?.createdAt ?? Date().timeIntervalSince1970,
            apiType: api.rawValue
        )
        let headersJSON = headersView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let bodyJSON = bodyView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isHeadersJSONObject(headersJSON), Self.isJSONObject(bodyJSON) else {
            let alert = UIAlertController(title: "JSON 格式无效", message: "Headers 必须是字符串键值的 JSON 对象，Body 必须是合法的 JSON 对象。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            present(alert, animated: true)
            return
        }
        let tags = (tagsField.text ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        onSave?(record, (keyField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines), headersJSON, bodyJSON, Array(Set(tags)).sorted())
    }

    @objc private func discoverModels() {
        let type = api
        guard let rawURL = urlField.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              let endpoint = try? type.endpoint(rawURL) else { showEditorError("请先填写有效的提供商地址。"); return }
        let apiKey = keyField.text ?? ""
        let headers = headersView.text ?? "{}"
        discoverModelsButton.isEnabled = false
        Task {
            defer { discoverModelsButton.isEnabled = true }
            do {
                var request = URLRequest(url: endpoint)
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                let extra = try JSONSerialization.jsonObject(with: Data(headers.utf8)) as? [String:String]
                extra?.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
                type.authenticate(&request, key: apiKey)
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw ProviderTransferError.modelFetchFailed }
                let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let models = type.models(object ?? [:])
                guard !models.isEmpty else { throw ProviderTransferError.noModels }
                await MainActor.run { self.presentModelChoices(models) }
            } catch { await MainActor.run { self.showEditorError("获取模型失败：\(error.localizedDescription)") } }
        }
    }

    private func presentModelChoices(_ models: [String]) {
        let key = modelFavoritesKey
        UserDefaults.standard.set(models, forKey: "models." + (provider?.id ?? draftProviderID))
        let favorites = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let alert = UIAlertController(title: "模型目录", message: "选择模型后可设为当前模型，或单独管理收藏。", preferredStyle: .actionSheet)
        for model in models {
            let favorite = favorites.contains(model)
            alert.addAction(UIAlertAction(title: model, style: .default) { [weak self] _ in
                guard let self else { return }
                let choice = UIAlertController(title: model, message: favorite ? "已收藏此模型。" : nil, preferredStyle: .alert)
                choice.addAction(UIAlertAction(title: "设为当前模型", style: .default) { _ in self.modelField.text = model })
                choice.addAction(UIAlertAction(title: favorite ? "取消收藏" : "收藏模型", style: .default) { _ in
                    var current = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
                    if favorite { current.remove(model) } else { current.insert(model) }
                    UserDefaults.standard.set(current.sorted(), forKey: key)
                })
                choice.addAction(UIAlertAction(title: "取消", style: .cancel))
                self.present(choice, animated: true)
            })
        }
        alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
        if let popover = alert.popoverPresentationController { popover.sourceView = discoverModelsButton; popover.sourceRect = discoverModelsButton.bounds }
        present(alert, animated: true)
    }

    private func showEditorError(_ message: String) {
        let alert = UIAlertController(title: "Provider 操作失败", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default)); present(alert, animated: true)
    }

    private static func label(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = Ink.onSurfaceVariant
        label.numberOfLines = 0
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

enum ProviderTransferError: LocalizedError {
    case unsupportedVersion, modelFetchFailed, noModels, invalidQRCode
    var errorDescription: String? {
        switch self {
        case .unsupportedVersion: return "不支持此导入文件版本。"
        case .modelFetchFailed: return "模型接口返回错误状态。"
        case .noModels: return "响应中没有可用模型。"
        case .invalidQRCode: return "二维码无效，或内容超过二维码可承载的长度。"
        }
    }
}

@MainActor
private final class ProviderQRCodeViewController: UIViewController {
    private let image: UIImage
    private let json: String
    init(image: UIImage, json: String) { self.image = image; self.json = json; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "提供商二维码"
        view.backgroundColor = .systemBackground
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        let note = UILabel()
        note.text = "在 Android 或 iOS 提供商页扫描导入。二维码不含密钥和自定义请求参数。模型目录过长时仅分享当前模型。"
        note.font = .preferredFont(forTextStyle: .body)
        note.textColor = .secondaryLabel
        note.numberOfLines = 0
        let share = UIButton(type: .system)
        share.setTitle("分享二维码…", for: .normal)
        share.addTarget(self, action: #selector(shareCode), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [imageView, note, share])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        view.addSubview(stack)
        stack.snp.makeConstraints { $0.center.equalTo(view.safeAreaLayoutGuide); $0.leading.trailing.equalTo(view.layoutMarginsGuide); $0.top.greaterThanOrEqualTo(view.safeAreaLayoutGuide).offset(20); $0.bottom.lessThanOrEqualTo(view.safeAreaLayoutGuide).inset(20) }
        imageView.snp.makeConstraints { $0.width.height.equalTo(280) }
    }
    @objc private func shareCode() {
        let share = UIActivityViewController(activityItems: [image, json], applicationActivities: nil)
        if let popover = share.popoverPresentationController { popover.sourceView = view; popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1) }
        present(share, animated: true)
    }
}

private extension UITextField {
    func setLeftPadding(_ amount: CGFloat) {
        leftView = UIView(frame: CGRect(x: 0, y: 0, width: amount, height: 1))
        leftViewMode = .always
    }
}
