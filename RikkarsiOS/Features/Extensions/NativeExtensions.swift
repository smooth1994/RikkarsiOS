import CryptoKit
import AuthenticationServices
import EventKit
import EventKitUI
import Foundation
import SnapKit
import UIKit
import UniformTypeIdentifiers

@MainActor
final class NativeExtensionsViewController: UITableViewController {
    private let entries: [(String, String, () -> UIViewController)]

    init() {
        entries = [
            ("Agent 工具", "多步工具调用与只读设备能力", { AgentToolsInfoViewController() }),
            ("Skills", "管理全局提示技能", { SkillLibraryViewController() }),
            ("记忆", "保存与检索普通记忆", { MemoryLibraryViewController() }),
            ("结构化记忆表", "按模板管理带字段校验的记忆文档", { StructuredMemoryTablesViewController() }),
            ("MCP 服务器", "配置 Streamable HTTP MCP 服务", { MCPServersViewController() }),
            ("MCP OAuth", "通过系统浏览器完成 OAuth 2.1 授权", { MCPOAuthViewController() }),
            ("工作区", "通过系统文件选择器授权目录", { WorkspaceLibraryViewController() }),
            ("日历", "查询设备日历并创建日程", { CalendarEventsViewController() }),
            ("全局搜索", "在会话、消息、Skills 和记忆中查找内容", { GlobalSearchViewController() }),
            ("诊断日志", "查看脱敏的本机运行诊断", { DiagnosticsViewController() })
        ]
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "扩展"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Feature")
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { entries.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Feature", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = entries[indexPath.row].0
        content.secondaryText = entries[indexPath.row].1
        content.image = UIImage(systemName: ["point.3.connected.trianglepath.dotted", "sparkles", "brain", "tablecells", "network", "person.badge.key", "folder", "calendar", "magnifyingglass", "stethoscope"][indexPath.row])
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        navigationController?.pushViewController(entries[indexPath.row].2(), animated: true)
    }
}

@MainActor
final class AgentToolsInfoViewController: UITableViewController {
    private let rows = [
        ("对话工具循环", "模型可连续调用受限工具，最多执行 8 次后结束，用户仍可随时取消请求。"),
        ("Skills", "已启用的 Skill 内容可按需加入当前对话上下文。"),
        ("记忆检索", "通过关键词检索本地记忆，不会自动写入或删除记忆。"),
        ("工作区文件", "仅在用户通过 Files 授权目录后，Agent 才能列目录和读取文本文件。"),
        ("日历查询", "使用系统 EventKit 权限查询日历，创建和修改事件仍由用户在原生日历界面操作。"),
        ("MCP", "只有在服务器设置中明确开启自动调用的服务才会向模型提供工具。OAuth、SSE-only 服务和需逐次授权的远程工具暂未接入。")
    ]
    override func viewDidLoad() { super.viewDidLoad(); title = "Agent 工具"; tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Info") }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Info", for: indexPath)
        var content = cell.defaultContentConfiguration(); content.text = rows[indexPath.row].0; content.secondaryText = rows[indexPath.row].1; content.secondaryTextProperties.numberOfLines = 0; cell.contentConfiguration = content
        return cell
    }
}

@MainActor
private final class GlobalSearchViewController: UIViewController, UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate {
    private let searchBar = UISearchBar()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var rows: [(title: String, detail: String, conversationID: String?)] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "全局搜索"
        view.backgroundColor = .systemGroupedBackground
        searchBar.placeholder = "搜索消息、会话、Skills 或记忆"
        searchBar.delegate = self
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Search")
        view.addSubview(searchBar)
        view.addSubview(tableView)
        searchBar.snp.makeConstraints { $0.top.leading.trailing.equalTo(view.safeAreaLayoutGuide) }
        tableView.snp.makeConstraints { $0.top.equalTo(searchBar.snp.bottom); $0.leading.trailing.bottom.equalTo(view.safeAreaLayoutGuide) }
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) { reload(query: searchText) }
    private func reload(query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { rows = []; tableView.reloadData(); return }
        var result: [(String, String, String?)] = []
        let conversations = (try? AppDatabase.shared.conversations()) ?? []
        for conversation in conversations where conversation.title.lowercased().contains(q) {
            result.append((conversation.title, "会话", conversation.id))
        }
        for conversation in conversations {
            let messages = (try? AppDatabase.shared.messages(for: conversation.id)) ?? []
            for message in messages where message.content.lowercased().contains(q) {
                result.append((String(message.content.prefix(100)), "消息 · \(conversation.title)", conversation.id))
            }
        }
        for skill in (try? AppDatabase.shared.skills()) ?? [] where "\(skill.name) \(skill.descriptionText) \(skill.content)".lowercased().contains(q) {
            result.append((skill.name, "Skill", nil))
        }
        for memory in (try? AppDatabase.shared.memories(includeArchived: false)) ?? [] where memory.content.lowercased().contains(q) {
            result.append((String(memory.content.prefix(100)), "记忆", nil))
        }
        rows = Array(result.prefix(100))
        tableView.reloadData()
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Search", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = rows[indexPath.row].title
        content.secondaryText = rows[indexPath.row].detail
        content.secondaryTextProperties.numberOfLines = 2
        cell.contentConfiguration = content
        cell.accessoryType = rows[indexPath.row].conversationID == nil ? .none : .disclosureIndicator
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let id = rows[indexPath.row].conversationID,
              let conversation = try? AppDatabase.shared.conversations().first(where: { $0.id == id }),
              let provider = try? AppDatabase.shared.providers().first(where: { $0.id == conversation.providerID }) else { return }
        let assistantID = try? AppDatabase.shared.assistantID(forConversation: id)
        let assistant = (try? AppDatabase.shared.assistants())?.first { $0.id == assistantID }
        navigationController?.pushViewController(ChatViewController(conversation: conversation, provider: provider, assistant: assistant), animated: true)
    }
}

@MainActor
private final class DiagnosticsViewController: UITableViewController {
    private var entries: [(String, String)] = []
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "诊断日志"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Diagnostic")
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(title: "复制", style: .plain, target: self, action: #selector(copyLog)),
            UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(shareLog))
        ]
        reload()
    }
    private func reload() {
        let providers = (try? AppDatabase.shared.providers()) ?? []
        let conversations = (try? AppDatabase.shared.conversations()) ?? []
        let workspaces = (try? AppDatabase.shared.workspaces()) ?? []
        entries = [
            ("系统", "iOS \(UIDevice.current.systemVersion) · 最低支持 iOS 17.0"),
            ("数据库", "Provider \(providers.count) · 会话 \(conversations.count) · 工作区 \(workspaces.count)"),
            ("键盘", "IQKeyboardManager 已启用"),
            ("沙盒", "工作区文件访问仅限用户授权的安全作用域目录"),
            ("网络", "请求日志不保存 API Key，Provider URL 和 Headers 仅用于当前配置")
        ]
        tableView.reloadData()
    }
    private var logText: String { entries.map { "\($0.0)：\($0.1)" }.joined(separator: "\n") }
    @objc private func copyLog() { UIPasteboard.general.string = logText; presentError(title: "已复制", message: "脱敏诊断信息已复制到剪贴板。") }
    @objc private func shareLog() {
        let share = UIActivityViewController(activityItems: [logText], applicationActivities: nil)
        if let popover = share.popoverPresentationController { popover.barButtonItem = navigationItem.rightBarButtonItems?.last }
        present(share, animated: true)
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { entries.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Diagnostic", for: indexPath)
        var content = cell.defaultContentConfiguration(); content.text = entries[indexPath.row].0; content.secondaryText = entries[indexPath.row].1; content.secondaryTextProperties.numberOfLines = 0; cell.contentConfiguration = content
        return cell
    }
}

