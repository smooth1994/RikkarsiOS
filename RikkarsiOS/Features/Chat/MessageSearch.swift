import SnapKit
import UIKit

nonisolated struct SearchRecord: Sendable {
  enum Role: String, CaseIterable {
    case title = "会话标题"
    case user = "我的消息"
    case assistant = "助手回复"
    case other = "其他消息"

    init(_ value: String) {
      self = value == "user" ? .user : value == "assistant" ? .assistant : .other
    }
  }

  let thread: ConversationRecord
  let assistantID: String?
  let messageID: String?
  let text: String
  let time: Double
  let role: Role
  var favorite = false

  static func body(_ raw: String) -> String {
    guard raw.first(where: { !$0.isWhitespace }) == "{" else { return raw }
    return StoredChatPayload.decode(raw)?.displayText
      ?? StoredToolResultPayload.decode(raw)?.displayText
      ?? StoredAgentToolCallsPayload.decode(raw)?.displayText ?? raw
  }

  struct Hit: Sendable {
    let item: SearchRecord
    let excerpt: String
    let score: Int
  }

  static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

  func hit(_ query: String) -> Hit? {
    guard !query.isEmpty, let range = text.range(of: query, options: Self.options) else { return nil }
    let start = text.index(range.lowerBound, offsetBy: -32, limitedBy: text.startIndex) ?? text.startIndex
    let end = text.index(range.upperBound, offsetBy: 85, limitedBy: text.endIndex) ?? text.endIndex
    let excerpt = (start == text.startIndex ? "" : "…") + text[start..<end] + (end == text.endIndex ? "" : "…")
    let exact = range.lowerBound == text.startIndex && range.upperBound == text.endIndex
    let score = exact ? 4 : role == .title ? 3 : range.lowerBound == text.startIndex ? 2 : 1
    return Hit(item: self, excerpt: String(excerpt), score: score)
  }
}

nonisolated struct MessageQuery: Sendable {
  enum Order: String, CaseIterable {
    case relevance = "相关性"
    case latest = "最新优先"
    case oldest = "最旧优先"
  }
  enum Scope: Equatable, Sendable {
    case all, assistant(String?), conversation(String)
  }
  var text = ""
  var scope = Scope.all
  var role: SearchRecord.Role?
  var favoritesOnly = false
  var order = Order.relevance

  @concurrent func results(in records: [SearchRecord]) async throws -> [SearchRecord.Hit] {
    let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty else { return [] }
    var hits: [SearchRecord.Hit] = []
    for item in records {
      try Task.checkCancellation()
      if favoritesOnly && !item.favorite { continue }
      if let role, role != item.role { continue }
      switch scope {
      case .all: break
      case .assistant(let id):
        guard (item.assistantID ?? "default-assistant") == (id ?? "default-assistant") else { continue }
      case .conversation(let id):
        guard item.thread.id == id else { continue }
      }
      if let hit = item.hit(term) { hits.append(hit) }
    }
    return hits.sorted {
      if order == .relevance && $0.score != $1.score { return $0.score > $1.score }
      return order == .oldest ? $0.item.time < $1.item.time : $0.item.time > $1.item.time
    }
  }
}

