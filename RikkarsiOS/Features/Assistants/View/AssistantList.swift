import SnapKit
import UIKit

@MainActor
final class AssistantListViewController: UIViewController, UITableViewDataSource,
  UITableViewDelegate
{
  private let tableView = UITableView(frame: .zero, style: .plain)
  private let scope = UI.stack(axis: .horizontal)
  private var archived = false
  private let tagOptions = UI.stack(axis: .horizontal)
  private lazy var tagScroll = UI.horizontalScroll(tagOptions)
  private var selectedTag: String?
  private var memoryCount = [String: Int]()
  private lazy var search = UI.search("搜索助手", target: self, action: #selector(reload))
  private var assistants: [AssistantRecord] = []
  private var suggestions: [AssistantTemplate] = []
  private var providers: [ProviderRecord] = []

  override func viewDidLoad() {
    super.viewDidLoad()
    title = navigationController?.viewControllers.first === self ? "助手" : "助手设置"
    view.backgroundColor = Ink.surfaceContainer
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .add, target: self, action: #selector(addAssistant))
    tableView.separatorStyle = .none
    tableView.backgroundColor = .clear
    tableView.keyboardDismissMode = .onDrag
    tableView.dataSource = self
    tableView.delegate = self
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Assistant")
    let column = UI.stack([search, scope, tagScroll, tableView])
    view.addSubview(column)
    column.snp.makeConstraints {
      $0.top.equalTo(view.safeAreaLayoutGuide).offset(16)
      $0.leading.trailing.equalTo(view.safeAreaLayoutGuide).inset(16)
      $0.bottom.equalTo(view.safeAreaLayoutGuide)
    }
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    reload()
  }

  @objc private func reload() {
    scope.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for (index, title) in ["使用中", "已归档"].enumerated() {
      let active = archived == (index == 1)
      scope.addArrangedSubview(
        UI.pill(title, symbol: active ? "checkmark" : nil, selected: active) { [weak self] in
          self?.archived = index == 1
          self?.reload()
        })
    }
    scope.addArrangedSubview(UIView())
    let query = search.text ?? ""
    let db = AppDatabase.shared
    providers = (try? ChatPreferences.providers()) ?? []
    var list = (try? db.assistants()) ?? []
    if !list.contains(where: { $0.id == "default-assistant" }) {
      list.insert(
        AssistantRecord(
          id: "default-assistant", name: "默认助手",
          providerID: ChatPreferences.currentProvider()?.id ?? "", systemPrompt: "",
          temperature: nil, topP: nil, contextMessageLimit: 0, isArchived: false), at: 0)
    }
    let visible = list.filter { $0.isArchived == archived }
    let tags = Set(visible.flatMap(\.tags)).sorted()
    if let selectedTag, !tags.contains(selectedTag) { self.selectedTag = nil }
    tagScroll.isHidden = tags.isEmpty
    tagOptions.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for tag in [""] + tags {
      let active = tag == (selectedTag ?? "")
      tagOptions.addArrangedSubview(
        UI.pill(tag.isEmpty ? "全部" : tag, selected: active) { [weak self] in
          self?.selectedTag = tag.isEmpty ? nil : tag
          self?.reload()
        })
    }
    memoryCount = Dictionary(
      grouping: ((try? db.memories(includeArchived: false)) ?? []).filter {
        $0.scope == "assistant"
      }, by: \.scopeID
    ).mapValues(\.count)
    assistants = visible.filter { item in
      let matches =
        query.isEmpty
        || ([item.name, item.systemPrompt] + item.tags).joined(separator: " ")
          .localizedCaseInsensitiveContains(query)
      return matches && (selectedTag.map { item.tags.contains($0) } ?? true)
    }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    suggestions = archived || selectedTag != nil ? [] : AssistantTemplate.catalog.filter {
      !visible.map(\.name).contains($0.name) && (query.isEmpty || ($0.name + $0.detail).localizedCaseInsensitiveContains(query))
    }
    tableView.backgroundView = assistants.isEmpty && suggestions.isEmpty ? UI.emptyState("person.2", "没有匹配的助手") : nil
    tableView.reloadData()
  }

  @objc private func addAssistant() { edit(nil) }
  func numberOfSections(in tableView: UITableView) -> Int { suggestions.isEmpty ? 1 : 2 }

  func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
    section == 1 ? "从模板创建" : nil
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    section == 0 ? assistants.count : suggestions.count
  }

  private func templateCell(_ indexPath: IndexPath) -> UITableViewCell {
    let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
    let template = suggestions[indexPath.row]
    let tints = [Ink.primary, UIColor.systemTeal, .systemOrange, .systemPurple, .systemPink]
    let icon = UI.symbolPlate(template.symbol, tint: tints[indexPath.row % tints.count], side: 38)
    let info = UI.stack([UI.label(template.name, 16, .medium),
                         UI.label(template.detail, 13, color: Ink.onSurfaceVariant, lines: 2)], spacing: 4)
    let add = UIImageView(image: UI.icon("plus", 17))
    add.tintColor = Ink.primary
    add.setContentHuggingPriority(.required, for: .horizontal)
    let row = UI.stack([icon, info, add], axis: .horizontal, spacing: 12)
    cell.contentView.addSubview(row)
    row.snp.makeConstraints {
      $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 20))
    }
    cell.accessibilityIdentifier = "assistant.template." + template.name
    cell.backgroundConfiguration = UI.listCard()
    return cell
  }
  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    if indexPath.section == 1 { return templateCell(indexPath) }
    let cell = tableView.dequeueReusableCell(withIdentifier: "Assistant", for: indexPath)
    let item = assistants[indexPath.row]
    cell.accessibilityIdentifier = "assistantCard." + item.id
    cell.contentView.subviews.forEach { $0.removeFromSuperview() }
    let name = UI.label(item.name, 16, .semibold)
    name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let info = UI.stack([name], spacing: 5)
    let linkedProvider = providers.first { $0.id == item.providerID }
    let model = linkedProvider.map { item.preferredModel ?? $0.model }
    let caption = UI.label(model ?? "尚未连接模型", 13, color: Ink.onSurfaceVariant)
    caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    info.addArrangedSubview(caption)
    let badges = UI.stack(axis: .horizontal, spacing: 6)
    if !item.blocked.contains("memory"), memoryCount[item.id, default: 0] > 0 {
      badges.addArrangedSubview(UI.badge("记忆 \(memoryCount[item.id] ?? 0)", color: .systemGreen))
    }
    for tag in item.tags.prefix(2) { badges.addArrangedSubview(UI.badge(tag, color: Ink.primary)) }
    if item.tags.count > 2 {
      badges.addArrangedSubview(UI.label("+\(item.tags.count-2)", 12, color: Ink.onSurfaceVariant))
    }
    if !badges.arrangedSubviews.isEmpty {
      badges.addArrangedSubview(UIView())
      info.addArrangedSubview(badges)
    }
    let menu = UI.button("ellipsis", "助手操作", side: 40) {}
    menu.tintColor = Ink.onSurfaceVariant
    menu.showsMenuAsPrimaryAction = true
    var actions = [
      UIAction(title: "复制助手", image: UI.icon("doc.on.doc")) { [weak self] _ in
        var copy = item
        copy.id = UUID().uuidString
        copy.name += " 副本"
        copy.isArchived = false
        self?.edit(copy)
      },
      UIAction(title: "记忆", image: UI.icon("brain")) { [weak self] _ in
        let page = MemoryLibraryViewController()
        page.assistantID = item.id
        self?.push(page)
      },
    ]
    if item.id != "default-assistant" {
      actions.append(
        UIAction(title: item.isArchived ? "恢复" : "归档", image: UI.icon("archivebox")) {
          [weak self] _ in self?.toggleArchive(item)
        })
      actions.append(
        UIAction(title: "删除", image: UI.icon("trash"), attributes: .destructive) { [weak self] _ in
          self?.remove(item)
        })
    }
    menu.menu = UIMenu(children: actions)
    let start = UI.button("bubble.left.fill", "与" + item.name + "对话",
                          id: "assistant.start." + item.id, side: 40, size: 17) { [weak self] in
      self?.activeChat?.startNew(assistant: item)
    }
    start.tintColor = Ink.primary
    start.backgroundColor = Ink.primaryContainer
    start.layer.cornerRadius = 20
    start.isHidden = item.isArchived
    let card = UI.stack(
      [UI.avatar(item.name, side: 44), info, start, menu], axis: .horizontal, spacing: 8)
    cell.contentView.addSubview(card)
    card.snp.makeConstraints {
      $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 20, left: 16, bottom: 20, right: 12))
    }
    cell.backgroundConfiguration = UI.listCard()
    return cell
  }
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    if indexPath.section == 1 {
      let template = suggestions[indexPath.row]
      guard let provider = providers.first else {
        choose(template.name, options: [("配置提供商", { [weak self] in self?.push(ProviderSettingsViewController()) })],
               message: template.prompt + "\n\n添加提供商后，即可使用这个模板。")
        return
      }
      edit(template.makeAssistant(providerID: provider.id), fromTemplate: true)
    } else {
      push(AssistantDetail(assistants[indexPath.row]))
    }
  }
  func tableView(
    _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    guard indexPath.section == 0 else { return nil }
    let item = assistants[indexPath.row]
    if item.id == "default-assistant" { return nil }
    let archive = UIContextualAction(style: .normal, title: item.isArchived ? "恢复" : "归档") {
      [weak self] _, _, done in
      done(true)
      self?.toggleArchive(item)
    }
    archive.backgroundColor = .systemOrange
    let delete = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in
      done(true)
      self?.remove(item)
    }
    return UISwipeActionsConfiguration(actions: [delete, archive])
  }
  private func toggleArchive(_ item: AssistantRecord) {
    var updated = item
    updated.isArchived.toggle()
    do {
      try AppDatabase.shared.save(updated)
      reload()
    } catch { showError(error.localizedDescription) }
  }
  private func remove(_ item: AssistantRecord) {
    confirm("删除助手？", detail: item.name, button: "删除") { [weak self] in
      do {
        guard try !AppDatabase.shared.assistantIsInUse(id: item.id) else {
          self?.showError("仍有会话关联此助手。请先在聊天历史和回收站中检查相关会话。")
          return
        }
        try AppDatabase.shared.deleteAssistant(id: item.id)
        self?.reload()
      } catch { self?.showError(error.localizedDescription) }
    }
  }

  private func edit(_ existing: AssistantRecord?, fromTemplate: Bool = false) {
    guard !providers.isEmpty else {
      push(ProviderSettingsViewController())
      return
    }
    let editor = AssistantEditorViewController(assistant: existing, providers: providers)
    if fromTemplate { editor.navigationItem.title = "从模板创建" }
    editor.onSave = { [weak self] record in
      do {
        try AppDatabase.shared.save(record)
        if record.id == "default-assistant" {
          UserDefaults.standard.set(record.id, forKey: "chat.assistant")
        }
        if fromTemplate { self?.search.text = "" }
        self?.reload()
        self?.navigationController?.popViewController(animated: true)
      } catch { self?.showError(error.localizedDescription) }
    }
    navigationController?.pushViewController(editor, animated: true)
  }
  private func showError(_ message: String) {
    let a = UIAlertController(title: "助手操作失败", message: message, preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "好", style: .default))
    present(a, animated: true)
  }
}

