import SnapKit
import UIKit

@MainActor
final class ModelPicker: UIViewController, UITableViewDelegate, UITableViewDataSource {
  let current: ProviderRecord
  let select: (ProviderRecord) -> Void
  var configure: (() -> Void)?
  var filterID: String?
  private var groups: [(String, [ProviderRecord])] = []
  private var tag: String?
  private let scope = UISegmentedControl(items: ["全部", "聊天", "图片生成"])
  private var collapsed: Set<String> = []
  private let list = UITableView(frame: .zero, style: .plain)
  private lazy var field = UI.search("模型或提供商", target: self, action: #selector(reload))
  private let tags = UI.stack(axis: .horizontal)
  init(current: ProviderRecord, select: @escaping (ProviderRecord) -> Void) {
    self.current = current
    self.select = select
    super.init(nibName: nil, bundle: nil)
    if #available(iOS 16.0, *) {
      sheetPresentationController?.detents = [.custom { $0.maximumDetentValue * 0.75 }, .large()]
    } else {
      sheetPresentationController?.detents = [.medium(), .large()]
    }
    sheetPresentationController?.prefersGrabberVisible = true
    sheetPresentationController?.preferredCornerRadius = 28
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Ink.surfaceContainer
    view.tintColor = Ink.primary
    list.backgroundColor = .clear
    list.separatorStyle = .none
    list.delegate = self
    list.dataSource = self
    list.keyboardDismissMode = .onDrag
    list.register(UITableViewCell.self, forCellReuseIdentifier: "model")
    let settings = UI.button("slider.horizontal.3", "配置提供商", id: "models.settings") { [weak self] in
      guard let self else { return }
      self.dismiss(animated: true, completion: self.configure)
    }
    let header = UI.stack([field, settings], axis: .horizontal)
    let labels = UI.horizontalScroll(tags)
    UI.styleSegments(scope)
    scope.accessibilityIdentifier = "models.scope"
    scope.selectedSegmentIndex = 0
    scope.addAction(UIAction { [weak self] _ in self?.reload() }, for: .valueChanged)
    let hint = UI.label("长按模型可指定生图接口", 12, color: Ink.onSurfaceVariant)
    hint.textAlignment = .center
    let column = UI.stack([header, scope, labels, list, hint])
    view.addSubview(column)
    column.snp.makeConstraints {
      $0.top.equalTo(view.safeAreaLayoutGuide).offset(24)
      $0.leading.trailing.equalTo(view.safeAreaLayoutGuide).inset(12)
      $0.bottom.equalTo(view.keyboardLayoutGuide.snp.top)
    }
    let all = (try? ChatPreferences.providers()) ?? []
    let names = Set(all.flatMap { ChatPreferences.strings("providerTags." + $0.id) }).sorted()
    labels.isHidden = names.isEmpty
    for name in ["全部"] + names {
      tags.addArrangedSubview(
        UI.pill(name) { [weak self] in
          self?.tag = name == "全部" ? nil : name
          self?.reload()
        })
    }
    reload()
  }
  @objc private func reload() {
    let query = field.text ?? ""
    groups = []
    var favorites: [ProviderRecord] = []
    for p in (try? ChatPreferences.providers()) ?? [] {
      if let filterID, filterID != p.id { continue }
      if let tag, !ChatPreferences.strings("providerTags." + p.id).contains(tag) { continue }
      let rows = ChatPreferences.models(p).compactMap { id -> ProviderRecord? in
        var item = p
        item.model = id
        if scope.selectedSegmentIndex == 1 && item.isImageModel { return nil }
        if scope.selectedSegmentIndex == 2 && !item.isImageModel { return nil }
        guard
          query.isEmpty
            || (p.name + " " + id + " " + ModelCapabilities.load(item).displayName)
              .localizedCaseInsensitiveContains(query)
        else { return nil }
        return item
      }
      if rows.isEmpty { continue }
      groups.append((p.name, rows))
      favorites += rows.filter {
        ChatPreferences.strings("favoriteModels." + p.id).contains($0.model)
      }
    }
    if !favorites.isEmpty { groups.insert(("收藏", favorites), at: 0) }
    list.backgroundView = nil
    if groups.isEmpty {
      let button = UIButton(type: .system)
      button.setTitle(query.isEmpty ? "暂无可用模型 · 配置提供商" : "未找到模型", for: .normal)
      button.addAction(
        UIAction { [weak self] _ in
          guard let self else { return }
          self.dismiss(animated: true, completion: self.configure)
        }, for: .touchUpInside)
      list.backgroundView = button
    }
    list.reloadData()
  }
  func numberOfSections(in tableView: UITableView) -> Int { groups.count }
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    collapsed.contains(groups[section].0) ? 0 : groups[section].1.count
  }
  func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat { 40 }
  func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
    let (name, rows) = groups[section]
    let header = UIButton(type: .system)
    header.contentHorizontalAlignment = .left
    header.backgroundColor = Ink.surfaceContainer
    header.setTitle(
      "  \(collapsed.contains(name) ? "›" : "⌄")   \(name) (\(rows.count))", for: .normal)
    header.addAction(
      UIAction { [weak self] _ in
        guard let self else { return }
        if !self.collapsed.insert(name).inserted { self.collapsed.remove(name) }
        self.list.reloadData()
      }, for: .touchUpInside)
    return header
  }
  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let p = groups[indexPath.section].1[indexPath.row]
    let cell = tableView.dequeueReusableCell(withIdentifier: "model", for: indexPath)
    cell.contentView.subviews.forEach { $0.removeFromSuperview() }
    cell.selectionStyle = .none
    cell.backgroundColor = .clear
    let selected = current.id == p.id && current.model == p.model
    let options = ModelCapabilities.load(p)
    let logo = UIImageView(image: UI.logo(p.model, size: 32))
    logo.tintColor = Ink.onSurface
    logo.contentMode = .scaleAspectFit
    logo.snp.makeConstraints { $0.width.height.equalTo(32) }
    let holder = UIView()
    holder.backgroundColor = Ink.surfaceContainerHigh
    holder.layer.cornerRadius = 8
    holder.addSubview(logo)
    logo.snp.makeConstraints { $0.edges.equalToSuperview().inset(4) }
    let name = UI.label(options.displayName, 15, .medium, lines: 1)
    name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let badges = p.isImageModel
      ? UI.stack([UI.badge("生图", color: Ink.primary), UI.label(p.imageAPI.title, 12, color: Ink.onSurfaceVariant), UIView()], axis: .horizontal)
      : options.badges()
    let labels = UI.stack([name, badges], spacing: 3)
    labels.setContentHuggingPriority(.defaultLow, for: .horizontal)
    let key = "favoriteModels." + p.id
    let saved = ChatPreferences.strings(key).contains(p.model)
    let heart = UI.button(saved ? "heart.fill" : "heart", saved ? "取消收藏" : "添加收藏", side: 36) {
      [weak self] in
      ChatPreferences.toggle(key, p.model)
      self?.reload()
    }
    heart.tintColor = saved ? .systemRed : Ink.onSurface
    let card = UI.stack([holder, labels, heart], axis: .horizontal, spacing: 12)
    card.isLayoutMarginsRelativeArrangement = true
    card.layoutMargins = .init(top: 12, left: 16, bottom: 12, right: 8)
    card.backgroundColor = selected ? Ink.primaryContainer : Ink.surfaceBright
    card.layer.cornerRadius = 14
    cell.contentView.addSubview(card)
    card.snp.makeConstraints {
      $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 3, left: 0, bottom: 3, right: 0))
    }
    cell.accessibilityIdentifier = "model." + p.model
    return cell
  }
  func tableView(
    _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
  ) -> UIContextMenuConfiguration? {
    let item = groups[indexPath.section].1[indexPath.row]
    let options = ModelCapabilities.load(item)
    return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
      @MainActor func toggle(_ name: String, _ path: WritableKeyPath<ModelCapabilities, Bool>)
        -> UIAction
      {
        UIAction(title: name, state: options[keyPath: path] ? .on : .off) { _ in
          var updated = options
          updated[keyPath: path].toggle()
          updated.save(item)
          Task { @MainActor in self?.reload() }
        }
      }
      var routes: [UIMenuElement] = []
      if item.api != .claude {
        routes.append(ImageAPI.menu(selected: item.routeOverride) { [weak self] route in
          item.setImageRoute(route)
          self?.reload()
        })
      }
      return UIMenu(
        title: item.model,
        children: routes + [
          UIAction(title: "显示名称", image: UI.icon("pencil")) { _ in
            self?.ask("模型显示名称", value: options.displayName) { text in
              var updated = options
              updated.displayName = text.isEmpty ? item.model : text
              updated.save(item)
              self?.reload()
            }
          },
          toggle("工具调用", \.tools), toggle("图像输入", \.vision), toggle("推理", \.reasoning),
          UIAction(title: "配置提供商", image: UI.icon("gearshape")) { _ in
            guard let self else { return }
            self.dismiss(animated: true, completion: self.configure)
          },
        ])
    }
  }
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    let selected = groups[indexPath.section].1[indexPath.row]
    dismiss(animated: true) { self.select(selected) }
  }
}