@MainActor
final class SkillLibraryViewController: UITableViewController {
    private var skills: [SkillRecord] = []
    override func viewDidLoad() {
        super.viewDidLoad(); title = "Skills"; tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Skill")
        navigationItem.rightBarButtonItems = [UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(add)), UIBarButtonItem(title: "导入文件", style: .plain, target: self, action: #selector(importFile))]
    }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reload() }
    private func reload() { skills = (try? AppDatabase.shared.skills(scope: "global")) ?? []; tableView.reloadData() }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { skills.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = skills[indexPath.row]; let cell = tableView.dequeueReusableCell(withIdentifier: "Skill", for: indexPath)
        var c = cell.defaultContentConfiguration(); c.text = item.name; c.secondaryText = item.descriptionText.isEmpty ? "\(item.content.count) 字符" : item.descriptionText; c.image = UIImage(systemName: item.isEnabled ? "sparkles" : "sparkles.slash"); cell.contentConfiguration = c; cell.accessoryType = .disclosureIndicator; return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { tableView.deselectRow(at: indexPath, animated: true); edit(skills[indexPath.row]) }
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let skill = skills[indexPath.row]
        let toggle = UIContextualAction(style: .normal, title: skill.isEnabled ? "停用" : "启用") { [weak self] _, _, done in
            do { var updated = skill; updated.isEnabled.toggle(); updated.updatedAt = Date().timeIntervalSince1970; try AppDatabase.shared.save(updated); self?.reload(); done(true) } catch { self?.showError(error); done(false) }
        }
        let delete = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in do { try AppDatabase.shared.deleteSkill(id: skill.id); self?.reload(); done(true) } catch { self?.showError(error); done(false) } }
        return UISwipeActionsConfiguration(actions: [delete, toggle])
    }
    @objc private func add() { edit(nil) }
    @objc private func importFile() {
        let markdown = UTType(filenameExtension: "md") ?? .plainText
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.plainText, markdown], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }
    private func edit(_ existing: SkillRecord?) {
        let editor = SkillEditorViewController(skill: existing)
        editor.onSave = { [weak self] name, description, content in
            do {
                let old = existing
                let record = SkillRecord(id: old?.id ?? UUID().uuidString, name: name, descriptionText: description, content: content, scope: "global", scopeID: "", isEnabled: old?.isEnabled ?? true, updatedAt: Date().timeIntervalSince1970)
                try AppDatabase.shared.save(record); self?.reload(); self?.navigationController?.popViewController(animated: true)
            } catch { self?.showError(error) }
        }
        navigationController?.pushViewController(editor, animated: true)
    }
    private func showError(_ error: Error) { presentError(title: "Skill 操作失败", message: error.localizedDescription) }
}

extension SkillLibraryViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first, let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        let raw = url.deletingPathExtension().lastPathComponent
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        do { try AppDatabase.shared.save(SkillRecord(id: UUID().uuidString, name: name, descriptionText: "", content: content, scope: "global", scopeID: "", isEnabled: true, updatedAt: Date().timeIntervalSince1970)); reload() }
        catch { showError(error) }
    }
}

@MainActor
private final class SkillEditorViewController: UIViewController {
    var onSave: ((String, String, String) -> Void)?
    private let name = UITextField(); private let summary = UITextField(); private let body = UITextView()
    init(skill: SkillRecord?) { super.init(nibName: nil, bundle: nil); name.text = skill?.name; summary.text = skill?.descriptionText; body.text = skill?.content ?? "" }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad(); title = name.text == nil ? "新建 Skill" : "编辑 Skill"; view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "保存", style: .done, target: self, action: #selector(save))
        name.borderStyle = .roundedRect; name.placeholder = "名称"; summary.borderStyle = .roundedRect; summary.placeholder = "简短说明（可选）"
        body.font = .preferredFont(forTextStyle: .body); body.backgroundColor = .secondarySystemGroupedBackground; body.layer.cornerRadius = 10
        let stack = UIStackView(arrangedSubviews: [name, summary, body]); stack.axis = .vertical; stack.spacing = 12
        view.addSubview(stack); stack.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide).inset(16) }; name.snp.makeConstraints { $0.height.equalTo(44) }; summary.snp.makeConstraints { $0.height.equalTo(44) }
    }
    @objc private func save() { let n = name.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""; guard !n.isEmpty, !body.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { presentError(title: "内容不完整", message: "名称和内容都不能为空。"); return }; onSave?(n, summary.text ?? "", body.text) }
}

