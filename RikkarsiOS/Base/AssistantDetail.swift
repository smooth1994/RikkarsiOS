import SnapKit
import UIKit

extension AssistantRecord {
  var requestKey: String { "assistant." + id + "." + providerID }
  var blocked: Set<String> {
    get { Set(disabledTools?.split(separator: ",").map(String.init) ?? []) }
    set { disabledTools = newValue.sorted().joined(separator: ",") }
  }
}

@MainActor
final class AssistantDetail: MaterialPage {
  var record: AssistantRecord
  private let db = AppDatabase.shared

  init(_ assistant: AssistantRecord) {
    record = assistant
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    if let updated = try? db.assistants().first(where: { $0.id == record.id }) { record = updated }
    reload()
  }
  func reload() {
    clear()
    title = "助手设置"
    let provider = ChatPreferences.currentProvider(for: record)
    let logo = UIImageView(image: UI.logo(provider?.model ?? "", size: 56))
    logo.contentMode = .scaleAspectFit
    logo.tintColor = Ink.onSurface
    logo.snp.makeConstraints { $0.width.height.equalTo(56) }
    let heading = UI.stack(
      [
        UI.label(record.name, 21, .medium, lines: 2),
        UI.label(provider?.model ?? "选择模型", 13, color: Ink.onSurfaceVariant, lines: 2),
      ], spacing: 4)
    let header = UI.stack([logo, heading], axis: .horizontal, spacing: 16)
    header.isLayoutMarginsRelativeArrangement = true
    header.layoutMargins = .init(top: 12, left: 10, bottom: 20, right: 10)
    add(header)
    func row(
      _ symbol: String, _ title: String, _ description: String,
      _ action: @escaping (AssistantDetail) -> Void
    ) {
      let button = UI.tile(symbol, title, description, id: "assistant." + title) { [weak self] in
        if let self { action(self) }
      }
      let arrow = UIImageView(image: UI.icon("chevron.right", 13))
      arrow.tintColor = Ink.onSurfaceVariant
      button.configuration?.contentInsets.trailing = 38
      button.addSubview(arrow)
      arrow.snp.makeConstraints {
        $0.trailing.equalToSuperview().inset(16)
        $0.centerY.equalToSuperview()
      }
      add(button)
    }
    row("gearshape", "基础设定", "配置名称、模型和参数") { owner in
      let providers = (try? ChatPreferences.providers()) ?? []
      guard !providers.isEmpty else {
        owner.push(ProviderSettingsViewController())
        return
      }
      let editor = AssistantEditorViewController(assistant: owner.record, providers: providers)
      editor.onSave = { [weak owner] value in
        guard let owner, owner.save(value) else { return }
        owner.navigationController?.popViewController(animated: true)
      }
      owner.push(editor)
    }
    row("text.bubble", "提示词", "系统提示、消息模板与变量") { owner in
      owner.push(AssistantPromptPage(owner))
    }
    row("puzzlepiece.extension", "扩展管理", "管理快捷消息、提示词和技能") { $0.push(ExtensionsPage()) }
    row("brain", "记忆", "管理助手记忆和结构化记忆表") { owner in
      owner.choose(
        "记忆",
        options: [
          (
            "助手记忆",
            {
              guard owner.save(owner.record) else { return }
              let page = MemoryLibraryViewController()
              page.assistantID = owner.record.id
              owner.push(page)
            }
          ),
          ("结构化记忆表", { owner.push(StructuredMemoryTablesViewController()) }),
        ])
    }
    row("chevron.left.forwardslash.chevron.right", "自定义请求", "配置自定义请求头和正文参数") { owner in
      guard provider != nil else {
        owner.push(ProviderSettingsViewController())
        return
      }
      owner.push(AssistantRequestPage(owner.record))
    }
    row("network", "MCP", "为助手配置 MCP 服务器工具") { $0.configureTools(["mcp"]) }
    row("wrench.and.screwdriver", "赋能工具", "管理助手可用的工具与上下文") {
      $0.configureTools(["skills", "memory", "files", "calendar", "mcp", "agents"])
    }
    row("book", "本地工具", "日历和文件工具") { $0.configureTools(["files", "calendar"]) }
    row("person.2", "子代理", "选择可接受委派的助手") { $0.configureTools(["agents"]) }
  }
  @discardableResult
  func save(_ item: AssistantRecord) -> Bool {
    do {
      try db.save(item)
      record = item
      reload()
      return true
    } catch {
      notice("保存失败", error.localizedDescription)
      return false
    }
  }
  func configureTools(_ keys: [String]) {
    let page = AssistantToolsPage()
    page.keys = keys
    page.owner = self
    push(page)
  }
}

