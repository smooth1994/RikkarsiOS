import AVFoundation
import SnapKit
import UIKit
import UserNotifications

@MainActor
final class SettingsPage: MaterialPage {
  private lazy var search = UI.search("搜索设置", target: self, action: #selector(filter))
  private struct Section {
    let title: String
    var entries: [(button: UIButton, keywords: String)] = []
  }
  private var sections: [Section] = []
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "设置"
    search.accessibilityIdentifier = "settings.search"
  }
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    reload()
  }
  func reload() {
    clear()
    view.backgroundColor = Ink.surfaceContainer
    sections = [Section(title: "")]
    search.backgroundColor = Ink.surfaceBright
    search.textColor = Ink.onSurface
    add(search)
    func group(_ title: String) { sections.append(Section(title: title)) }
    func row(
      _ symbol: String, _ title: String, _ detail: String, _ id: String,
      _ action: @escaping (SettingsPage) -> Void
    ) {
      let palette: [UIColor] = [Ink.primary, .systemTeal, .systemPurple, .systemOrange, .systemPink]
      let tint = palette[sections[sections.count - 1].entries.count % palette.count]
      let tile = UI.row(symbol, title, detail: detail, tint: tint, id: "settings." + id) { [weak self] in
        if let self { action(self) }
      }
      sections[sections.count - 1].entries.append((tile, title + detail + id))
    }
    if (try? ChatPreferences.providers().isEmpty) == true {
      row("exclamationmark.circle", "连接模型", "添加提供商并选择默认模型", "setup") {
        $0.push(ProviderSettingsViewController())
      }
    }
    group("通用设置")
    row(
      "circle.lefthalf.filled", "颜色模式", ["跟随系统", "浅色", "深色"][MaterialNavigation.style.rawValue],
      "appearance"
    ) { page in
      page.choose(
        "颜色模式",
        options: ["跟随系统", "浅色", "深色"].enumerated().map { index, name in
          (
            name,
            {
              UserDefaults.standard.set(index, forKey: "appearance.mode")
              page.view.window?.overrideUserInterfaceStyle = MaterialNavigation.style
              page.reload()
            }
          )
        })
    }
    row("slider.horizontal.3", "偏好设置", "主题、通知、界面和常规设置", "preferences") {
      $0.push(PreferencesPage())
    }
    row("person.2", "助手", "管理助手、提示词与工具", "assistants") { $0.push(AssistantListViewController()) }
    row("puzzlepiece.extension", "扩展管理", "管理提示词注入、技能等扩展", "extensions") {
      $0.push(ExtensionsPage())
    }
    group("模型与服务")
    row("cube", "默认模型和提示词", "为翻译、摘要等任务选择模型", "model") { $0.push(ModelSettingsPage()) }
    row("server.rack", "提供商", "管理服务地址、密钥与可用模型", "providers") { $0.push(ProviderSettingsViewController()) }
    row("photo.on.rectangle", "图像生成", "选择图像服务与模型", "images") {
      $0.push(ImageGenerationViewController())
    }
    row("globe", "搜索服务", "使用当前模型的联网搜索功能", "webSearch") { $0.push(PreferencesPage(group: .search)) }
    row("waveform", "语音服务", "配置语音合成与语音识别服务提供商", "speech") {
      $0.push(PreferencesPage(group: .speech))
    }
    row("brain", "记忆", "保存和检索记忆", "memory") { $0.push(MemoryLibraryViewController()) }
    row("network", "MCP", "配置MCP服务器", "mcp") { $0.push(MCPServersViewController()) }
    group("数据设置")
    row("tag", "会话标签", "管理聊天列表中的标签", "tags") { $0.push(TagPage()) }
    row("externaldrive", "数据备份", "备份聊天、创作相册原图和生成参数", "backup") { $0.push(BackupPage()) }
    row("internaldrive", "存储管理", "会话、消息与本地附件", "storage") { $0.push(StoragePage()) }
    group("关于")
    row("info.circle", "关于", "版本信息与开源许可", "about") { $0.push(AboutPage()) }
    row("list.bullet.rectangle", "请求日志", "查看本机请求记录", "logs") { $0.push(RequestLogPage()) }
    row("stethoscope", "诊断日志", "查看脱敏的本机运行诊断", "diagnostics") {
      $0.push(DiagnosticsViewController())
    }
    filter()
  }

  @objc private func filter() {
    let query = (search.text ?? "").trimmingCharacters(in: .whitespaces)
    column.arrangedSubviews.dropFirst().forEach { $0.removeFromSuperview() }
    var found = false
    for group in sections {
      let rows = group.entries.filter {
        query.isEmpty || $0.keywords.localizedCaseInsensitiveContains(query)
      }
      if rows.isEmpty { continue }
      if !group.title.isEmpty { section(group.title) }
      add(UI.group(rows.map(\.button)))
      found = true
    }
    if !found {
      let empty = UI.emptyState("magnifyingglass", "未找到设置", "试试其他关键词")
      empty.snp.makeConstraints { $0.height.equalTo(190) }
      add(empty)
    }
  }
}