@MainActor
final class AssistantEditorViewController: UIViewController {
  var onSave: ((AssistantRecord) -> Void)?
  private let existing: AssistantRecord?
  private let providers: [ProviderRecord]
  private var providerIndex = 0
  private var chosenModel: String?
  private let name = UITextField()
  private let prompt = UITextView()
  private func samplingControl(_ field: UITextField, maximum: Float) -> UIView {
    let slider = UISlider()
    slider.maximumValue = maximum
    slider.accessibilityLabel = maximum == 2 ? "创造性" : "核采样"
    let reset = UIButton(type: .system)
    reset.setTitle("恢复默认", for: .normal)
    field.placeholder = "默认"
    field.textAlignment = .center
    field.snp.makeConstraints { $0.width.equalTo(76) }
    let refresh = { [weak field, weak slider, weak reset] in
      let value = Float((field?.text ?? "").replacingOccurrences(of: ",", with: "."))
      slider?.value = value ?? maximum / 2
      slider?.accessibilityValue = field?.text?.isEmpty == false ? field?.text : "默认"
      slider?.alpha = value == nil ? 0.55 : 1
      reset?.isEnabled = field?.text?.isEmpty == false
    }
    slider.addAction(UIAction { [weak field, weak slider] _ in
      guard let slider else { return }
      field?.text = String(format: "%.2f", slider.value)
      refresh()
    }, for: .valueChanged)
    field.addAction(UIAction { _ in refresh() }, for: .editingChanged)
    reset.addAction(UIAction { [weak field] _ in field?.text = ""; refresh() }, for: .touchUpInside)
    refresh()
    let row = UIStackView(arrangedSubviews: [slider, field, reset])
    row.alignment = .center
    row.spacing = 10
    return row
  }

