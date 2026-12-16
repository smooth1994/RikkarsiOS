import SnapKit
import UIKit
import UniformTypeIdentifiers

@MainActor
final class TextPage: UIViewController {
  let text: String
  init(title: String, text: String) {
    self.text = text
    super.init(nibName: nil, bundle: nil)
    self.title = title
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidLoad() {
    super.viewDidLoad()
    let body = UITextView()
    body.backgroundColor = .clear
    body.text = text
    body.isEditable = false
    body.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
    body.textContainerInset = .init(top: 12, left: 12, bottom: 16, right: 12)
    view.addSubview(body)
    body.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      image: UI.icon("doc.on.doc"),
      primaryAction: UIAction { [weak self] _ in UIPasteboard.general.string = self?.text })
  }
}

@MainActor
final class FavoritesPage: MaterialPage {
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    title = "收藏"
    reload()
  }
  private func reload() {
    clear()
    let db = AppDatabase.shared
    let threads = (try? db.conversations()) ?? []
    for thread in threads {
      let info = (try? db.messageInfo(for: thread.id)) ?? [:]
      guard info.values.contains(where: { $0.favorite }) else { continue }
      let messages = (try? db.messages(for: thread.id)) ?? []
      for message in messages where info[message.id]?.favorite == true {
        let text = StoredChatPayload.decode(message.content)?.text ?? message.content
        add(
          UI.tile("heart.fill", thread.title, String(text.prefix(250))) { [weak self] in
            self?.choose(
              thread.title,
              options: [
                (
                  "打开聊天",
                  { [weak self] in
                    guard
                      let chat = self?.navigationController?.viewControllers.first
                        as? ChatViewController
                    else { return }
                    chat.openThread(thread, messageID: message.id)
                  }
                ),
                ("复制", { UIPasteboard.general.string = text }),
                ("分享", { [weak self] in self?.share([text]) }),
                (
                  "取消收藏",
                  { [weak self] in
                    guard var value = info[message.id] else { return }
                    value.favorite = false
                    do {
                      try db.storeMessage(message, info: value, replace: true)
                      self?.reload()
                    } catch { self?.notice("更新失败", error.localizedDescription) }
                  }
                ),
              ])
          })
      }
    }
    if column.arrangedSubviews.isEmpty { add(UI.label("暂无收藏", 15, color: Ink.onSurfaceVariant)) }
  }
}