@MainActor
final class MemoryLibraryViewController: UITableViewController {
    private var memories: [MemoryRecord] = []
    override func viewDidLoad() { super.viewDidLoad(); title = "记忆"; tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Memory"); navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(add)) }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reload() }
    private func reload() { memories = (try? AppDatabase.shared.memories()) ?? []; tableView.reloadData() }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { memories.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { let item = memories[indexPath.row]; let cell = tableView.dequeueReusableCell(withIdentifier: "Memory", for: indexPath); let assistantName = (try? AppDatabase.shared.assistants().first { $0.id == item.scopeID }?.name) ?? nil; let scopeName = item.scope == "global" ? "全局" : "助手 · \(assistantName ?? "已删除")"; var c = cell.defaultContentConfiguration(); c.text = String(item.content.prefix(72)); c.secondaryText = "\(scopeName) · \(Date(timeIntervalSince1970: item.updatedAt).formatted(date: .abbreviated, time: .shortened))"; cell.contentConfiguration = c; cell.accessoryType = .disclosureIndicator; return cell }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { tableView.deselectRow(at: indexPath, animated: true); edit(memories[indexPath.row]) }
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? { let item = memories[indexPath.row]; let archive = UIContextualAction(style: .normal, title: item.isArchived ? "恢复" : "归档") { [weak self] _, _, done in do { var copy = item; copy.isArchived.toggle(); copy.updatedAt = Date().timeIntervalSince1970; try AppDatabase.shared.save(copy); self?.reload(); done(true) } catch { self?.show(error); done(false) } }; let delete = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in do { try AppDatabase.shared.deleteMemory(id: item.id); self?.reload(); done(true) } catch { self?.show(error); done(false) } }; return UISwipeActionsConfiguration(actions: [delete, archive]) }
    @objc private func add() { edit(nil) }
    private func edit(_ existing: MemoryRecord?) {
        let assistants = ((try? AppDatabase.shared.assistants()) ?? []).filter { !$0.isArchived }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let editor = MemoryEditorViewController(memory: existing, assistants: assistants)
        editor.onSave = { [weak self] content, scope, scopeID in do { let old = existing; let now = Date().timeIntervalSince1970; try AppDatabase.shared.save(MemoryRecord(id: old?.id ?? UUID().uuidString, content: content, scope: scope, scopeID: scopeID, createdAt: old?.createdAt ?? now, updatedAt: now, isArchived: old?.isArchived ?? false)); self?.reload(); self?.navigationController?.popViewController(animated: true) } catch { self?.show(error) } }
        navigationController?.pushViewController(editor, animated: true)
    }
    private func show(_ error: Error) { presentError(title: "记忆操作失败", message: error.localizedDescription) }
}

@MainActor
private final class MemoryEditorViewController: UIViewController {
    var onSave: ((String, String, String) -> Void)?
    private let text = UITextView()
    private let scopeButton = UIButton(type: .system)
    private let assistants: [AssistantRecord]
    private var selectedScope: String
    private var selectedAssistantID: String
    init(memory: MemoryRecord?, assistants: [AssistantRecord]) {
        self.assistants = assistants
        selectedScope = memory?.scope ?? "global"
        selectedAssistantID = memory?.scopeID ?? ""
        super.init(nibName: nil, bundle: nil)
        text.text = memory?.content ?? ""
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad(); title = "记忆内容"; view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "保存", style: .done, target: self, action: #selector(save))
        text.font = .preferredFont(forTextStyle: .body); text.backgroundColor = .secondarySystemGroupedBackground; text.layer.cornerRadius = 10
        scopeButton.contentHorizontalAlignment = .left
        scopeButton.addTarget(self, action: #selector(chooseScope), for: .touchUpInside)
        view.addSubview(scopeButton); view.addSubview(text)
        scopeButton.snp.makeConstraints { $0.top.leading.trailing.equalTo(view.safeAreaLayoutGuide).inset(16); $0.height.equalTo(44) }
        text.snp.makeConstraints { $0.top.equalTo(scopeButton.snp.bottom).offset(12); $0.leading.trailing.bottom.equalTo(view.safeAreaLayoutGuide).inset(16) }
        updateScopeTitle()
    }
    private func updateScopeTitle() {
        let name = assistants.first(where: { $0.id == selectedAssistantID })?.name ?? "已删除的助手"
        scopeButton.setTitle(selectedScope == "global" ? "记忆范围  ·  全局  ▾" : "记忆范围  ·  \(name)  ▾", for: .normal)
    }
    @objc private func chooseScope() {
        let menu = UIAlertController(title: "记忆范围", message: nil, preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: "全局", style: .default) { [weak self] _ in self?.selectedScope = "global"; self?.selectedAssistantID = ""; self?.updateScopeTitle() })
        for assistant in assistants {
            menu.addAction(UIAlertAction(title: "助手 · \(assistant.name)", style: .default) { [weak self] _ in self?.selectedScope = "assistant"; self?.selectedAssistantID = assistant.id; self?.updateScopeTitle() })
        }
        menu.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = menu.popoverPresentationController { popover.sourceView = scopeButton; popover.sourceRect = scopeButton.bounds }
        present(menu, animated: true)
    }
    @objc private func save() {
        let content = text.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { presentError(title: "内容不能为空", message: "请先填写记忆内容。"); return }
        guard selectedScope == "global" || !selectedAssistantID.isEmpty else { presentError(title: "请选择助手", message: "助手范围的记忆需要关联到一个助手。"); return }
        onSave?(content, selectedScope, selectedScope == "assistant" ? selectedAssistantID : "")
    }
}

@MainActor
final class StructuredMemoryTablesViewController: UITableViewController {
    private var templates: [MemoryTableTemplateRecord] = []
    override func viewDidLoad() { super.viewDidLoad(); title = "结构化记忆表"; tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Template"); navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(add)) }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reload() }
    private func reload() { templates = (try? AppDatabase.shared.memoryTableTemplates()) ?? []; tableView.reloadData() }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { templates.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { let item = templates[indexPath.row]; let cell = tableView.dequeueReusableCell(withIdentifier: "Template", for: indexPath); var c = cell.defaultContentConfiguration(); c.text = item.name; c.secondaryText = item.descriptionText.isEmpty ? item.schemaJSON : item.descriptionText; c.secondaryTextProperties.numberOfLines = 2; c.image = UIImage(systemName: "tablecells"); cell.contentConfiguration = c; cell.accessoryType = .disclosureIndicator; return cell }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { tableView.deselectRow(at: indexPath, animated: true); navigationController?.pushViewController(StructuredMemoryDocumentsViewController(template: templates[indexPath.row]), animated: true) }
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? { let item = templates[indexPath.row]; let action = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in do { try AppDatabase.shared.deleteMemoryTableTemplate(id: item.id); self?.reload(); done(true) } catch { self?.presentError(title: "删除失败", message: error.localizedDescription); done(false) } }; return UISwipeActionsConfiguration(actions: [action]) }
    @objc private func add() {
        let editor = StructuredMemoryTemplateEditorViewController(template: nil)
        editor.onSave = { [weak self] record in
            do { try AppDatabase.shared.save(record); self?.reload(); self?.navigationController?.popViewController(animated: true) }
            catch { self?.presentError(title: "模板无效", message: error.localizedDescription) }
        }
        navigationController?.pushViewController(editor, animated: true)
    }
}

@MainActor
private final class StructuredMemoryTemplateEditorViewController: UIViewController {
    var onSave: ((MemoryTableTemplateRecord) -> Void)?
    private let existing: MemoryTableTemplateRecord?
    private let name = UITextField()
    private let summary = UITextField()
    private let schema = UITextView()
    init(template: MemoryTableTemplateRecord?) { existing = template; super.init(nibName: nil, bundle: nil); name.text = template?.name; summary.text = template?.descriptionText; schema.text = template?.schemaJSON ?? #"{"type":"object","properties":{}}"# }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad(); title = existing == nil ? "新建结构化模板" : "编辑结构化模板"; view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "保存", style: .done, target: self, action: #selector(save))
        name.borderStyle = .roundedRect; name.placeholder = "模板名称"
        summary.borderStyle = .roundedRect; summary.placeholder = "说明（可选）"
        schema.font = .monospacedSystemFont(ofSize: 14, weight: .regular); schema.backgroundColor = .secondarySystemGroupedBackground; schema.layer.cornerRadius = 10; schema.autocapitalizationType = .none; schema.autocorrectionType = .no
        let label = UILabel.sectionTitle("JSON Schema（必须是 object）")
        let stack = UIStackView(arrangedSubviews: [name, summary, label, schema]); stack.axis = .vertical; stack.spacing = 12
        let scroll = UIScrollView(); view.addSubview(scroll); scroll.addSubview(stack)
        scroll.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
        stack.snp.makeConstraints { $0.edges.equalTo(scroll.contentLayoutGuide).inset(16); $0.width.equalTo(scroll.frameLayoutGuide).offset(-32) }
        [name, summary].forEach { $0.snp.makeConstraints { $0.height.equalTo(44) } }; schema.snp.makeConstraints { $0.height.equalTo(360) }
    }
    @objc private func save() {
        let cleanName = name.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !cleanName.isEmpty else { presentError(title: "名称不能为空", message: "请填写模板名称。"); return }
        let now = Date().timeIntervalSince1970
        onSave?(MemoryTableTemplateRecord(id: existing?.id ?? UUID().uuidString, name: cleanName, descriptionText: summary.text ?? "", schemaJSON: schema.text.trimmingCharacters(in: .whitespacesAndNewlines), scope: existing?.scope ?? "global", scopeID: existing?.scopeID ?? "", updatedAt: now))
    }
}

@MainActor
private final class StructuredMemoryDocumentsViewController: UITableViewController {
    private let template: MemoryTableTemplateRecord; private var items: [MemoryTableDocumentRecord] = []; private var trash = false
    init(template: MemoryTableTemplateRecord) { self.template = template; super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() { super.viewDidLoad(); title = template.name; tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Document"); navigationItem.rightBarButtonItems = [UIBarButtonItem(title: "回收站", style: .plain, target: self, action: #selector(toggleTrash)), UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(add))] }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reload() }
    private func reload() { items = ((try? AppDatabase.shared.memoryTableDocuments(templateID: template.id, includeDeleted: true)) ?? []).filter { $0.isDeleted == trash }; tableView.reloadData() }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { let item = items[indexPath.row]; let cell = tableView.dequeueReusableCell(withIdentifier: "Document", for: indexPath); var c = cell.defaultContentConfiguration(); c.text = item.title; c.secondaryText = "修订版 \(item.revision)"; c.image = UIImage(systemName: trash ? "trash" : "doc.text"); cell.contentConfiguration = c; cell.accessoryType = .disclosureIndicator; return cell }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { tableView.deselectRow(at: indexPath, animated: true); edit(items[indexPath.row]) }
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? { let item = items[indexPath.row]; let action = UIContextualAction(style: trash ? .normal : .destructive, title: trash ? "恢复" : "移至回收站") { [weak self] _, _, done in guard let self else { done(false); return }; do { try AppDatabase.shared.setMemoryTableDocumentDeleted(!self.trash, id: item.id); self.reload(); done(true) } catch { self.presentError(title: "更新失败", message: error.localizedDescription); done(false) } }; return UISwipeActionsConfiguration(actions: [action]) }
    @objc private func toggleTrash() { trash.toggle(); navigationItem.rightBarButtonItems?.first?.title = trash ? "返回文档" : "回收站"; navigationItem.rightBarButtonItems?.last?.isEnabled = !trash; reload() }
    @objc private func add() { edit(nil) }
    private func edit(_ old: MemoryTableDocumentRecord?) {
        let editor = StructuredMemoryDocumentEditorViewController(template: template, document: old)
        editor.onSave = { [weak self] item, expectedRevision in
            guard let self else { return }
            do { try AppDatabase.shared.save(item, expectedRevision: expectedRevision); self.reload(); self.navigationController?.popViewController(animated: true) }
            catch { self.presentError(title: "保存失败", message: error.localizedDescription) }
        }
        navigationController?.pushViewController(editor, animated: true)
    }
}

@MainActor
private final class StructuredMemoryDocumentEditorViewController: UIViewController {
    var onSave: ((MemoryTableDocumentRecord, Int?) -> Void)?
    private let template: MemoryTableTemplateRecord
    private let existing: MemoryTableDocumentRecord?
    private let titleField = UITextField()
    private let payload = UITextView()
    init(template: MemoryTableTemplateRecord, document: MemoryTableDocumentRecord?) { self.template = template; existing = document; super.init(nibName: nil, bundle: nil); titleField.text = document?.title; payload.text = document?.payloadJSON ?? "{}" }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad(); title = existing == nil ? "新建记忆文档" : "编辑记忆文档"; view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "保存", style: .done, target: self, action: #selector(save))
        titleField.borderStyle = .roundedRect; titleField.placeholder = "标题"
        payload.font = .monospacedSystemFont(ofSize: 14, weight: .regular); payload.backgroundColor = .secondarySystemGroupedBackground; payload.layer.cornerRadius = 10; payload.autocapitalizationType = .none; payload.autocorrectionType = .no
        let note = UILabel(); note.text = "内容必须符合模板 JSON Schema。\n模板：\(template.name)\n\(template.schemaJSON)"; note.numberOfLines = 0; note.textColor = .secondaryLabel; note.font = .preferredFont(forTextStyle: .footnote)
        let stack = UIStackView(arrangedSubviews: [titleField, note, payload]); stack.axis = .vertical; stack.spacing = 12
        let scroll = UIScrollView(); view.addSubview(scroll); scroll.addSubview(stack); scroll.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }; stack.snp.makeConstraints { $0.edges.equalTo(scroll.contentLayoutGuide).inset(16); $0.width.equalTo(scroll.frameLayoutGuide).offset(-32) }; titleField.snp.makeConstraints { $0.height.equalTo(44) }; payload.snp.makeConstraints { $0.height.equalTo(420) }
    }
    @objc private func save() {
        let cleanTitle = titleField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !cleanTitle.isEmpty else { presentError(title: "标题不能为空", message: "请填写文档标题。"); return }
        let now = Date().timeIntervalSince1970
        onSave?(MemoryTableDocumentRecord(id: existing?.id ?? UUID().uuidString, templateID: template.id, title: cleanTitle, payloadJSON: payload.text.trimmingCharacters(in: .whitespacesAndNewlines), scope: template.scope, scopeID: template.scopeID, createdAt: existing?.createdAt ?? now, updatedAt: now, revision: existing?.revision ?? 0, isDeleted: false), existing?.revision)
    }
}

@MainActor
final class MCPServersViewController: UITableViewController {
    private var servers: [MCPServerRecord] = []
    override func viewDidLoad() { super.viewDidLoad(); title = "MCP 服务器"; tableView.register(UITableViewCell.self, forCellReuseIdentifier: "MCP"); navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(add)) }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reload() }
    private func reload() { servers = (try? AppDatabase.shared.mcpServers()) ?? []; tableView.reloadData() }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { servers.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { let item = servers[indexPath.row]; let cell = tableView.dequeueReusableCell(withIdentifier: "MCP", for: indexPath); var c = cell.defaultContentConfiguration(); c.text = item.name; c.secondaryText = item.endpoint + (item.allowsAutomaticTools ? " · 自动工具已开启" : " · 调用需授权"); c.image = UIImage(systemName: item.enabled ? "network" : "network.slash"); cell.contentConfiguration = c; cell.accessoryType = .disclosureIndicator; return cell }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { tableView.deselectRow(at: indexPath, animated: true); edit(servers[indexPath.row]) }
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? { let item = servers[indexPath.row]; let test = UIContextualAction(style: .normal, title: "测试") { [weak self] _, _, done in Task { do { let names = try await MCPClient(server: item).listTools(); self?.presentError(title: "MCP 连接成功", message: "读取到 \(names.count) 个工具。\n" + names.prefix(20).joined(separator: "\n")); done(true) } catch { self?.presentError(title: "连接失败", message: error.localizedDescription); done(false) } } }; let delete = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in do { try AppDatabase.shared.deleteMCPServer(id: item.id); self?.reload(); done(true) } catch { self?.presentError(title: "删除失败", message: error.localizedDescription); done(false) } }; return UISwipeActionsConfiguration(actions: [delete, test]) }
    @objc private func add() { edit(nil) }
    private func edit(_ existing: MCPServerRecord?) { let editor = MCPServerEditorViewController(server: existing); editor.onSave = { [weak self] item in do { try AppDatabase.shared.save(item); self?.reload(); self?.navigationController?.popViewController(animated: true) } catch { self?.presentError(title: "保存失败", message: error.localizedDescription) } }; navigationController?.pushViewController(editor, animated: true) }
}