@MainActor
final class GlobalSearchViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
  private lazy var search = UI.search("搜索标题和消息…", target: self, action: #selector(filter))
  private let list = UITableView(frame: .zero, style: .plain)
  private let scopes = UISegmentedControl(items: ["所有助手", "当前助手", "当前会话"])
  private let filters = UI.stack(axis: .horizontal, spacing: 8)
  private let status = UI.label("", 15, color: Ink.onSurfaceVariant, lines: 0)
  private let count = UI.label("", 13, color: Ink.onSurfaceVariant)
  private var query = MessageQuery()
  private var records: [SearchRecord] = []
  private var results: [SearchRecord.Hit] = []
  private var indexing: Task<Void, Never>?
  private var matching: Task<Void, Never>?
  private var root: ChatViewController? {
    (navigationController?.viewControllers.first as? ChatViewController)
  }

  deinit {
    indexing?.cancel()
    matching?.cancel()
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = "搜索消息"
    navigationItem.rightBarButtonItems = [
      UIBarButtonItem(image: UI.icon("arrow.up.arrow.down"), primaryAction: UIAction { [weak self] _ in
        self?.choose("排序", options: MessageQuery.Order.allCases.map { item in
          (item.rawValue, { self?.query.order = item; self?.filter() })
        })
      }),
      UIBarButtonItem(image: UI.icon("arrow.clockwise"),
        primaryAction: UIAction { [weak self] _ in self?.rebuild() }),
    ]
    navigationItem.rightBarButtonItems?.first?.accessibilityLabel = "排序"
    navigationItem.rightBarButtonItems?.last?.accessibilityLabel = "重建索引"
    search.accessibilityIdentifier = "search.query"
    scopes.selectedSegmentTintColor = Ink.primaryContainer
    scopes.selectedSegmentIndex = 0
    scopes.setEnabled(root?.isPersisted == true, forSegmentAt: 2)
    scopes.addTarget(self, action: #selector(filter), for: .valueChanged)
    list.backgroundColor = .clear
    list.keyboardDismissMode = .onDrag
    list.separatorStyle = .none
    list.dataSource = self
    list.delegate = self
    list.register(UITableViewCell.self, forCellReuseIdentifier: "result")
    status.textAlignment = .center
    list.backgroundView = status
    let stack = UI.stack([search, scopes, filters, list], spacing: 10)
    view.addSubview(stack)
    stack.snp.makeConstraints {
      $0.leading.trailing.equalTo(view.safeAreaLayoutGuide).inset(16)
      $0.top.equalTo(view.safeAreaLayoutGuide).offset(10)
      $0.bottom.equalTo(view.keyboardLayoutGuide.snp.top)
    }
    chips()
    rebuild()
  }

  private func chips() {
    filters.arrangedSubviews.forEach { $0.removeFromSuperview() }
    let role = UI.pill(query.role?.rawValue ?? "全部类型", symbol: "chevron.down", selected: query.role != nil) {}
    role.accessibilityIdentifier = "search.role"
    role.showsMenuAsPrimaryAction = true
    let choices: [SearchRecord.Role?] = [nil] + SearchRecord.Role.allCases
    role.menu = UIMenu(children: choices.map { option in
      UIAction(title: option?.rawValue ?? "全部类型", state: query.role == option ? .on : .off) {
        [weak self] _ in
        self?.query.role = option
        if option == .title { self?.query.favoritesOnly = false }
        self?.chips()
        self?.filter()
      }
    })
    let favorite = UI.pill("仅收藏", symbol: query.favoritesOnly ? "heart.fill" : "heart",
                           selected: query.favoritesOnly) { [weak self] in
      self?.query.favoritesOnly.toggle()
      if self?.query.role == .title { self?.query.role = nil }
      self?.chips()
      self?.filter()
    }
    favorite.accessibilityIdentifier = "search.favorite"
    if query.favoritesOnly { favorite.accessibilityTraits.insert(.selected) }
    [role, favorite, UIView(), count].forEach(filters.addArrangedSubview)
  }

  private func rebuild() {
    indexing?.cancel()
    matching?.cancel()
    records.removeAll()
    display([], empty: "正在整理本机消息…")
    indexing = Task { [weak self] in
      do {
        let records = try await AppDatabase.shared.searchRecords()
        guard !Task.isCancelled else { return }
        self?.records = records
        self?.indexing = nil
        self?.filter()
      } catch {
        guard !Task.isCancelled else { return }
        self?.indexing = nil
        self?.display([], empty: "读取失败，请轻点右上角刷新")
      }
    }
  }

  @objc private func filter() {
    guard indexing == nil else { return }
    matching?.cancel()
    query.text = (search.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    switch scopes.selectedSegmentIndex {
    case 1: query.scope = .assistant(root?.assistant?.id)
    case 2: query.scope = .conversation(root?.conversation.id ?? "")
    default: query.scope = .all
    }
    guard !query.text.isEmpty else { display([], empty: "输入关键词以查找消息"); return }
    display([], empty: "正在搜索…")
    matching = Task { [weak self, records, query] in
      try? await Task.sleep(nanoseconds: 150_000_000)
      guard !Task.isCancelled, let hits = try? await query.results(in: records), !Task.isCancelled else { return }
      self?.display(hits, empty: "没有匹配的内容\n试试其他关键词或放宽筛选条件")
    }
  }

  private func display(_ hits: [SearchRecord.Hit], empty: String) {
    results = hits
    status.text = empty
    status.isHidden = !hits.isEmpty
    count.text = hits.isEmpty ? "" : "\(hits.count) 条"
    list.reloadData()
    list.setContentOffset(.zero, animated: false)
  }

  private func highlighted(_ text: String) -> NSAttributedString {
    let value = NSMutableAttributedString(string: text)
    var start = text.startIndex
    while start < text.endIndex,
      let match = text.range(of: query.text, options: SearchRecord.options, range: start..<text.endIndex),
      match.upperBound > start {
      value.addAttributes([.backgroundColor: Ink.primaryContainer, .foregroundColor: Ink.onPrimaryContainer],
                          range: NSRange(match, in: text))
      start = match.upperBound
    }
    return value
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { results.count }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "result", for: indexPath)
    let result = results[indexPath.row]
    let item = result.item
    let timestamp = Date(timeIntervalSince1970: item.time).formatted(date: .numeric, time: .shortened)
    var c = cell.defaultContentConfiguration()
    c.attributedText = highlighted(item.role == .title ? result.excerpt : item.thread.title)
    c.textProperties.font = .systemFont(ofSize: 16, weight: .medium)
    c.textProperties.numberOfLines = 2
    c.textProperties.color = Ink.onSurface
    let detail = NSMutableAttributedString(string: item.role.rawValue + " · " + timestamp)
    if item.role != .title { detail.append(highlighted("\n" + result.excerpt)) }
    c.secondaryAttributedText = detail
    c.secondaryTextProperties.color = Ink.onSurfaceVariant
    c.secondaryTextProperties.numberOfLines = 5
    c.directionalLayoutMargins = .init(top: 18, leading: 16, bottom: 18, trailing: 16)
    if item.favorite { c.image = UI.icon("heart.fill", 15) }
    cell.contentConfiguration = c
    cell.backgroundConfiguration = UI.listCard()
    return cell
  }

  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    let item = results[indexPath.row].item
    root?.openThread(item.thread, messageID: item.messageID)
  }
}