@MainActor
final class TranslationPage: MaterialPage {
  private let input = UITextView()
  private let output = UITextView()
  private var languages = [
    "自动检测", "简体中文", "繁體中文", "英语", "日语", "韩语", "德语", "法语", "西班牙语", "俄语", "意大利语",
  ]
  private var source = "自动检测"
  private var target = "简体中文"
  private var task: Task<Void, Never>?
  private var model = ModelPurpose.translation.provider ?? ChatPreferences.currentProvider()
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "AI翻译"
    for field in [input, output] {
      field.font = .systemFont(ofSize: 17)
      field.textContainerInset = .init(top: 14, left: 12, bottom: 14, right: 12)
      field.backgroundColor = Ink.surfaceBright
      field.layer.cornerRadius = 16
      field.snp.makeConstraints { $0.height.equalTo(170) }
    }
    output.isEditable = false
    reload()
  }
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    if isMovingFromParent { task?.cancel() }
  }
  private func reload() {
    clear()
    let start = UI.pill(source) { [weak self] in self?.language(true) }
    let end = UI.pill(target) { [weak self] in self?.language(false) }
    let swap = UI.button("arrow.left.arrow.right", "交换语言") { [weak self] in
      guard let self else { return }
      let old = self.source
      self.source = self.target
      self.target = old == "自动检测" ? "英语" : old
      let previous = self.input.text
      self.input.text = self.output.text
      self.output.text = previous
      self.reload()
    }
    let bar = UI.stack([start, swap, end], axis: .horizontal)
    start.snp.makeConstraints { $0.width.equalTo(end) }
    add(bar)
    add(input)
    add(
      UI.pill(model?.model ?? "选择模型", symbol: "cube") { [weak self] in
        guard let self else { return }
        guard let model = self.model ?? ChatPreferences.currentProvider() else {
          self.push(ProviderSettingsViewController())
          return
        }
        let picker = ModelPicker(current: model) { [weak self] provider in
          self?.model = provider
          self?.reload()
        }
        picker.configure = { [weak self] in self?.push(ProviderSettingsViewController()) }
        self.present(picker, animated: true)
      })
    add(
      UI.pill(task == nil ? "翻译" : "停止", symbol: "character.book.closed", selected: true) {
        [weak self] in self?.translate()
      })
    add(output)
    add(
      UI.pill("复制译文", symbol: "doc.on.doc") { [weak self] in
        UIPasteboard.general.string = self?.output.text
      })
  }
  private func language(_ first: Bool) {
    choose(
      "选择语言",
      options: languages.dropFirst(first ? 0 : 1).map { name in
        (
          name,
          { [weak self] in
            if first { self?.source = name } else { self?.target = name }
            self?.reload()
          }
        )
      })
  }
  private func translate() {
    if let task {
      task.cancel()
      return
    }
    guard let provider = model ?? ChatPreferences.currentProvider() else {
      push(ProviderSettingsViewController())
      return
    }
    guard let text = input.text, !text.isEmpty else {
      input.becomeFirstResponder()
      return
    }
    view.endEditing(true)
    output.text = ""
    task = Task { [weak self] in
      guard let self else { return }
      defer {
        self.task = nil
        self.reload()
      }
      do {
        _ = try await OpenAICompatibleClient().stream(
          provider: provider,
          turns: [
            ChatTurn(
              role: "user",
              content: PromptTemplate.translation.render([
                "source_text": text, "source_lang": self.source, "target_lang": self.target,
              ]))
          ], selectedModel: provider.model
        ) { self.output.text += $0 }
      } catch { if !Task.isCancelled { self.notice("翻译失败", error.localizedDescription) } }
    }
    reload()
  }
}

@MainActor
final class StatsPage: MaterialPage {
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "统计数据"
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      image: UI.icon("arrow.clockwise"), primaryAction: UIAction { [weak self] _ in self?.reload() }
    )
    reload()
  }
  private func reload() {
    clear()
    do {
      let db = AppDatabase.shared
      let threads = try db.conversations()
      let calendar = Calendar.current
      let today = calendar.startOfDay(for: Date())
      var counts: [Date: Int] = [:]
      var totals: [String: Int] = [:]
      var tokenCount = 0
      var messageCount = 0
      for thread in threads {
        let messages = try db.messages(for: thread.id)
        let info = try db.messageInfo(for: thread.id)
        messageCount += messages.count
        for message in messages {
          let day = calendar.startOfDay(for: Date(timeIntervalSince1970: message.createdAt))
          counts[day, default: 0] += 1
          if let value = info[message.id] {
            tokenCount += value.tokens ?? 0
            if let model = value.model { totals[model, default: 0] += 1 }
          }
        }
      }
      section("聊天活跃度 · 近 26 周")
      let heat = UI.stack(axis: .horizontal, spacing: 3)
      heat.distribution = .fillEqually
      for week in 0..<26 {
        let col = UI.stack(spacing: 3)
        for day in 0..<7 {
          let date = calendar.date(byAdding: .day, value: week * 7 + day - 181, to: today) ?? today
          let count = counts[date] ?? 0
          let block = UIView()
          block.layer.cornerRadius = 2
          block.backgroundColor =
            count > 0
            ? Ink.primary.withAlphaComponent(min(1, 0.28 + Double(count) * 0.06))
            : Ink.surfaceBright
          block.snp.makeConstraints { $0.width.equalTo(block.snp.height) }
          block.isAccessibilityElement = true
          block.accessibilityLabel = "\(date.formatted(date:.abbreviated,time:.omitted))，\(count) 条"
          col.addArrangedSubview(block)
        }
        heat.addArrangedSubview(col)
      }
      add(heat)
      section("概览")
      for (key, value) in [
        ("总会话数", threads.count), ("总消息数", messageCount), ("已记录 Tokens", tokenCount),
      ] + totals.sorted(by: { $0.key < $1.key }).map({ ($0.key, $0.value) }) {
        let row = UI.stack(
          [UI.label(key, 15, lines: 2), UI.label(String(value), 22, .medium, color: Ink.primary)],
          axis: .horizontal)
        row.backgroundColor = Ink.surfaceBright
        row.isLayoutMarginsRelativeArrangement = true
        row.layoutMargins = .init(top: 16, left: 16, bottom: 16, right: 16)
        row.layer.cornerRadius = 12
        add(row)
      }
    } catch { notice("统计失败", error.localizedDescription) }
  }
}