@MainActor
private final class MCPOAuthViewController: UITableViewController, ASWebAuthenticationPresentationContextProviding {
    private var servers: [MCPServerRecord] = []
    private var session: ASWebAuthenticationSession?
    override func viewDidLoad() { super.viewDidLoad(); title = "MCP OAuth"; tableView.register(UITableViewCell.self, forCellReuseIdentifier: "OAuth"); reload() }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reload() }
    private func reload() { servers = (try? AppDatabase.shared.mcpServers().filter(\.enabled)) ?? []; tableView.reloadData() }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { servers.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = servers[indexPath.row]; let cell = tableView.dequeueReusableCell(withIdentifier: "OAuth", for: indexPath)
        var c = cell.defaultContentConfiguration(); c.text = item.name
        let token = (try? KeychainStore().value(for: "mcp.\(item.id).oauth_access_token")) ?? nil
        c.secondaryText = token == nil ? "未授权 · 点按开始 OAuth 2.1" : "已保存访问令牌 · 点按重新授权"
        c.image = UIImage(systemName: token == nil ? "person.badge.key" : "checkmark.seal")
        cell.contentConfiguration = c; cell.accessoryType = .disclosureIndicator; return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { tableView.deselectRow(at: indexPath, animated: true); authorize(servers[indexPath.row]) }
    private func authorize(_ server: MCPServerRecord) {
        Task { [weak self] in
            do {
                let metadata = try await Self.discover(server: server)
                try await self?.startAuthorization(server: server, metadata: metadata)
            } catch { self?.presentError(title: "OAuth 失败", message: error.localizedDescription) }
        }
    }
    private struct Metadata: Decodable { let authorizationEndpoint: String; let tokenEndpoint: String; let registrationEndpoint: String?; enum CodingKeys: String, CodingKey { case authorizationEndpoint = "authorization_endpoint"; case tokenEndpoint = "token_endpoint"; case registrationEndpoint = "registration_endpoint" } }
    private static func discover(server: MCPServerRecord) async throws -> Metadata {
        guard let endpoint = URL(string: server.endpoint), let origin = endpoint.host else { throw OAuthError.invalidMetadata }
        var components = URLComponents(); components.scheme = endpoint.scheme; components.host = origin; components.port = endpoint.port
        let base = components.url!
        let paths = ["/.well-known/oauth-authorization-server", "/.well-known/openid-configuration"]
        for path in paths {
            guard let url = URL(string: path, relativeTo: base) else { continue }
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), let value = try? JSONDecoder().decode(Metadata.self, from: data) { return value }
        }
        throw OAuthError.invalidMetadata
    }
    private func startAuthorization(server: MCPServerRecord, metadata: Metadata) async throws {
        let verifier = Data((0..<32).map { _ in UInt8.random(in: 0...255) }).base64URLEncodedString
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncodedString
        let state = UUID().uuidString
        let callback = "rikkars-oauth://callback"
        var components = URLComponents(string: metadata.authorizationEndpoint); components?.queryItems = [
            URLQueryItem(name: "client_id", value: "rikkars-ios"), URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: callback), URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"), URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "resource", value: server.endpoint)
        ]
        guard let url = components?.url else { throw OAuthError.invalidMetadata }
        let callbackURL = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let auth = ASWebAuthenticationSession(url: url, callbackURLScheme: "rikkars-oauth") { callbackURL, error in
                if let error { continuation.resume(throwing: error) } else if let callbackURL { continuation.resume(returning: callbackURL) } else { continuation.resume(throwing: OAuthError.cancelled) }
            }
            auth.presentationContextProvider = self; auth.prefersEphemeralWebBrowserSession = false; self.session = auth; auth.start()
        }
        guard let query = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems,
              query.first(where: { $0.name == "state" })?.value == state,
              let code = query.first(where: { $0.name == "code" })?.value else { throw OAuthError.invalidCallback }
        var request = URLRequest(url: URL(string: metadata.tokenEndpoint)!); request.httpMethod = "POST"; request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let form = ["grant_type=authorization_code", "client_id=rikkars-ios", "code=\(code.formURLEncoded)", "redirect_uri=\(callback.formURLEncoded)", "code_verifier=\(verifier.formURLEncoded)"].joined(separator: "&")
        request.httpBody = Data(form.utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let access = object["access_token"] as? String else { throw OAuthError.tokenExchangeFailed(String(decoding: data.prefix(300), as: UTF8.self)) }
        try KeychainStore().set(access, for: "mcp.\(server.id).oauth_access_token")
        if let refresh = object["refresh_token"] as? String { try KeychainStore().set(refresh, for: "mcp.\(server.id).oauth_refresh_token") }
        reload(); presentError(title: "授权成功", message: "MCP 服务器已保存访问令牌。")
    }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { view.window ?? ASPresentationAnchor() }
    private enum OAuthError: LocalizedError { case invalidMetadata, cancelled, invalidCallback, tokenExchangeFailed(String); var errorDescription: String? { switch self { case .invalidMetadata: return "服务器未提供可用的 OAuth 授权元数据。"; case .cancelled: return "授权已取消。"; case .invalidCallback: return "OAuth 回调无效或 state 不匹配。"; case .tokenExchangeFailed(let detail): return "令牌交换失败：\(detail)" } } }
}