  private let temperature = UITextField()
  private let topP = UITextField()
  private let contextLimit = UITextField()
  private let stream = UISwitch()
  private let webSearch = UISwitch()
  private let autoCompress = UISwitch()
  private let threshold = UITextField()
  private let keep = UITextField()
  private let target = UITextField()
  private let maxTokens = UITextField()
  private let tags = UITextField()
  private let providerButton = UIButton(type: .system)

  init(assistant: AssistantRecord?, providers: [ProviderRecord]) {
    existing = assistant
    self.providers = providers
    chosenModel = assistant?.preferredModel
    providerIndex = max(0, providers.firstIndex { $0.id == assistant?.providerID } ?? 0)
    super.init(nibName: nil, bundle: nil)
    name.text = assistant?.name
    tags.text = assistant?.tagNames
    maxTokens.text = assistant?.maxTokens.map(String.init)
    stream.isOn = assistant?.streamOutput ?? true
    autoCompress.isOn = assistant?.autoCompress ?? false
    threshold.text = String(assistant?.compressionThreshold ?? 8000)
    keep.text = String(assistant?.compressionKeep ?? 32)
    target.text = String(assistant?.compressionTarget ?? 2000)
    webSearch.isOn = assistant?.webSearch ?? ChatPreferences.flag("chat.search")
    prompt.text = assistant?.systemPrompt ?? ""
    temperature.text = assistant?.temperature.map { String($0) } ?? ""
    topP.text = assistant?.topP.map { String($0) } ?? ""
    contextLimit.text = assistant.map { String($0.contextMessageLimit) } ?? "0"
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override func viewDidLoad() {
    super.viewDidLoad()
    title = existing == nil ? "新建助手" : "基础设定"
    view.backgroundColor = Ink.surfaceContainer
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "保存", style: .plain, target: self, action: #selector(save))
    providerButton.contentHorizontalAlignment = .left
    providerButton.addTarget(self, action: #selector(chooseProvider), for: .touchUpInside)
    updateProviderTitle()
    name.placeholder = "助手名称"
    name.borderStyle = .roundedRect
    name.clearButtonMode = .whileEditing
    [temperature, topP, contextLimit].forEach {
      $0.borderStyle = .roundedRect
      $0.keyboardType = .decimalPad
    }
    temperature.placeholder = "温度（留空使用提供商默认值）"
    topP.placeholder = "Top-p（可选）"
    contextLimit.placeholder = "上下文消息上限，0 表示不限制"
    contextLimit.keyboardType = .numberPad
    prompt.font = .preferredFont(forTextStyle: .body)
    prompt.backgroundColor = Ink.surfaceBright
    prompt.layer.cornerRadius = 10
    tags.placeholder = "标签，用逗号分隔"
    tags.borderStyle = .roundedRect
    maxTokens.borderStyle = .roundedRect
    maxTokens.keyboardType = .numberPad
    maxTokens.placeholder = "留空使用提供商默认值"
    autoCompress.onTintColor = Ink.primary
    let autoRow = UI.stack([UI.label("自动压缩上下文"), autoCompress], axis: .horizontal)
    let parameters = UI.stack([
      label("触发阈值（预估 Token 数）"), threshold, label("摘要目标 Token 数"), target,
      label("保留最近消息数（至少保留当前提问）"), keep,
      UI.label("达到阈值时会额外调用压缩模型，长对话可能分段请求。", 13, color: Ink.onSurfaceVariant, lines: 0),
    ])
    for field in [threshold, keep, target] {
      field.borderStyle = .roundedRect
      field.keyboardType = .numberPad
    }
    parameters.isHidden = !autoCompress.isOn
    autoCompress.addAction(
      UIAction { [weak self, weak parameters] _ in
        parameters?.isHidden = self?.autoCompress.isOn != true
      }, for: .valueChanged)
    stream.onTintColor = Ink.primary
    webSearch.onTintColor = Ink.primary
    webSearch.accessibilityIdentifier = "assistant.search"
    stream.accessibilityIdentifier = "assistant.streaming"
    maxTokens.accessibilityIdentifier = "assistant.maxTokens"
    tags.accessibilityIdentifier = "assistant.tags"
    let switchRow = UI.stack([UI.label("流式输出"), stream], axis: .horizontal)
    let searchRow = UI.stack([UI.label("联网搜索"), webSearch], axis: .horizontal)
    let stack = UIStackView(arrangedSubviews: [
      label("名称"), name, label("标签"), tags, label("提供商和模型"), providerButton, searchRow,
      label("系统提示词"), prompt,
      label("创造性 · Temperature（0–2）"), samplingControl(temperature, maximum: 2),
      label("核采样 · Top P（0–1）"), samplingControl(topP, maximum: 1),
      switchRow, label("最大输出长度（Token）"), maxTokens, label("上下文消息上限"),
      contextLimit, autoRow, parameters,
    ])
    stack.axis = .vertical
    stack.spacing = 10
    let scroll = UIScrollView()
    view.addSubview(scroll)
    scroll.addSubview(stack)
    scroll.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
    stack.snp.makeConstraints {
      $0.edges.equalTo(scroll.contentLayoutGuide).inset(18)
      $0.width.equalTo(scroll.frameLayoutGuide).offset(-36)
    }
    [name, tags, providerButton, temperature, topP, maxTokens, contextLimit].forEach {
      $0.snp.makeConstraints { $0.height.greaterThanOrEqualTo(44) }
    }
    prompt.snp.makeConstraints { $0.height.equalTo(160) }
  }
  private func label(_ text: String) -> UILabel {
    let l = UILabel()
    l.text = text
    l.font = .preferredFont(forTextStyle: .footnote)
    l.textColor = .secondaryLabel
    return l
  }
  private func updateProviderTitle() {
    let p = providers[providerIndex]
    providerButton.titleLabel?.numberOfLines = 2
    providerButton.setTitle("\(p.name)\n\(chosenModel ?? p.model)  ▾", for: .normal)
  }
  @objc private func chooseProvider() {
    var current = providers[providerIndex]
    current.model = chosenModel ?? current.model
    let picker = ModelPicker(current: current) { [weak self] selected in
      guard let self, let i = self.providers.firstIndex(where: { $0.id == selected.id }) else {
        return
      }
      self.providerIndex = i
      self.chosenModel = selected.model
      self.updateProviderTitle()
    }
    picker.configure = { [weak self] in self?.push(ProviderSettingsViewController()) }
    present(picker, animated: true)
  }
  @objc private func save() {
    let cleanName = (name.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    func sample(_ field: UITextField) -> Double? {
      let text = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      return text.isEmpty ? nil : (Double(text.replacingOccurrences(of: ",", with: ".")) ?? .nan)
    }
    let temp = sample(temperature)
    let p = sample(topP)
    let limit = Int(contextLimit.text ?? "0") ?? -1
    guard !cleanName.isEmpty, limit >= 0, temp == nil || (0...2).contains(temp!),
      p == nil || (0...1).contains(p!)
    else {
      let a = UIAlertController(
        title: "请检查设置", message: "名称必填，上下文上限应为非负整数，温度范围为 0–2，Top-p 范围为 0–1。", preferredStyle: .alert
      )
      a.addAction(UIAlertAction(title: "好", style: .default))
      present(a, animated: true)
      return
    }
    let tokenText = (maxTokens.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let limitTokens = Int(tokenText)
    guard tokenText.isEmpty || (limitTokens ?? 0) > 0 else {
      notice("最大 Token 数需要填写正整数或留空")
      return
    }
    let thresholdValue = Int(threshold.text ?? "") ?? -1
    let targetValue = Int(target.text ?? "") ?? -1
    let keepValue = Int(keep.text ?? "") ?? -1
    if autoCompress.isOn
      && (thresholdValue <= targetValue || thresholdValue > Int32.max || targetValue < 1
        || keepValue < 0)
    {
      notice("请检查自动压缩设置", "触发阈值必须大于摘要目标，目标值应为正整数，保留消息数不能为负。")
      return
    }
    let selected = providers[providerIndex]
    onSave?(
      AssistantRecord(
        id: existing?.id ?? UUID().uuidString, name: cleanName, providerID: selected.id,
        systemPrompt: prompt.text.trimmingCharacters(in: .whitespacesAndNewlines),
        temperature: temp, topP: p, contextMessageLimit: limit,
        isArchived: existing?.isArchived ?? false, preferredModel: chosenModel,
        disabledTools: existing?.disabledTools, streamOutput: stream.isOn, maxTokens: limitTokens,
        tagNames: tags.text, webSearch: webSearch.isOn, messageTemplate: existing?.messageTemplate,
        autoCompress: autoCompress.isOn, compressionThreshold: thresholdValue,
        compressionKeep: keepValue, compressionTarget: targetValue))
  }
}
