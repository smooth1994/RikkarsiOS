import SnapKit
import UIKit

struct SearchRecord {
  let thread: ConversationRecord
  let assistantID: String?
  let messageID: String?
  let text: String
  let time: Double

  func hit(_ query: String) -> (String, Int)? {
    guard let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive])
    else { return nil }
    let start =
      text.index(range.lowerBound, offsetBy: -36, limitedBy: text.startIndex) ?? text.startIndex
    let excerpt = (start == text.startIndex ? "" : "…") + String(text[start...].prefix(160))
    let score =
      text.count == query.count
      ? 4 : messageID == nil ? 3 : range.lowerBound == text.startIndex ? 2 : 1
    return (excerpt, score)
  }
}

@MainActor
final class GlobalSearchViewController: UIViewController, UITableViewDataSource, UITableViewDelegate
{
  enum Order: String, CaseIterable {
    case relevance = "相关性"
    case latest = "最新优先"
    case oldest = "最旧优先"
  }
  private var order = Order.relevance
  private lazy var search = UI.search("搜索消息内容…", target: self, action: #selector(filter))
  private let list = UITableView(frame: .zero, style: .plain)
  private let scope = UI.stack(axis: .horizontal, spacing: 6)
  private let status = UI.label("", 14, color: Ink.onSurfaceVariant, lines: 0)
  private var onlyCurrent = false
  private var records: [SearchRecord] = []
  private var results: [(item: SearchRecord, excerpt: String, score: Int)] = []
  private var indexing: Task<Void, Never>?
  private var currentAssistant: String? {
    (navigationController?.viewControllers.first as? ChatViewController)?.assistant?.id
  }
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "搜索消息"
    navigationItem.rightBarButtonItems = [
      UIBarButtonItem(
        image: UI.icon("arrow.up.arrow.down"),
        primaryAction: UIAction { [weak self] _ in
          self?.choose(
            "排序",
            options: Order.allCases.map { item in
              (
                item.rawValue,
                {
                  self?.order = item
                  self?.filter()
                }
              )
            })
        }),
      UIBarButtonItem(
        image: UI.icon("arrow.clockwise"),
        primaryAction: UIAction { [weak self] _ in self?.rebuild() }),
    ]
    navigationItem.rightBarButtonItems?.first?.accessibilityLabel = "排序"
    navigationItem.rightBarButtonItems?.last?.accessibilityLabel = "重建索引"
    search.accessibilityIdentifier = "search.query"
    list.backgroundColor = .clear
    list.keyboardDismissMode = .onDrag
    list.separatorStyle = .none
    list.dataSource = self
    list.delegate = self
    list.register(UITableViewCell.self, forCellReuseIdentifier: "result")
    status.textAlignment = .center
    list.backgroundView = status
    let stack = UI.stack([search, scope, list])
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
    scope.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for current in [true, false] {
      let active = onlyCurrent == current
      scope.addArrangedSubview(
        UI.pill(current ? "当前助手" : "所有助手", symbol: active ? "checkmark" : nil, selected: active) {
          [weak self] in
          self?.onlyCurrent = current
          self?.chips()
          self?.filter()
        })
    }
    scope.addArrangedSubview(UIView())
  }
  private func rebuild() {
    indexing?.cancel()
    records.removeAll()
    filter()
    indexing = Task { [weak self] in
      let db = AppDatabase.shared
      do {
        let chats = try db.conversations()
        for (i, thread) in chats.enumerated() {
          guard let self, !Task.isCancelled else { return }
          let assistant = try db.assistantID(forConversation: thread.id)
          self.records.append(
            SearchRecord(
              thread: thread, assistantID: assistant, messageID: nil, text: thread.title,
              time: thread.createdAt))
          for item in try db.messages(for: thread.id) {
            let body =
              StoredChatPayload.decode(item.content)?.text ?? StoredToolResultPayload.decode(
                item.content)?.displayText ?? StoredAgentToolCallsPayload.decode(item.content)?
              .displayText ?? item.content
            self.records.append(
              SearchRecord(
                thread: thread, assistantID: assistant, messageID: item.id, text: body,
                time: item.createdAt))
          }
          if i % 10 == 0 {
            self.status.text = "正在重建索引 (\(i + 1) / \(chats.count))…"
            await Task.yield()
          }
        }
        if !Task.isCancelled { self?.filter() }
      } catch { self?.notice("重建失败", error.localizedDescription) }
    }
  }
  @objc private func filter() {
    let query = (search.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let assistant = currentAssistant
    results = []
    if !query.isEmpty {
      for item in records where !onlyCurrent || item.assistantID == assistant {
        guard let (excerpt, score) = item.hit(query) else { continue }
        results.append((item, excerpt, score))
      }
      results.sort {
        if order == .relevance && $0.score != $1.score { return $0.score > $1.score }
        return order == .oldest ? $0.item.time < $1.item.time : $0.item.time > $1.item.time
      }
    }
    status.text = query.isEmpty ? "输入关键词以查找消息" : "无结果"
    status.isHidden = !results.isEmpty
    list.reloadData()
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    results.count
  }
  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "result", for: indexPath)
    let result = results[indexPath.row]
    let timestamp = Date(timeIntervalSince1970: result.item.time).formatted(
      date: .numeric, time: .shortened)
    var c = cell.defaultContentConfiguration()
    c.text = result.item.thread.title
    c.textProperties.font = .systemFont(ofSize: 16, weight: .medium)
    c.textProperties.color = Ink.onSurface
    c.secondaryText = (result.item.messageID == nil ? "" : result.excerpt + "\n") + timestamp
    c.secondaryTextProperties.color = Ink.onSurfaceVariant
    c.secondaryTextProperties.numberOfLines = 4
    c.directionalLayoutMargins = .init(top: 18, leading: 16, bottom: 18, trailing: 16)
    cell.contentConfiguration = c
    cell.backgroundConfiguration = UI.listCard()
    return cell
  }
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    let item = results[indexPath.row].item
    (navigationController?.viewControllers.first as? ChatViewController)?.openThread(
      item.thread, messageID: item.messageID)
  }
}