@MainActor
private final class MCPServerEditorViewController: UIViewController {
    var onSave: ((MCPServerRecord) -> Void)?
    private let existing: MCPServerRecord?
    private let name = UITextField(); private let endpoint = UITextField(); private let headers = UITextView(); private let enabled = UISwitch(); private let autoTools = UISwitch()
    init(server: MCPServerRecord?) { existing = server; super.init(nibName: nil, bundle: nil); name.text = server?.name; endpoint.text = server?.endpoint; headers.text = server?.headersJSON ?? "{}"; enabled.isOn = server?.enabled ?? true; autoTools.isOn = server?.allowsAutomaticTools ?? false }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() { super.viewDidLoad(); title = existing == nil ? "新建 MCP 服务" : "编辑 MCP 服务"; view.backgroundColor = .systemGroupedBackground; navigationItem.rightBarButtonItem = UIBarButtonItem(title: "保存", style: .done, target: self, action: #selector(save)); name.borderStyle = .roundedRect; name.placeholder = "服务器名称"; endpoint.borderStyle = .roundedRect; endpoint.placeholder = "Streamable HTTP URL"; endpoint.autocorrectionType = .no; endpoint.autocapitalizationType = .none; headers.font = .monospacedSystemFont(ofSize: 13, weight: .regular); headers.backgroundColor = .secondarySystemGroupedBackground; headers.layer.cornerRadius = 10; let enabledRow = switchRow("启用服务器", enabled); let autoRow = switchRow("允许模型自动调用此服务器工具", autoTools); let note = UILabel(); note.text = "仅支持 JSON-RPC Streamable HTTP。密钥请放在自定义 Authorization Header 中，避免填写在 URL。开启自动调用代表允许服务工具在对话中直接执行。"; note.numberOfLines = 0; note.font = .preferredFont(forTextStyle: .footnote); note.textColor = .secondaryLabel; let stack = UIStackView(arrangedSubviews: [name, endpoint, enabledRow, autoRow, UILabel.sectionTitle("自定义 Headers JSON"), headers, note]); stack.axis = .vertical; stack.spacing = 12; let scroll = UIScrollView(); view.addSubview(scroll); scroll.addSubview(stack); scroll.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }; stack.snp.makeConstraints { $0.edges.equalTo(scroll.contentLayoutGuide).inset(16); $0.width.equalTo(scroll.frameLayoutGuide).offset(-32) }; name.snp.makeConstraints { $0.height.equalTo(44) }; endpoint.snp.makeConstraints { $0.height.equalTo(44) }; headers.snp.makeConstraints { $0.height.equalTo(140) } }
    private func switchRow(_ title: String, _ control: UISwitch) -> UIView { let label = UILabel(); label.text = title; let row = UIStackView(arrangedSubviews: [label, control]); row.axis = .horizontal; row.alignment = .center; row.distribution = .equalSpacing; return row }
    @objc private func save() { let n = name.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""; let raw = endpoint.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""; guard !n.isEmpty, let url = URL(string: raw), ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil, let data = headers.text.data(using: .utf8), (try? JSONSerialization.jsonObject(with: data)) is [String: String] else { presentError(title: "配置无效", message: "名称、HTTP(S) 地址和 String-to-String Headers JSON 均需有效。"); return }; let item = MCPServerRecord(id: existing?.id ?? UUID().uuidString, name: n, endpoint: raw, headersJSON: headers.text, enabled: enabled.isOn, allowsAutomaticTools: autoTools.isOn, createdAt: existing?.createdAt ?? Date().timeIntervalSince1970); onSave?(item) }
}

struct MCPToolDescriptor: Decodable {
    let name: String
    let description: String?
    let inputSchema: [String: AnyCodableValue]?
    enum CodingKeys: String, CodingKey { case name, description; case inputSchema = "inputSchema" }
}

enum AnyCodableValue: Codable {
    case string(String), number(Double), bool(Bool), object([String: AnyCodableValue]), array([AnyCodableValue]), null
    init(from decoder: Decoder) throws { let c = try decoder.singleValueContainer(); if c.decodeNil() { self = .null } else if let v = try? c.decode(Bool.self) { self = .bool(v) } else if let v = try? c.decode(Double.self) { self = .number(v) } else if let v = try? c.decode(String.self) { self = .string(v) } else if let v = try? c.decode([String: AnyCodableValue].self) { self = .object(v) } else { self = .array(try c.decode([AnyCodableValue].self)) } }
    func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); switch self { case .string(let v): try c.encode(v); case .number(let v): try c.encode(v); case .bool(let v): try c.encode(v); case .object(let v): try c.encode(v); case .array(let v): try c.encode(v); case .null: try c.encodeNil() } }
    var json: Any { switch self { case .string(let v): return v; case .number(let v): return v; case .bool(let v): return v; case .object(let v): return v.mapValues(\.json); case .array(let v): return v.map(\.json); case .null: return NSNull() } }
}