@MainActor
final class ExtensionsPage: MaterialPage {
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "扩展管理"
    section("扩展")
    let entries: [(String, String, String, () -> UIViewController)] = [
      ("bolt", "快捷消息", "管理共享的快速消息模板", { TextLibrary(key: "quick", title: "快捷消息") }),
      ("text.bubble", "提示词", "管理和使用自定义提示词", { TextLibrary(key: "prompt", title: "提示词") }),
      ("sparkles", "Agent Skills", "管理可供 AI 按需加载的技能包", { SkillLibraryViewController() }),
      ("folder", "工作区", "管理可由Agent访问的本地工作目录", { WorkspaceLibraryViewController() }),
      ("person.2", "子代理", "管理可用于委派任务的助手", { AssistantListViewController() }),
      ("tablecells", "结构化记忆表", "管理模板与记忆文档", { StructuredMemoryTablesViewController() }),
      ("brain", "记忆", "保存和检索记忆", { MemoryLibraryViewController() }),
      ("network", "MCP", "配置服务器", { MCPServersViewController() }),
      ("person.badge.key", "MCP OAuth", "浏览器授权", { MCPOAuthViewController() }),
      ("calendar", "日历", "查看日程与新建事件", { CalendarEventsViewController() }),
      ("wrench.and.screwdriver", "Agent 工具", "查看可用的本地工具", { AgentToolsInfoViewController() }),
    ]
    for (icon, name, detail, make) in entries {
      add(UI.tile(icon, name, detail) { [weak self] in self?.push(make()) })
    }
  }
}