@MainActor
final class AboutPage: MaterialPage {
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "关于"
    let image = UIImageView(image: UI.logo("rikkahub", size: 68))
    image.contentMode = .center
    image.snp.makeConstraints { $0.height.equalTo(110) }
    add(image)
    let version =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    let name = UI.label("RikkaRs iOS  \(version)", 22, .medium)
    name.textAlignment = .center
    add(name)
    section("关于本APP")
    add(
      UI.label(
        "基于 Rikka-arsucar 的 iOS 内部版本\nSwift · WCDB · SnapKit · IQKeyboardManager", 14,
        color: Ink.onSurfaceVariant, lines: 0))
    add(
      UI.tile("doc.text", "开源许可") { [weak self] in
        if let file = NSDataAsset(name: "SourceLicense") {
          self?.push(TextPage(title: "开源许可", text: String(decoding: file.data, as: UTF8.self)))
        }
      })
    add(
      UI.tile("function", "公式、图表与排版组件许可") { [weak self] in
        if let file = Bundle.main.url(
          forResource: "Licenses", withExtension: "txt", subdirectory: "ChatRenderer"),
          let text = try? String(contentsOf: file, encoding: .utf8)
        {
          self?.push(TextPage(title: "组件许可", text: text))
        }
      })
  }
}

@MainActor
final class StoragePage: MaterialPage {
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "存储管理"
    let threads = (try? AppDatabase.shared.conversations()) ?? []
    for item in threads {
      let messages = (try? AppDatabase.shared.messages(for: item.id)) ?? []
      let size = messages.reduce(0) { $0 + $1.content.utf8.count }
      let text = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
      add(
        UI.tile("bubble.left", item.title, "\(messages.count) 条消息 · \(text)") { [weak self] in
          (self?.navigationController?.viewControllers.first as? ChatViewController)?.openThread(
            item)
        })
    }
    if threads.isEmpty { add(UI.label("暂无聊天数据", 15)) }
  }
}

enum RequestLog {
  static var entries: [String] { ChatPreferences.strings("request.log") }
  static func record(model: String, status: Int, duration: TimeInterval) {
    let line =
      "\(Date().formatted())   HTTP \(status)   \(String(format:"%.2f",duration)) s\n\(model.prefix(120))"
    UserDefaults.standard.set(Array(([line] + entries).prefix(100)), forKey: "request.log")
  }
}

@MainActor
final class RequestLogPage: MaterialPage {
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "请求日志"
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      image: UI.icon("trash"),
      primaryAction: UIAction { [weak self] _ in
        self?.confirm("清空请求日志？") {
          UserDefaults.standard.removeObject(forKey: "request.log")
          self?.reload()
        }
      })
    reload()
  }
  func reload() {
    clear()
    section("最近 100 条 · 仅记录模型、响应状态和耗时")
    for line in RequestLog.entries {
      add(UI.label(line, 14, lines: 0))
      add(UIView())
    }
    if RequestLog.entries.isEmpty { add(UI.label("暂无请求记录", 15)) }
  }
}