actor MCPClient {
    enum MCPError: LocalizedError { case badURL, http(Int, String), invalidResponse(String); var errorDescription: String? { switch self { case .badURL: return "MCP URL 无效。"; case let .http(code, detail): return "MCP 返回 HTTP \(code)：\(detail)"; case let .invalidResponse(text): return "MCP 响应无法解析：\(text)" } } }

    private struct RPCReply {
        let result: Any?
        let response: HTTPURLResponse
    }

    private let server: MCPServerRecord
    private var sessionID: String?
    private var isInitialized = false
    private var nextID = 1

    init(server: MCPServerRecord) { self.server = server }

    func listTools() async throws -> [String] { try await tools().map(\.name) }
    func tools() async throws -> [MCPToolDescriptor] {
        try await initializeIfNeeded()
        let result = try await rpc(method: "tools/list", params: [:])
        guard let object = result as? [String: Any], let array = object["tools"] as? [[String: Any]] else { throw MCPError.invalidResponse("缺少 tools 列表") }
        return try array.map { try JSONDecoder().decode(MCPToolDescriptor.self, from: JSONSerialization.data(withJSONObject: $0)) }
    }
    func call(tool: String, arguments: [String: Any]) async throws -> String {
        try await initializeIfNeeded()
        let result = try await rpc(method: "tools/call", params: ["name": tool, "arguments": arguments])
        return String(data: try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]), encoding: .utf8) ?? "{}"
    }

    private func initializeIfNeeded() async throws {
        guard !isInitialized else { return }
        let reply = try await send(method: "initialize", params: [
            "protocolVersion": "2025-03-26",
            "capabilities": [String: Any](),
            "clientInfo": ["name": "RikkarsiOS", "version": "1.0"]
        ], includeID: true, initializing: true)
        guard let result = reply.result as? [String: Any], result["protocolVersion"] is String else {
            throw MCPError.invalidResponse("initialize 响应缺少 protocolVersion")
        }
        let version = result["protocolVersion"] as? String ?? "2025-03-26"
        _ = try await send(method: "notifications/initialized", params: [:], includeID: false, protocolVersion: version)
        isInitialized = true
    }

    private func rpc(method: String, params: [String: Any]) async throws -> Any {
        let first = try await send(method: method, params: params, includeID: true)
        if let error = first.result as? MCPRemoteError { throw MCPError.invalidResponse(error.message) }
        guard let result = first.result else { throw MCPError.invalidResponse("JSON-RPC 响应缺少 result") }
        return result
    }

    private func send(method: String, params: [String: Any], includeID: Bool, initializing: Bool = false, protocolVersion: String? = nil) async throws -> RPCReply {
        guard let url = URL(string: server.endpoint), ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { throw MCPError.badURL }
        guard let decodedHeaders = try? JSONSerialization.jsonObject(with: Data(server.headersJSON.utf8)) as? [String: String] else { throw MCPError.invalidResponse("Headers 必须是字符串到字符串的 JSON 对象") }
        var headers = decodedHeaders
        headers["Content-Type"] = "application/json"
        headers["Accept"] = "application/json, text/event-stream"
        let token: String?
        do { token = try await MainActor.run { try KeychainStore().value(for: "mcp.\(server.id).oauth_access_token") } }
        catch { token = nil }
        if let token, !token.isEmpty, headers["Authorization"] == nil { headers["Authorization"] = "Bearer \(token)" }
        if let sessionID { headers["MCP-Session-Id"] = sessionID }
        if let protocolVersion { headers["MCP-Protocol-Version"] = protocolVersion }
        var body: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
        if includeID { body["id"] = nextID; nextID += 1 }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MCPError.invalidResponse("无 HTTP 状态") }
        if initializing, let newSession = http.value(forHTTPHeaderField: "MCP-Session-Id") { sessionID = newSession }
        guard (200..<300).contains(http.statusCode) else { throw MCPError.http(http.statusCode, String(decoding: data.prefix(400), as: UTF8.self)) }
        guard includeID else { return RPCReply(result: nil, response: http) }
        guard let object = Self.jsonRPCObject(data: data, contentType: http.value(forHTTPHeaderField: "Content-Type")) else {
            throw MCPError.invalidResponse(String(decoding: data.prefix(400), as: UTF8.self))
        }
        if let error = object["error"] as? [String: Any] {
            let message = error["message"] as? String ?? String(describing: error)
            throw MCPError.invalidResponse(message)
        }
        guard object["id"] != nil else { throw MCPError.invalidResponse("JSON-RPC 响应缺少请求 ID") }
        return RPCReply(result: object["result"], response: http)
    }

    private static func jsonRPCObject(data: Data, contentType: String?) -> [String: Any]? {
        if contentType?.localizedCaseInsensitiveContains("text/event-stream") == true,
           let text = String(data: data, encoding: .utf8) {
            for frame in text.components(separatedBy: "\n\n") {
                let payload = frame.split(whereSeparator: \.isNewline)
                    .filter { $0.hasPrefix("data:") }
                    .map { String($0.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
                    .joined(separator: "\n")
                if let bytes = payload.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any], object["id"] != nil { return object }
            }
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

private struct MCPRemoteError { let message: String }

@MainActor
final class WorkspaceLibraryViewController: UITableViewController, UIDocumentPickerDelegate {
    private var workspaces: [WorkspaceRecord] = []
    override func viewDidLoad() { super.viewDidLoad(); title = "工作区"; tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Workspace"); navigationItem.rightBarButtonItem = UIBarButtonItem(title: "授权文件夹", style: .plain, target: self, action: #selector(pickFolder)) }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reload() }
    private func reload() { workspaces = (try? AppDatabase.shared.workspaces()) ?? []; tableView.reloadData() }
    @objc private func pickFolder() { let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false); picker.delegate = self; present(picker, animated: true) }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { guard let url = urls.first else { return }; let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }; do { let bookmark = try url.bookmarkData(); let existing = workspaces.first { $0.name == url.lastPathComponent }; try AppDatabase.shared.save(WorkspaceRecord(id: existing?.id ?? UUID().uuidString, name: url.lastPathComponent, bookmarkBase64: bookmark.base64EncodedString(), createdAt: existing?.createdAt ?? Date().timeIntervalSince1970)); reload() } catch { presentError(title: "文件夹授权失败", message: error.localizedDescription) } }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { workspaces.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { let row = workspaces[indexPath.row]; let cell = tableView.dequeueReusableCell(withIdentifier: "Workspace", for: indexPath); var c = cell.defaultContentConfiguration(); c.text = row.name; c.secondaryText = "打开文件 · 查看 Git 状态"; c.image = UIImage(systemName: "folder"); cell.contentConfiguration = c; cell.accessoryType = .disclosureIndicator; return cell }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { tableView.deselectRow(at: indexPath, animated: true); navigationController?.pushViewController(WorkspaceFilesViewController(workspace: workspaces[indexPath.row]), animated: true) }
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? { let item = workspaces[indexPath.row]; let delete = UIContextualAction(style: .destructive, title: "移除") { [weak self] _, _, done in do { try AppDatabase.shared.deleteWorkspace(id: item.id); self?.reload(); done(true) } catch { self?.presentError(title: "移除失败", message: error.localizedDescription); done(false) } }; return UISwipeActionsConfiguration(actions: [delete]) }
}

@MainActor
private final class WorkspaceFilesViewController: UITableViewController {
    private let workspace: WorkspaceRecord
    private var root: URL?
    private var scoped = false
    private var currentRelativePath = ""
    private var items: [URL] = []
    init(workspace: WorkspaceRecord) { self.workspace = workspace; super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { if scoped, let root { root.stopAccessingSecurityScopedResource() } }
    override func viewDidLoad() { super.viewDidLoad(); title = workspace.name; tableView.register(UITableViewCell.self, forCellReuseIdentifier: "File"); navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Git", style: .plain, target: self, action: #selector(showGit)) }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); resolveRoot() }
    private func resolveRoot() {
        if scoped, let root { root.stopAccessingSecurityScopedResource() }
        scoped = false
        root = nil
        do {
            guard let data = Data(base64Encoded: workspace.bookmarkBase64) else { throw CocoaError(.fileReadCorruptFile) }
            var stale = false
            let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale).standardizedFileURL
            guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
            root = url
            scoped = true
            if stale {
                var refreshed = workspace
                refreshed.bookmarkBase64 = try url.bookmarkData().base64EncodedString()
                try AppDatabase.shared.save(refreshed)
            }
            reload()
        } catch {
            presentError(title: "工作区不可用", message: "文件夹授权已失效或不可访问。请重新授权该文件夹。\n\(error.localizedDescription)")
        }
    }
    private func reload() {
        guard let root, AgentRuntime.isContainedWorkspacePath(root: root, relativePath: currentRelativePath),
              let folder = safeURL(for: currentRelativePath) else { return }
        do {
            let entries = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey], options: [])
            items = entries.filter { relativePath(for: $0).map { AgentRuntime.isContainedWorkspacePath(root: root, relativePath: $0) } ?? false }.sorted {
                let a = (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                let b = (try? $1.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                return a == b ? $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending : a
            }
        } catch {
            items = []
            presentError(title: "读取工作区失败", message: error.localizedDescription)
        }
        tableView.reloadData()
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { let url = items[indexPath.row]; let dir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false; let cell = tableView.dequeueReusableCell(withIdentifier: "File", for: indexPath); var c = cell.defaultContentConfiguration(); c.text = url.lastPathComponent; c.secondaryText = dir ? "文件夹" : ByteCountFormatter.string(fromByteCount: Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0), countStyle: .file); c.image = UIImage(systemName: dir ? "folder" : "doc.text"); cell.contentConfiguration = c; cell.accessoryType = .disclosureIndicator; return cell }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let root, let relative = relativePath(for: items[indexPath.row]),
              AgentRuntime.isContainedWorkspacePath(root: root, relativePath: relative),
              let url = safeURL(for: relative) else {
            presentError(title: "路径不可用", message: "该项目已离开授权工作区，操作已阻止。")
            return
        }
        let dir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        if dir { currentRelativePath = relative; title = url.lastPathComponent; reload() }
        else {
            guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]), data.count <= 1_500_000,
                  let text = String(data: data, encoding: .utf8) else {
                presentError(title: "无法编辑", message: "仅支持 1.5 MB 以内的 UTF-8 文本文件。")
                return
            }
            let editor = WorkspaceTextEditorViewController(rootURL: root, relativePath: relative, text: text)
            navigationController?.pushViewController(editor, animated: true)
        }
    }
    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? { guard !currentRelativePath.isEmpty else { return nil }; let button = UIButton(type: .system); button.contentHorizontalAlignment = .left; button.setTitle("‹ 返回上一级", for: .normal); button.addTarget(self, action: #selector(goUp), for: .touchUpInside); return button }
    @objc private func goUp() { currentRelativePath = (currentRelativePath as NSString).deletingLastPathComponent; title = currentRelativePath.isEmpty ? workspace.name : (currentRelativePath as NSString).lastPathComponent; reload() }
    private func relativePath(for url: URL) -> String? {
        guard let root else { return nil }
        let rootPath = root.standardizedFileURL.path
        let filePath = url.standardizedFileURL.path
        guard filePath.hasPrefix(rootPath.hasSuffix("/") ? rootPath : rootPath + "/") else { return nil }
        return String(filePath.dropFirst(rootPath.count + 1))
    }
    private func safeURL(for relativePath: String) -> URL? {
        guard let root, AgentRuntime.isContainedWorkspacePath(root: root, relativePath: relativePath) else { return nil }
        return root.appendingPathComponent(relativePath).standardizedFileURL
    }
    @objc private func showGit() {
        guard let root else { return }
        let rows = GitStatusInspector().status(at: root)
        let summary = rows.isEmpty ? "工作区干净，或仓库不存在/使用了暂不支持的 Git index 格式。" : rows.prefix(80).map { "\($0.state)  \($0.path)" }.joined(separator: "\n")
        presentError(title: "Git 工作区状态", message: summary)
    }
}

@MainActor
private final class WorkspaceTextEditorViewController: UIViewController {
    private let rootURL: URL; private let relativePath: String; private let hasScopedAccess: Bool; private let editor = UITextView()
    init(rootURL: URL, relativePath: String, text: String) { self.rootURL = rootURL; self.relativePath = relativePath; hasScopedAccess = rootURL.startAccessingSecurityScopedResource(); super.init(nibName: nil, bundle: nil); editor.text = text }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { if hasScopedAccess { rootURL.stopAccessingSecurityScopedResource() } }
    override func viewDidLoad() { super.viewDidLoad(); title = (relativePath as NSString).lastPathComponent; view.backgroundColor = .systemBackground; navigationItem.rightBarButtonItem = UIBarButtonItem(title: "保存", style: .done, target: self, action: #selector(save)); editor.font = .monospacedSystemFont(ofSize: 14, weight: .regular); editor.autocorrectionType = .no; view.addSubview(editor); editor.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide).inset(8) } }
    @objc private func save() {
        guard hasScopedAccess,
              AgentRuntime.isContainedWorkspacePath(root: rootURL, relativePath: relativePath) else {
            presentError(title: "保存已阻止", message: "文件授权已失效，或目标路径已离开授权文件夹。")
            return
        }
        guard editor.text.utf8.count <= 1_500_000 else { presentError(title: "文件过大", message: "文本文件不能超过 1.5 MB。"); return }
        do {
            let fileURL = rootURL.appendingPathComponent(relativePath).standardizedFileURL
            try Data(editor.text.utf8).write(to: fileURL, options: .atomic)
            presentError(title: "已保存", message: "文件已写入工作区。")
            navigationItem.rightBarButtonItem?.isEnabled = false
        } catch { presentError(title: "保存失败", message: error.localizedDescription) }
    }
}

struct GitStatusEntry { let state: String; let path: String }
struct GitStatusInspector {
    func status(at root: URL) -> [GitStatusEntry] {
        let gitDir = root.appendingPathComponent(".git")
        let gitIsSymlink = (try? gitDir.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
        guard !gitIsSymlink else { return [] }
        guard let index = try? Data(contentsOf: gitDir.appendingPathComponent("index")), index.count >= 12, String(data: index.prefix(4), encoding: .ascii) == "DIRC" else { return [] }
        let tracked = parseIndex(index)
        var result: [GitStatusEntry] = []
        for (path, stagedHash) in tracked {
            guard AgentRuntime.isContainedWorkspacePath(root: root, relativePath: path) else { continue }
            let file = root.appendingPathComponent(path).standardizedFileURL
            guard file.path.hasPrefix(root.standardizedFileURL.path + "/") else { continue }
            guard let bytes = try? Data(contentsOf: file) else { result.append(GitStatusEntry(state: "D", path: path)); continue }
            let header = Data("blob \(bytes.count)\0".utf8)
            let digest = Insecure.SHA1.hash(data: header + bytes).map { String(format: "%02x", $0) }.joined()
            if digest != stagedHash { result.append(GitStatusEntry(state: "M", path: path)) }
        }
        let trackedSet = Set(tracked.keys)
        if let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator {
                if url.pathComponents.contains(".git") { enumerator.skipDescendants(); continue }
                let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDirectory { continue }
                let relative = String(url.path.dropFirst(root.path.count + 1))
                if !trackedSet.contains(relative) { result.append(GitStatusEntry(state: "?", path: relative)) }
            }
        }
        return result.sorted { $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending }
    }
    private func parseIndex(_ data: Data) -> [String: String] {
        func u32(_ offset: Int) -> UInt32 { data[offset..<(offset + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) } }
        let version = u32(4); let count = min(Int(u32(8)), 200_000); guard (2...3).contains(version) else { return [:] }
        var offset = 12; var result: [String: String] = [:]
        for _ in 0..<count {
            guard offset + 62 <= data.count else { break }
            let hash = data[(offset + 40)..<(offset + 60)].map { String(format: "%02x", $0) }.joined()
            offset += 62
            let start = offset
            while offset < data.count && data[offset] != 0 { offset += 1 }
            guard offset < data.count, let path = String(data: data[start..<offset], encoding: .utf8) else { break }
            result[path] = hash; offset += 1
            let consumed = offset - start; let padding = (8 - ((62 + consumed) % 8)) % 8; offset += padding
        }
        return result
    }
}

@MainActor
final class CalendarEventsViewController: UITableViewController {
    private let store = EKEventStore(); private var events: [EKEvent] = []; private var loading = false
    override func viewDidLoad() { super.viewDidLoad(); title = "日历"; tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Event"); navigationItem.rightBarButtonItems = [UIBarButtonItem(title: "刷新", style: .plain, target: self, action: #selector(loadEvents)), UIBarButtonItem(title: "新建", style: .plain, target: self, action: #selector(createEvent))]; loadEvents() }
    @objc private func loadEvents() { guard !loading else { return }; loading = true; Task { defer { loading = false }; do { let granted = try await store.requestFullAccessToEvents(); guard granted else { presentError(title: "需要日历权限", message: "请在系统设置中允许日历访问后刷新。"); return }; let start = Calendar.current.startOfDay(for: Date()); let end = Calendar.current.date(byAdding: .day, value: 14, to: start) ?? start; let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil); events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }; tableView.reloadData() } catch { presentError(title: "读取日历失败", message: error.localizedDescription) } } }
    @objc private func createEvent() { let composer = EKEventEditViewController(); composer.eventStore = store; composer.editViewDelegate = self; present(composer, animated: true) }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { events.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { let event = events[indexPath.row]; let cell = tableView.dequeueReusableCell(withIdentifier: "Event", for: indexPath); var c = cell.defaultContentConfiguration(); c.text = event.title ?? "（无标题）"; c.secondaryText = "\(event.startDate.formatted(date: .abbreviated, time: .shortened)) · \(event.calendar.title)"; cell.contentConfiguration = c; return cell }
}

extension CalendarEventsViewController: EKEventEditViewDelegate { func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) { controller.dismiss(animated: true) { [weak self] in self?.loadEvents() } } }

@MainActor
private extension UIViewController {
    func presentError(title: String, message: String) { let alert = UIAlertController(title: title, message: message, preferredStyle: .alert); alert.addAction(UIAlertAction(title: "好", style: .default)); present(alert, animated: true) }
}

private extension UILabel {
    static func sectionTitle(_ text: String) -> UILabel { let label = UILabel(); label.text = text; label.font = .preferredFont(forTextStyle: .footnote); label.textColor = .secondaryLabel; return label }
}

private extension Data {
    var base64URLEncodedString: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
}

private extension String {
    var formURLEncoded: String { addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)?.replacingOccurrences(of: "+", with: "%20") ?? self }
}