@MainActor
final class PreferencesPage: MaterialPage {
  enum Group: String {
    case main = "偏好设置"
    case notifications = "通知"
    case general = "常规"
    case theme = "主题"
    case display = "界面偏好设置"
    case network = "网络"
    case speech = "语音服务"
    case search = "搜索服务"
  }
  let group: Group
  init(group: Group = .main) {
    self.group = group
    super.init(nibName: nil, bundle: nil)
    title = group.rawValue
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    reload()
  }
  func reload() {
    clear()
    view.backgroundColor = Ink.surfaceContainer
    func toggle(_ key: String, _ text: String, _ initial: Bool = false) {
      let state = ChatPreferences.flag(key, fallback: initial)
      add(
        UI.tile(state ? "checkmark.circle.fill" : "circle", text, state ? "已开启" : "已关闭") {
          [weak self] in
          UserDefaults.standard.set(!state, forKey: key)
          self?.reload()
        })
    }
    switch group {
    case .main:
      let items: [(String, Group, String)] = [
        ("paintpalette", .theme, "主题与配色"),
        ("bell", .notifications, "消息生成通知"),
        ("switch.2", .general, "交互行为、滚动、输入设置"),
        ("textformat.size", .display, "消息显示、字体、思考过程"),
        ("network", .network, "User-Agent 和网络请求设置"),
      ]
      for (symbol, group, desc) in items {
        add(
          UI.tile(symbol, group.rawValue, desc) { [weak self] in
            self?.push(PreferencesPage(group: group))
          })
      }
    case .theme:
      for (index, name) in Ink.names.enumerated() {
        add(
          UI.tile(Ink.theme == index ? "checkmark.circle.fill" : "circle", name) { [weak self] in
            Ink.theme = index
            if let appWorkspace = self?.appWorkspace { appWorkspace.applyAppearance() }
            else { (self?.navigationController as? MaterialNavigation)?.applyAppearance() }
            self?.reload()
          })
      }
    case .general:
      toggle("chat.sendOnEnter", "回车发送")
      toggle("chat.autoScroll", "自动滚动", true)
      toggle("chat.autoSpeak", "生成后自动朗读")
      add(
        UI.tile("person", "昵称", ChatPreferences.nickname) { [weak self] in
          self?.ask("编辑昵称", value: ChatPreferences.nickname) { value in
            UserDefaults.standard.set(value, forKey: "profile.nickname")
            self?.reload()
          }
        })
    case .display:
      let size = UserDefaults.standard.integer(forKey: "chat.textSize")
      add(
        UI.tile("textformat.size", "消息字号", "\(size == 0 ? 16 : size) sp") { [weak self] in
          self?.choose(
            "消息字号",
            options: [12, 14, 16, 18, 20, 22, 24].map { size in
              (
                "\(size) sp",
                {
                  UserDefaults.standard.set(size, forKey: "chat.textSize")
                  self?.reload()
                }
              )
            })
        })
      toggle("chat.userAvatar", "显示用户头像", true)
      toggle("chat.modelIcon", "显示模型图标", true)
      toggle("chat.modelName", "显示模型名称", true)
      toggle("chat.assistantBubble", "显示助手气泡")
      toggle("chat.showDate", "显示消息时间")
      toggle("chat.tokens", "显示 Token 用量", true)
      toggle("chat.showThinking", "显示思考内容", true)
      toggle("chat.foldThinking", "自动折叠思考内容", true)
    case .notifications:
      let enabled = ChatPreferences.flag(ReplyNotifications.key)
      add(
        UI.tile(
          enabled ? "checkmark.circle.fill" : "circle", "生成消息后启用通知", "当应用不在前台时，若生成消息则显示通知",
          id: "preferences.notify"
        ) { [weak self] in
          Task { @MainActor in
            guard let self else { return }
            do {
              if enabled {
                UserDefaults.standard.set(false, forKey: ReplyNotifications.key)
              } else {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(
                  options: [.alert, .sound])
                UserDefaults.standard.set(granted, forKey: ReplyNotifications.key)
                if !granted { self.notice("未获通知权限", "请在系统设置中允许通知。") }
              }
              self.reload()
            } catch { self.notice("通知设置失败", error.localizedDescription) }
          }
        })
      add(
        UI.tile("gearshape", "系统通知设置") {
          let settings: String
          if #available(iOS 16.0, *) {
            settings = UIApplication.openNotificationSettingsURLString
          } else {
            settings = UIApplication.openSettingsURLString
          }
          guard let url = URL(string: settings) else { return }
          UIApplication.shared.open(url)
        })
      add(UI.label("通知不显示聊天正文。系统暂停应用或网络中断时，生成可能提前停止。", 14, color: Ink.onSurfaceVariant, lines: 0))
    case .network:
      let value = UserDefaults.standard.string(forKey: "network.agent") ?? ""
      add(
        UI.tile("globe", "User-Agent", value.isEmpty ? "系统默认" : value) { [weak self] in
          self?.ask("User-Agent", value: value) { text in
            UserDefaults.standard.set(text, forKey: "network.agent")
            self?.reload()
          }
        })
    case .speech:
      toggle("chat.autoSpeak", "生成后自动朗读")
      let voice = UserDefaults.standard.string(forKey: "speech.language") ?? "跟随系统"
      add(
        UI.tile("speaker.wave.2", "朗读语言", voice) { [weak self] in
          self?.choose(
            "朗读语言",
            options: [
              "跟随系统", "zh-CN", "zh-HK", "zh-TW", "en-US", "ja-JP", "ko-KR", "fr-FR", "de-DE",
            ].map { value in
              (
                value,
                {
                  UserDefaults.standard.set(
                    value == "跟随系统" ? nil : value, forKey: "speech.language")
                  self?.reload()
                }
              )
            })
        })
      let speed = UserDefaults.standard.float(forKey: "speech.speed")
      add(
        UI.tile(
          "speedometer", "语速",
          String(format: "%.2f", speed == 0 ? AVSpeechUtteranceDefaultSpeechRate : speed)
        ) { [weak self] in
          self?.choose(
            "语速",
            options: [0.35, 0.45, 0.50, 0.55, 0.65].map { value in
              (
                String(format: "%.2f", value),
                {
                  UserDefaults.standard.set(value, forKey: "speech.speed")
                  self?.reload()
                }
              )
            })
        })
    case .search:
      toggle("chat.search", "默认启用联网搜索")
      add(
        UI.label(
          "使用当前提供商的联网搜索能力，需要模型支持。Google 开启搜索时会暂停函数工具调用。", 14, color: Ink.onSurfaceVariant, lines: 0)
      )
    }
  }
}

