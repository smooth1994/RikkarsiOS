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
        editor.onSave = { [weak self, weak editor] record, newAPIKey, headersJSON, bodyJSON, tags in
            do {
                try AppDatabase.shared.save(record)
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
                editor?.commitCatalog()
                ChatPreferences.rememberModel(record)
                self?.reloadProviders()
                self?.navigationController?.popViewController(animated: true)
            } catch {
                editor?.notice("保存失败", error.localizedDescription)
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
final class ProviderEditorViewController: UIViewController {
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
    private let headerRows = UIStackView()
    private let advanced = UIStackView()
    private let disclosure = UIButton(type: .system)
    private let preset = UIButton(type: .system)
    private let check = UIButton(type: .system)
    private let status = ProviderEditorViewController.label("")
    private var pending: Task<Void, Never>?
    private var loadedHeaders: String = "{}"
    private var catalog: [String]?
    private var favoriteDraft: Set<String>?
    private var originalHost: String?
    private var authorizedHost: String?
    private var root: String { (urlField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    private var key: String { (keyField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    private var modelID: String { (modelField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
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
        loadedHeaders = requestConfiguration.headersJSON
        bodyView.text = requestConfiguration.bodyJSON
        originalHost = provider?.baseURL
        authorizedHost = originalHost
        if provider == nil { keyField.placeholder = "填写服务商提供的密钥" }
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

        preset.accessibilityIdentifier = "provider.preset"
        preset.showsMenuAsPrimaryAction = true
        preset.contentHorizontalAlignment = .leading
        preset.configuration = .tinted()
        preset.menu = UIMenu(children: ProviderPreset.options.map { item in
            UIAction(title: item.name) { [weak self] _ in self?.choose(item) }
        } + [UIAction(title: "自定义服务") { [weak self] _ in self?.choose(nil) }])
        preset.setTitle((ProviderPreset.options.first { $0.root == root && $0.api == api }?.name ?? (provider == nil ? "选择提供商" : "自定义服务")) + "  ▾", for: .normal)
        kind.isHidden = provider == nil || ProviderPreset.options.contains { $0.root == root && $0.api == api }
        keyField.accessibilityIdentifier = "provider.key"
        let eye = UIButton(type: .system)
        eye.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        eye.accessibilityLabel = "显示密钥"
        eye.setImage(UIImage(systemName: "eye"), for: .normal)
        eye.addAction(UIAction { [weak self, weak eye] _ in
            guard let self else { return }
            keyField.isSecureTextEntry.toggle()
            eye?.accessibilityLabel = keyField.isSecureTextEntry ? "显示密钥" : "隐藏密钥"
            eye?.setImage(UIImage(systemName: keyField.isSecureTextEntry ? "eye" : "eye.slash"), for: .normal)
        }, for: .touchUpInside)
        keyField.rightView = eye
        keyField.rightViewMode = .always
        headerRows.axis = .vertical
        headerRows.spacing = 8
        advanced.axis = .vertical
        advanced.spacing = 10
        let add = UIButton(type: .system)
        add.setTitle("＋ 添加请求头", for: .normal)
        add.addAction(UIAction { [weak self] _ in self?.addHeader() }, for: .touchUpInside)
        [Self.label("只有服务商要求时才需要配置。附加参数也会用于图片生成。"), Self.label("标签"), tagsField,
         Self.label("额外请求头 · 请将 API Key 填在上方钥匙串字段"), headerRows, add,
         Self.label("附加请求参数（JSON 对象，可留空）"), bodyView,
         Self.label("温度、Top P 和最大输出长度可在助手设置中调整。")].forEach { advanced.addArrangedSubview($0) }
        disclosure.accessibilityIdentifier = "provider.advanced"
        disclosure.contentHorizontalAlignment = .leading
        disclosure.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            view.endEditing(true)
            setExpanded(advanced.isHidden)
        }, for: .touchUpInside)
        if let fields = try? JSONDecoder().decode([String:String].self, from: Data(loadedHeaders.utf8)) {
            for name in fields.keys.sorted() { addHeader(name, fields[name] ?? "") }
        } else if !loadedHeaders.isEmpty {
            addHeader("", loadedHeaders)
        }
        setExpanded(false)
        check.configuration = .tinted()
        check.setTitle("测试连接", for: .normal)
        check.accessibilityIdentifier = "provider.test"
        check.addAction(UIAction { [weak self] _ in self?.runCheck(catalog: false) }, for: .touchUpInside)
        discoverModelsButton.setTitle("获取模型列表", for: .normal)
        modelField.placeholder = "从列表选择，或手动输入模型 ID"
        status.isHidden = true
        status.accessibilityIdentifier = "provider.status"
        bodyView.delegate = self
        bodyView.smartQuotesType = .no
        bodyView.smartDashesType = .no
        bodyView.autocorrectionType = .no
        bodyView.accessibilityIdentifier = "provider.body"
        [urlField, keyField, modelField].forEach { field in
            field.addAction(UIAction { [weak self, weak field] _ in
                guard let self else { return }
                if field === urlField {
                    preset.setTitle("自定义服务  ▾", for: .normal)
                    kind.isHidden = false
                }
                invalidateCheck(resetCatalog: field !== modelField)
            }, for: .editingChanged)
        }
        kind.addAction(UIAction { [weak self] _ in self?.invalidateCheck(resetCatalog: true) }, for: .valueChanged)
        let stack = UIStackView(arrangedSubviews: [
            preset, kind, Self.label("名称"), nameField, Self.label("API 根地址"), urlField,
            Self.label("API Key（保存在钥匙串）"), keyField,
            Self.label("默认模型"), modelField, discoverModelsButton, check, status, disclosure, advanced
        ])
        [preset, check, disclosure, discoverModelsButton].forEach { button in
            button.snp.makeConstraints { $0.height.greaterThanOrEqualTo(44) }
        }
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
        keyField.clearButtonMode = .never
        bodyView.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        bodyView.backgroundColor = Ink.surfaceBright
        bodyView.layer.cornerRadius = 10
        bodyView.snp.makeConstraints { $0.height.equalTo(120).priority(999) }
        scrollView.keyboardDismissMode = .interactive
    }

    private func setExpanded(_ open: Bool) {
        advanced.isHidden = !open
        let configured = !headerRows.arrangedSubviews.isEmpty || !(tagsField.text ?? "").isEmpty || !["{}", ""].contains(bodyView.text.trimmingCharacters(in: .whitespacesAndNewlines))
        disclosure.setTitle(open ? "收起高级设置  ∧" : (configured ? "高级设置 · 已配置  ▾" : "高级设置（可选）  ▾"), for: .normal)
    }

    private func choose(_ item: ProviderPreset?) {
        guard let item else { preset.setTitle("自定义服务  ▾", for: .normal); kind.isHidden = false; return }
        let apply = { [weak self] in
            guard let self else { return }
            if root != item.root {
                keyField.text = ""
                modelField.text = ""
                headerRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
                bodyView.text = "{}"
                invalidateCheck(resetCatalog: true)
                setExpanded(false)
            }
            authorizedHost = item.root
            nameField.text = item.name
            urlField.text = item.root
            kind.selectedSegmentIndex = ProviderProtocol.allCases.firstIndex(of: item.api) ?? 0
            kind.isHidden = true
            preset.setTitle(item.name + "  ▾", for: .normal)
            invalidateCheck(resetCatalog: true)
        }
        if root != item.root && (!key.isEmpty || !modelID.isEmpty || !headerRows.arrangedSubviews.isEmpty || !["{}", ""].contains(bodyView.text)) {
            confirm("切换到\(item.name)？", "当前表单中的密钥、模型和请求参数会清空。保存后才会更新原配置。", apply)
        } else { apply() }
    }

    private func confirm(_ title: String, _ message: String, _ action: @escaping () -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "继续", style: .default) { _ in action() })
        present(alert, animated: true)
    }

    private func addHeader(_ name: String = "", _ value: String = "") {
        let title = Self.field(placeholder: "字段名")
        let content = Self.field(placeholder: "字段值")
        title.text = name
        content.text = value
        for field in [title, content] {
            field.borderStyle = .roundedRect
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.smartQuotesType = .no
            field.smartDashesType = .no
            field.addAction(UIAction { [weak self] _ in self?.invalidateCheck(resetCatalog: true) }, for: .editingChanged)
        }
        let remove = UIButton(type: .system)
        remove.setImage(UIImage(systemName: "minus.circle"), for: .normal)
        remove.accessibilityLabel = "移除请求头"
        let row = UIStackView(arrangedSubviews: [title, content, remove])
        row.spacing = 6
        title.snp.makeConstraints { $0.width.equalTo(content) }
        remove.snp.makeConstraints { $0.width.equalTo(44); $0.height.equalTo(44).priority(999) }
        remove.addAction(UIAction { [weak self, weak row] _ in
            row?.removeFromSuperview()
            self?.invalidateCheck(resetCatalog: true)
        }, for: .touchUpInside)
        headerRows.addArrangedSubview(row)
    }

    private func parameters() throws -> ([String:String], JSONObject) {
        let rows = headerRows.arrangedSubviews.compactMap { view -> (String,String)? in
            guard let row = view as? UIStackView else { return nil }
            let fields = row.arrangedSubviews.compactMap { $0 as? UITextField }
            return (fields[0].text ?? "", fields[1].text ?? "")
        }
        let text = bodyView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let object = try? JSONSerialization.jsonObject(with: Data((text.isEmpty ? "{}" : text).utf8)) as? JSONObject else {
            throw ProviderFormError("附加请求参数应为 JSON 对象。不需要时可清空。")
        }
        return (try ProviderCheck.headers(rows), object)
    }

    private func invalidateCheck(resetCatalog: Bool = false) {
        pending?.cancel()
        pending = nil
        if resetCatalog { catalog = nil; favoriteDraft = nil }
        status.isHidden = true
        discoverModelsButton.isEnabled = true
        check.isEnabled = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        invalidateCheck()
    }

    private func confirmAddress(_ action: @escaping () -> Void) {
        guard let url = URL(string: root), let host = url.host, !host.isEmpty,
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.user == nil, url.password == nil else {
            showEditorError("请填写有效的 API 根地址，勿在地址中填写账号或密码。")
            return
        }
        if authorizedHost != root && (!key.isEmpty || !headerRows.arrangedSubviews.isEmpty || url.scheme == "http") {
            confirm("确认服务地址", "请求将发往 \(url.scheme ?? "")://\(host)。请确认该地址可信，HTTP 不会加密传输。") { [weak self] in
                self?.authorizedHost = self?.root
                action()
            }
        } else { action() }
    }

    @objc private func save() {
        confirmAddress { [weak self] in self?.saveValidated() }
    }

    private func saveValidated() {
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
        do {
            let (headers, _) = try parameters()
            let json = String(decoding: try JSONEncoder().encode(headers), as: UTF8.self)
            let body = bodyView.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let tags = (tagsField.text ?? "").split(whereSeparator: { $0 == "," || $0 == "，" }).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            onSave?(record, key, json, body.isEmpty ? "{}" : body, Array(Set(tags)).sorted())
        } catch { setExpanded(true); showEditorError(error.localizedDescription) }
    }

    @objc private func discoverModels() {
        runCheck(catalog: true)
    }

    private func runCheck(catalog: Bool) {
        view.endEditing(true)
        guard catalog || !modelID.isEmpty else { showEditorError("请先选择或填写模型 ID。 "); return }
        confirmAddress { [weak self] in
            guard let self else { return }
            do {
                let (headers, extra) = try parameters()
                let request = try ProviderCheck.request(api: api, root: root, key: key, headers: headers, model: catalog ? nil : modelID, extra: extra)
                if catalog { send(request, catalog: true) }
                else {
                    confirm("测试 \(modelID)？", "向 \(request.url?.host ?? "") 发送一条“只回复 OK”的请求，包含附加参数，不带聊天历史。服务商可能计费。") { [weak self] in
                        self?.send(request, catalog: false)
                    }
                }
            } catch { setExpanded(true); showEditorError(error.localizedDescription) }
        }
    }

    private func send(_ request: URLRequest, catalog: Bool) {
        invalidateCheck()
        discoverModelsButton.isEnabled = false
        check.isEnabled = false
        status.isHidden = false
        status.text = catalog ? "正在获取模型…" : "正在等待模型回复…"
        pending = Task { [weak self] in
            let session = URLSession(configuration: .ephemeral, delegate: ProviderRedirectGuard(), delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            do {
                let (data, response) = try await session.data(for: request)
                guard let self, !Task.isCancelled else { return }
                let models = try ProviderCheck.validate(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0, api: api, catalog: catalog)
                invalidateCheck()
                status.isHidden = false
                status.text = catalog ? "获取到 \(models.count) 个模型" : "连接成功，已收到模型响应。"
                if catalog { presentModelChoices(models) }
            } catch {
                guard let self, !Task.isCancelled else { return }
                invalidateCheck()
                status.isHidden = false
                status.text = error.localizedDescription + (catalog ? " 也可手动填写模型 ID。" : "")
            }
        }
    }

    func commitCatalog() {
        let id = provider?.id ?? draftProviderID
        let changed = provider != nil && (originalHost != root || provider?.api != api)
        if let catalog { UserDefaults.standard.set(catalog, forKey: "models." + id) }
        else if changed { UserDefaults.standard.removeObject(forKey: "models." + id) }
        else if let provider { ChatPreferences.rememberModel(provider) }
        if let favoriteDraft { UserDefaults.standard.set(favoriteDraft.sorted(), forKey: modelFavoritesKey) }
    }

    private func presentModelChoices(_ models: [String]) {
        let key = modelFavoritesKey
        catalog = models
        let favorites = favoriteDraft ?? Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let alert = UIAlertController(title: "模型目录", message: "选择模型后可设为当前模型，或单独管理收藏。", preferredStyle: .actionSheet)
        for model in models {
            let favorite = favorites.contains(model)
            alert.addAction(UIAlertAction(title: model, style: .default) { [weak self] _ in
                guard let self else { return }
                let choice = UIAlertController(title: model, message: favorite ? "已收藏此模型。" : nil, preferredStyle: .alert)
                choice.addAction(UIAlertAction(title: "设为当前模型", style: .default) { _ in self.modelField.text = model })
                choice.addAction(UIAlertAction(title: favorite ? "取消收藏" : "收藏模型", style: .default) { _ in
                    var current = favorites
                    if favorite { current.remove(model) } else { current.insert(model) }
                    self.favoriteDraft = current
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

}

extension ProviderEditorViewController: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) { invalidateCheck() }
}

final class ProviderRedirectGuard: NSObject, URLSessionTaskDelegate {
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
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