@MainActor
private final class AssistantToolsPage: MaterialPage {
  var keys: [String] = []
  weak var owner: AssistantDetail?
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    reload()
  }
  func reload() {
    guard let owner else { return }
    clear()
    let names = [
      "skills": "Agent Skills", "memory": "记忆与记忆表", "files": "工作区文件", "calendar": "日历",
      "mcp": "MCP", "agents": "子代理",
    ]
    title = keys.count == 1 ? names[keys[0]] : "赋能工具"
    func toggle(_ key: String, _ label: String) {
      let active = !owner.record.blocked.contains(key)
      add(
        UI.tile(active ? "checkmark.circle.fill" : "circle", label, active ? "已启用" : "已关闭") {
          [weak self, weak owner] in
          guard let owner else { return }
          var record = owner.record
          if active { record.blocked.insert(key) } else { record.blocked.remove(key) }
          if owner.save(record) { self?.reload() }
        })
    }
    for key in keys { toggle(key, names[key] ?? key) }
    if keys == ["mcp"] {
      section("服务器")
      for server in (try? AppDatabase.shared.mcpServers()) ?? [] where server.enabled {
        toggle("server." + server.id, server.name)
      }
      add(UI.tile("plus", "管理 MCP 服务器") { [weak self] in self?.push(MCPServersViewController()) })
    }
    if keys == ["agents"] {
      section("可委派的助手")
      let agents = ((try? AppDatabase.shared.assistants()) ?? []).filter {
        !$0.isArchived && $0.id != owner.record.id
      }
      for agent in agents { toggle("agent." + agent.id, agent.name) }
      if agents.isEmpty { add(UI.label("暂无其他使用中的助手", 14, color: Ink.onSurfaceVariant)) }
    }
  }
}

@MainActor
private final class AssistantRequestPage: MaterialPage {
  private let assistant: AssistantRecord
  let headers = UITextView()
  let body = UITextView()
  init(_ item: AssistantRecord) {
    assistant = item
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "自定义请求"
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "保存", primaryAction: UIAction { [weak self] _ in self?.save() })
    let previous = try? AppDatabase.shared.requestConfiguration(providerID: assistant.requestKey)
    add(
      UI.label("仅对该助手绑定的提供商生效。同名参数覆盖提供商设置，模型以聊天中选择的为准。", 14, color: Ink.onSurfaceVariant, lines: 0))
    for (label, field, value) in [
      ("请求头", headers, previous?.headersJSON), ("请求正文", body, previous?.bodyJSON),
    ] {
      section(label)
      field.text = value ?? "{}"
      field.autocorrectionType = .no
      field.smartQuotesType = .no
      field.smartDashesType = .no
      field.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
      field.backgroundColor = Ink.surfaceBright
      field.layer.cornerRadius = 14
      field.textContainerInset = .init(top: 12, left: 10, bottom: 12, right: 10)
      field.snp.makeConstraints { $0.height.equalTo(155) }
      add(field)
    }
  }
  private func save() {
    do {
      guard try JSONSerialization.jsonObject(with: Data(headers.text.utf8)) is [String: String],
        try JSONSerialization.jsonObject(with: Data(body.text.utf8)) is JSONObject
      else {
        notice("请输入 JSON 对象", "请求头的键和值均须为字符串。")
        return
      }
      try AppDatabase.shared.save(
        ProviderRequestConfigurationRecord(
          providerID: assistant.requestKey, headersJSON: headers.text, bodyJSON: body.text))
      navigationController?.popViewController(animated: true)
    } catch { notice("保存失败", error.localizedDescription) }
  }
}

@MainActor
private final class AssistantPromptPage: MaterialPage {
  private weak var owner: AssistantDetail?
  private let prompt = UITextView()
  private let template = UITextView()
  init(_ owner: AssistantDetail) {
    self.owner = owner
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "提示词"
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "保存", primaryAction: UIAction { [weak self] _ in self?.save() })
    guard let record = owner?.record else { return }
    func editor(_ name: String, _ view: UITextView, _ text: String, _ height: CGFloat) {
      section(name)
      view.text = text
      view.backgroundColor = Ink.surfaceBright
      view.textColor = Ink.onSurface
      view.font = .systemFont(ofSize: 16)
      view.layer.cornerRadius = 12
      view.textContainerInset = .init(top: 12, left: 12, bottom: 12, right: 12)
      view.autocorrectionType = .no
      view.smartQuotesType = .no
      view.snp.makeConstraints { $0.height.equalTo(height) }
      add(view)
    }
    editor("系统提示词", prompt, record.systemPrompt, 168)
    prompt.accessibilityIdentifier = "assistant.systemPrompt"
    let variables = UI.stack(axis: .horizontal, spacing: 6)
    for key in [
      "char", "user", "model_name", "model_id", "cur_date", "locale", "timezone", "system_version",
      "device_info", "battery_level", "nickname",
    ] {
      let name = "{{" + key + "}}"
      variables.addArrangedSubview(UI.pill(name) { [weak self] in self?.prompt.insertText(name) })
    }
    add(UI.horizontalScroll(variables))
    editor("消息模板", template, record.messageTemplate ?? "{{ message }}", 104)
    template.accessibilityIdentifier = "assistant.messageTemplate"
    add(
      UI.label(
        "模板应用于聊天文本，必须保留 {{ message }}。还可使用 {{ role }}、{{ date }}、{{ time }}。", 13,
        color: Ink.onSurfaceVariant, lines: 0))
    add(
      UI.pill("恢复默认模板", symbol: "arrow.counterclockwise") { [weak self] in
        self?.template.text = "{{ message }}"
      })
  }
  private func save() {
    guard let owner else { return }
    guard template.text.range(of: PromptPattern.message, options: .regularExpression) != nil else {
      notice("请在模板中保留 {{ message }}")
      return
    }
    var record = owner.record
    record.systemPrompt = prompt.text
    record.messageTemplate = template.text
    if owner.save(record) { navigationController?.popViewController(animated: true) }
  }
}