@MainActor
final class ModelSettingsPage: MaterialPage {
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    title = "模型设置"
    reload()
  }
  private func reload() {
    clear()
    let current = ChatPreferences.currentProvider()
    let purposes: [ModelPurpose?] = [nil] + ModelPurpose.allCases.map { Optional($0) }
    for purpose in purposes {
      let provider = purpose == nil ? current : purpose?.provider
      let title = purpose?.title ?? "聊天模型"
      let summary = provider.map { $0.name + "\n" + $0.model } ?? purpose?.fallback ?? "选择模型"
      let row = UI.tile("cube", title, summary, id: "modelSetting." + (purpose?.rawValue ?? "chat"))
      { [weak self] in
        guard let self else { return }
        guard let selected = provider ?? current else {
          self.push(ProviderSettingsViewController())
          return
        }
        let showPicker = { [weak self] in
          let picker = ModelPicker(current: selected) { [weak self] value in
            do {
              if let purpose { purpose.provider = value } else { try ChatPreferences.select(value) }
              self?.reload()
            } catch { self?.notice("保存失败", error.localizedDescription) }
          }
          picker.configure = { [weak self] in self?.push(ProviderSettingsViewController()) }
          self?.present(picker, animated: true)
        }
        if let purpose, provider != nil {
          self.choose(
            title,
            options: [
              ("选择模型", showPicker),
              (
                "重置为默认",
                {
                  purpose.provider = nil
                  self.reload()
                }
              ),
            ])
        } else {
          showPicker()
        }
      }
      add(row)
      if purpose == nil {
        let image = StudioModels.selected
        add(UI.tile("photo", "图像模型", image.map { $0.name + "\n" + $0.model } ?? "选择图像服务", id: "modelSetting.image") {
          [weak self] in self?.push(ImageModelPage())
        })
      }
      if purpose == .suggestions {
        let enabled = ChatPreferences.flag("chat.suggestions")
        add(
          UI.tile(enabled ? "checkmark.circle.fill" : "circle", "启用聊天建议", "开启后每次回复完成会额外请求一次模型") {
            [weak self] in
            UserDefaults.standard.set(!enabled, forKey: "chat.suggestions")
            self?.reload()
          })
      }
    }
    section("提示词")
    for template in PromptTemplate.allCases {
      add(
        UI.tile("text.bubble", template.title) { [weak self] in
          self?.choose(
            template.title,
            options: [
              (
                "编辑提示词",
                {
                  let editor = LongEditor(title: template.title, text: template.text) { value in
                    template.text = value
                  }
                  self?.present(UINavigationController(rootViewController: editor), animated: true)
                }
              ),
              ("重置为默认", { template.text = "" }),
            ], message: template.variables)
        })
    }
    add(UI.tile("heart", "收藏模型") { [weak self] in self?.push(FavoriteModelsViewController()) })
  }
}

@MainActor
final class TagPage: MaterialPage {
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "会话标签"
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      systemItem: .add, primaryAction: UIAction { [weak self] _ in self?.rename(nil) })
    reload()
  }
  func reload() {
    clear()
    let names = ChatPreferences.strings("chat.tags")
    if names.isEmpty { add(UI.tile("plus", "新建标签") { [weak self] in self?.rename(nil) }) }
    for name in names {
      add(
        UI.tile("tag", name) { [weak self] in
          self?.choose(
            name,
            options: [
              ("重命名", { self?.rename(name) }),
              ("删除", { self?.confirm("删除“\(name)”？") { self?.replace(name, with: nil) } }),
            ])
        })
    }
  }
  func rename(_ name: String?) {
    ask("标签名称", value: name ?? "") { [weak self] text in
      if !text.isEmpty { self?.replace(name, with: text) }
    }
  }
  func replace(_ name: String?, with text: String?) {
    do {
      let keys = ["chat.tags"] + (try AppDatabase.shared.conversations()).map { "tags." + $0.id }
      for key in keys {
        var values = Set(ChatPreferences.strings(key))
        if let name {
          guard values.remove(name) != nil else { continue }
        } else if key != "chat.tags" {
          continue
        }
        if let text { values.insert(text) }
        UserDefaults.standard.set(values.sorted(), forKey: key)
      }
      reload()
    } catch { notice("更新失败", error.localizedDescription) }
  }
}
