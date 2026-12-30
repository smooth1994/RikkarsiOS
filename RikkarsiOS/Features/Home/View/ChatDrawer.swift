import SnapKit
import UIKit

@MainActor
final class ChatDrawer: UIView, UITableViewDelegate, UITableViewDataSource {
  private weak var chat: ChatViewController?
  private let right: Bool
  private let sheet = UIView()
  private let dim = UIButton()
  private let list = UITableView(frame: .zero, style: .plain)
  private let folders = UI.stack(axis: .horizontal, spacing: 6)
  private var threadRows: [ConversationRecord] = []
  private var selectedFolder: String?
  private var selectedTag: String?
  private let tagButton = UIButton(type: .system)
  private let db = AppDatabase.shared
  private var offset: CGFloat { right ? 310 : -310 }

  init(chat: ChatViewController, right: Bool) {
    self.chat = chat
    self.right = right
    super.init(frame: .zero)
    accessibilityViewIsModal = true
    accessibilityIdentifier = right ? "drawer.tools" : "drawer.chats"
    dim.backgroundColor = .black.withAlphaComponent(0.32)
    dim.accessibilityLabel = "关闭抽屉"
    dim.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchUpInside)
    addSubview(dim)
    dim.snp.makeConstraints { $0.edges.equalToSuperview() }
    sheet.backgroundColor = Ink.surfaceContainerLow
    sheet.layer.cornerRadius = 24
    sheet.layer.maskedCorners =
      right
      ? [.layerMinXMinYCorner, .layerMinXMaxYCorner] : [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
    sheet.clipsToBounds = true
    addSubview(sheet)
    sheet.snp.makeConstraints {
      $0.top.bottom.equalToSuperview()
      $0.width.equalTo(300).priority(999)
      $0.width.lessThanOrEqualToSuperview().offset(-26)
      if right { $0.trailing.equalToSuperview() } else { $0.leading.equalToSuperview() }
    }
    let swipe = UISwipeGestureRecognizer(target: self, action: #selector(dismissDrawer))
    swipe.direction = right ? .right : .left
    sheet.addGestureRecognizer(swipe)
    if right { buildTools() } else { buildChats() }
  }
  required init?(coder: NSCoder) { fatalError() }

  func show() {
    guard let parent = chat?.view else { return }
    parent.addSubview(self)
    snp.makeConstraints { $0.edges.equalToSuperview() }
    parent.layoutIfNeeded()
    sheet.transform = CGAffineTransform(translationX: offset, y: 0)
    dim.alpha = 0
    UIView.animate(
      withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25, delay: 0,
      options: .curveEaseOut
    ) {
      self.dim.alpha = 1
      self.sheet.transform = .identity
    }
  }

  @objc private func dismissDrawer() { close() }
  func close(_ next: ((ChatViewController) -> Void)? = nil) {
    guard isUserInteractionEnabled else { return }
    isUserInteractionEnabled = false
    UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.19) {
      self.sheet.transform = CGAffineTransform(translationX: self.offset, y: 0)
      self.dim.alpha = 0
    } completion: { _ in
      self.removeFromSuperview()
      if let chat = self.chat {
        chat.activeDrawer = nil
        next?(chat)
      }
    }
  }

  private func buildChats() {
    let profile = UI.avatar(ChatPreferences.nickname, side: 50)
    let hour = Calendar.current.component(.hour, from: Date())
    let greeting =
      hour < 6 ? "夜深了" : hour < 12 ? "早上好" : hour < 14 ? "中午好" : hour < 18 ? "下午好" : "晚上好"
    let nickname = UI.pill(ChatPreferences.nickname, symbol: "pencil") { [weak self] in
      self?.close { chat in
        chat.ask("编辑昵称", value: ChatPreferences.nickname) { name in
          UserDefaults.standard.set(name, forKey: "profile.nickname")
          chat.renderSavedMessages()
          chat.openDrawer()
        }
      }
    }
    nickname.configuration?.background.backgroundColor = .clear
    nickname.configuration?.background.strokeWidth = 0
    nickname.configuration?.imagePlacement = .trailing
    nickname.configuration?.contentInsets = .zero
    nickname.contentHorizontalAlignment = .leading
    let bio = UI.stack([nickname, UI.label(greeting, 12, color: Ink.onSurfaceVariant)], spacing: 4)
    let profileRow = UI.stack([profile, bio], axis: .horizontal, spacing: 16)
    profileRow.isLayoutMarginsRelativeArrangement = true
    profileRow.layoutMargins = .init(top: 8, left: 8, bottom: 8, right: 8)
    let shortcuts = UI.stack(axis: .horizontal, spacing: 6)
    shortcuts.distribution = .fillEqually
    func shortcut(
      _ symbol: String, _ name: String, _ id: String,
      _ action: @escaping (ChatViewController) -> Void
    ) {
      let button = UI.pill(name, symbol: symbol) { [weak self] in self?.close(action) }
      button.configuration?.contentInsets = .init(top: 11, leading: 1, bottom: 11, trailing: 1)
      button.configuration?.titleTextAttributesTransformer = .init { attrs in
        var a = attrs
        a.font = .systemFont(ofSize: 12, weight: .medium)
        return a
      }
      button.accessibilityIdentifier = id
      shortcuts.addArrangedSubview(button)
    }
    shortcut("paintpalette", "创作", "drawer.studio") { $0.studio() }
    shortcut("magnifyingglass", "搜索聊天", "drawer.search") { $0.push(GlobalSearchViewController()) }
    shortcut("clock.arrow.circlepath", "聊天历史", "drawer.history") {
      $0.push(ConversationListViewController())
    }
    tagButton.contentHorizontalAlignment = .leading
    tagButton.tintColor = Ink.onSurfaceVariant
    tagButton.titleLabel?.font = .systemFont(ofSize: 14)
    tagButton.setImage(UI.icon("tag", 15), for: .normal)
    tagButton.addAction(UIAction { [weak self] _ in self?.filterTags() }, for: .touchUpInside)
    tagButton.snp.makeConstraints { $0.height.equalTo(36) }
    list.backgroundColor = .clear
    list.dataSource = self
    list.delegate = self
    list.separatorStyle = .none
    list.register(UITableViewCell.self, forCellReuseIdentifier: "thread")
    let assistant = UI.pill(
      chat?.assistant?.name ?? "默认助手", symbol: "person.crop.circle", selected: true
    ) { [weak self] in self?.close { $0.pickAssistant() } }
    assistant.contentHorizontalAlignment = .leading
    assistant.accessibilityIdentifier = "drawer.assistantPicker"
    let edit = UI.button("slider.horizontal.3", "助手设置", side: 38) { [weak self] in
      self?.close { $0.push(AssistantListViewController()) }
    }
    let picker = UI.stack([assistant, edit], axis: .horizontal)
    let bottom = UI.stack(axis: .horizontal, spacing: 0)
    bottom.distribution = .fillEqually
    func tab(
      _ symbol: String, _ name: String, _ id: String,
      _ action: @escaping (ChatViewController) -> Void
    ) {
      var c = UIButton.Configuration.plain()
      c.title = name
      c.image = UI.icon(symbol, 19)
      c.imagePadding = 7
      c.imagePlacement = .top
      c.contentInsets = .init(top: 8, leading: 0, bottom: 6, trailing: 0)
      c.baseForegroundColor = Ink.onSurfaceVariant
      c.titleTextAttributesTransformer = .init { attrs in
        var a = attrs
        a.font = .systemFont(ofSize: 11)
        return a
      }
      let b = UIButton(
        configuration: c, primaryAction: UIAction { [weak self] _ in self?.close(action) })
      b.accessibilityIdentifier = id
      bottom.addArrangedSubview(b)
    }
    tab("person.2", "助手设置", "drawer.assistants") { $0.push(AssistantListViewController()) }
    tab("sparkles", "菜单", "drawer.menu") { chat in
      chat.choose(
        "菜单",
        options: [
          ("AI翻译", { chat.push(TranslationPage()) }), ("扩展管理", { chat.push(ExtensionsPage()) }),
        ])
    }
    tab("heart", "收藏", "drawer.favorites") { $0.push(FavoritesPage()) }
    tab("chart.bar", "统计数据", "drawer.stats") { $0.push(StatsPage()) }
    tab("gearshape", "设置", "drawer.settings") { $0.push(SettingsPage()) }
    let stack = UI.stack([
      profileRow, shortcuts, UI.horizontalScroll(folders), tagButton, list, picker, bottom,
    ])
    sheet.addSubview(stack)
    stack.snp.makeConstraints { $0.edges.equalTo(sheet.safeAreaLayoutGuide).inset(8) }
    reload()
  }

  private func reload() {
    folders.arrangedSubviews.forEach { $0.removeFromSuperview() }
    let all = Set(((try? db.folderNames()) ?? []) + ChatPreferences.strings("emptyFolders"))
      .sorted()
    for name in [""] + all {
      let button = UI.pill(
        name.isEmpty ? "聊天" : name, symbol: name.isEmpty ? "bubble.left" : "folder",
        selected: (selectedFolder ?? "") == name
      ) { [weak self] in
        self?.selectedFolder = name.isEmpty ? nil : name
        self?.reload()
      }
      if !name.isEmpty {
        button.menu = UIMenu(children: [
          UIAction(title: "重命名") { [weak self] _ in self?.manageFolder(name) },
          UIAction(title: "删除", attributes: .destructive) { [weak self] _ in
            self?.manageFolder(name, delete: true)
          },
        ])
      }
      folders.addArrangedSubview(button)
    }
    folders.addArrangedSubview(
      UI.pill("新建", symbol: "plus") { [weak self] in self?.manageFolder(nil) })
    tagButton.setTitle("  " + (selectedTag.map { $0 + "   ×" } ?? "按标签筛选"), for: .normal)
    let metadata = (try? db.conversationMetadata()) ?? []
    let pinned = ChatPreferences.strings("chat.pinned")
    let meta = Dictionary(
      metadata.map { ($0.conversationID, $0) }, uniquingKeysWith: { _, newer in newer })
    threadRows = ((try? db.conversations()) ?? []).filter { item in
      let record = meta[item.id]
      return record?.isArchived != true && record?.folderName == selectedFolder
        && (selectedTag.map { ChatPreferences.strings("tags." + item.id).contains($0) } ?? true)
    }.sorted {
      let a = pinned.contains($0.id)
      let b = pinned.contains($1.id)
      return a == b ? $0.createdAt > $1.createdAt : a
    }
    list.reloadData()
  }

  private func manageFolder(_ name: String?, delete: Bool = false) {
    guard let chat else { return }
    let save: (String?) -> Void = { [weak self] newName in
      guard let self else { return }
      do {
        var stored = Set(ChatPreferences.strings("emptyFolders"))
        if let name {
          if let newName {
            try self.db.renameFolder(name, to: newName)
          } else {
            try self.db.deleteFolder(name)
          }
          stored.remove(name)
        }
        if let newName { stored.insert(newName) }
        ChatPreferences.defaults.set(stored.sorted(), forKey: "emptyFolders")
        self.selectedFolder = newName
        self.reload()
      } catch { self.chat?.notice("文件夹操作失败", error.localizedDescription) }
    }
    if delete {
      chat.confirm("删除文件夹？", detail: "对话将移至未分类。") { save(nil) }
    } else {
      chat.ask(name == nil ? "新建文件夹" : "重命名文件夹", value: name ?? "") { if !$0.isEmpty { save($0) } }
    }
  }

  private func filterTags() {
    if selectedTag != nil {
      selectedTag = nil
      reload()
      return
    }
    let tags = ChatPreferences.strings("chat.tags")
    var choices: [(String, () -> Void)] = tags.map { value in
      (
        value,
        { [weak self] in
          self?.selectedTag = value
          self?.reload()
        }
      )
    }
    choices.append(("管理标签", { [weak self] in self?.close { $0.push(TagPage()) } }))
    chat?.choose("按标签筛选", options: choices, at: tagButton)
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    threadRows.count
  }
  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "thread", for: indexPath)
    let thread = threadRows[indexPath.row]
    let selected = thread.id == chat?.conversation.id
    let pinned = ChatPreferences.strings("chat.pinned").contains(thread.id)
    let tags = ChatPreferences.strings("tags." + thread.id)
    var content = cell.defaultContentConfiguration()
    content.text = thread.title
    content.textProperties.font = .systemFont(ofSize: 14, weight: selected ? .medium : .regular)
    content.textProperties.numberOfLines = 1
    content.image = pinned ? UI.icon("pin", 13) : nil
    if !tags.isEmpty { content.secondaryText = tags.joined(separator: "  ·  ") }
    cell.contentConfiguration = content
    var background = UIBackgroundConfiguration.clear()
    background.backgroundColor = selected ? Ink.primaryContainer : .clear
    background.cornerRadius = 14
    cell.backgroundConfiguration = background
    return cell
  }

  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    let thread = threadRows[indexPath.row]
    close { $0.openThread(thread) }
  }

  func tableView(
    _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
  ) -> UIContextMenuConfiguration? {
    let item = threadRows[indexPath.row]
    return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
      guard let self else { return nil }
      let pinned = ChatPreferences.strings("chat.pinned").contains(item.id)
      let pin = UIAction(title: pinned ? "取消置顶" : "置顶", image: UI.icon("pin")) { _ in
        ChatPreferences.toggle("chat.pinned", item.id)
        self.reload()
      }
      let rename = UIAction(title: "重命名", image: UI.icon("pencil")) { _ in
        self.chat?.ask("编辑标题", value: item.title) { title in
          guard !title.isEmpty else { return }
          var updated = item
          updated.title = title
          do {
            try self.db.save(updated)
            if self.chat?.conversation.id == item.id {
              self.chat?.conversation = updated
              self.chat?.refreshHeader()
            }
            self.reload()
          } catch { self.chat?.notice("保存失败", error.localizedDescription) }
        }
      }
      let names = Set(
        ((try? self.db.folderNames()) ?? []) + ChatPreferences.strings("emptyFolders")
      ).sorted()
      let move = UIMenu(
        title: "移动到文件夹", image: UI.icon("folder"),
        children: ([""] + names).map { name in
          UIAction(title: name.isEmpty ? "移出文件夹" : name) { _ in
            do {
              try self.db.setFolder(name.isEmpty ? nil : name, conversationID: item.id)
              self.reload()
            } catch { self.chat?.notice("移动失败", error.localizedDescription) }
          }
        })
      let tag = UIAction(title: "管理标签", image: UI.icon("tag")) { _ in
        self.chat?.ask(
          "会话标签", value: ChatPreferences.strings("tags." + item.id).joined(separator: ", "),
          hint: "用逗号分隔"
        ) { text in
          let tags = text.split(whereSeparator: { $0 == "," || $0 == "，" }).map {
            $0.trimmingCharacters(in: .whitespaces)
          }.filter { !$0.isEmpty }
          ChatPreferences.defaults.set(Array(Set(tags)).sorted(), forKey: "tags." + item.id)
          ChatPreferences.defaults.set(
            Array(Set(tags + ChatPreferences.strings("chat.tags"))).sorted(), forKey: "chat.tags")
          self.reload()
        }
      }
      let archive = UIAction(title: "归档", image: UI.icon("archivebox")) { _ in
        do {
          try self.db.setArchived(true, conversationID: item.id)
          self.reload()
        } catch { self.chat?.notice("归档失败", error.localizedDescription) }
      }
      let delete = UIAction(title: "移入回收站", image: UI.icon("trash"), attributes: .destructive) { _ in
        if self.chat?.conversation.id == item.id, self.chat?.busy == true {
          self.chat?.notice("请先停止当前任务")
          return
        }
        self.chat?.confirm("将“\(item.title)”移入回收站？", detail: "可在聊天历史中恢复。", button: "移入回收站") {
          do {
            try self.db.changeConversations([item.id], .trash)
            if self.chat?.conversation.id == item.id {
              self.close {
                $0.navigationController?.setViewControllers(
                  [ChatViewController.newChat()], animated: false)
              }
            } else {
              self.reload()
            }
          } catch { self.chat?.notice("删除失败", error.localizedDescription) }
        }
      }
      return UIMenu(children: [pin, rename, move, tag, archive, delete])
    }
  }

  private func buildTools() {
    let scroll = UIScrollView()
    let stack = UI.stack(spacing: 12)
    sheet.addSubview(scroll)
    scroll.addSubview(stack)
    scroll.snp.makeConstraints { $0.edges.equalTo(sheet.safeAreaLayoutGuide) }
    stack.snp.makeConstraints {
      $0.edges.equalTo(scroll.contentLayoutGuide).inset(16)
      $0.width.equalTo(scroll.frameLayoutGuide).offset(-32)
    }
    func entry(
      _ icon: String, _ title: String, _ detail: String? = nil,
      _ action: @escaping (ChatViewController) -> Void
    ) {
      stack.addArrangedSubview(UI.tile(icon, title, detail) { [weak self] in self?.close(action) })
    }
    entry("tablecells", "对话记忆表", "查看并管理结构化记忆表") { $0.push(StructuredMemoryTablesViewController()) }
    entry("viewfinder", "查看对话上下文", "预览下一次模型请求的消息与工具") { $0.inspectContext() }
    entry("arrow.triangle.branch", "Git 状态", "选择已授权的工作区") {
      $0.push(WorkspaceLibraryViewController())
    }
    entry("text.bubble", "会话系统提示词") { $0.editSystemPrompt() }
    entry("arrow.down.right.and.arrow.up.left", "压缩上下文") { $0.compressionOptions() }
    entry("point.topleft.down.to.point.bottomright.curvepath", "创建分支") { $0.createBranch() }
    entry("speaker.wave.2", "朗读最新回复") { $0.speakLatestReply() }
    entry("square.and.arrow.up", "导出对话") { $0.exportChat() }
    entry("trash", "清空消息") { $0.clearChat() }
  }
}

extension ChatViewController {
  func openThread(_ thread: ConversationRecord, messageID: String? = nil) {
    if conversation.id == thread.id {
      if navigationController?.topViewController === self {
        if let messageID, let index = cachedMessages.firstIndex(where: { $0.id == messageID }) {
          jump(to: index)
        }
      } else {
        jumpTarget = messageID
        navigationController?.popToViewController(self, animated: true)
      }
      return
    }
    do {
      let db = AppDatabase.shared
      let id = try db.assistantID(forConversation: thread.id)
      let assistant = try db.assistants().first { $0.id == id }
      let provider =
        try db.provider(id: thread.providerID)
        ?? ProviderRecord(id: "", name: "", baseURL: "", model: "", createdAt: 0)
      let chat = ChatViewController(conversation: thread, provider: provider, assistant: assistant)
      chat.jumpTarget = messageID
      confirmSwitch { [weak self] in
        self?.navigationController?.setViewControllers([chat], animated: false)
      }
    } catch { notice("打开失败", error.localizedDescription) }
  }

  func pickAssistant() {
    var choices: [(String, () -> Void)] = []
    let available = ((try? AppDatabase.shared.assistants()) ?? []).filter { !$0.isArchived }
    if !available.contains(where: { $0.id == "default-assistant" }) {
      choices.append(
        (
          "默认助手",
          { [weak self] in
            self?.confirmSwitch { [weak self] in
              UserDefaults.standard.removeObject(forKey: "chat.assistant")
              self?.navigationController?.setViewControllers([Self.newChat()], animated: false)
            }
          }
        ))
    }
    choices += available.map { item in
      (item.name, { [weak self] in self?.startNew(assistant: item) })
    }
    choices.append(("助手设置", { [weak self] in self?.push(AssistantListViewController()) }))
    choose("选择助手", options: choices)
  }

  func studio() { push(ImageGenerationViewController()) }

  func editSystemPrompt() {
    let key = "chat.prompt." + conversation.id
    let editor = LongEditor(title: "会话系统提示词", text: UserDefaults.standard.string(forKey: key) ?? "")
    { text in
      UserDefaults.standard.set(text, forKey: key)
    }
    present(UINavigationController(rootViewController: editor), animated: true)
  }

  func inspectContext() {
    guard requireProvider() else { return }
    Task {
      do {
        let toolset = await AgentRuntime.buildToolset(
          assistantID: assistant?.id, conversationID: conversation.id,
          enableTools: ModelCapabilities.load(provider).tools)
        let summary = try AppDatabase.shared.conversationSummary(id: conversation.id)
        let context = [
          toolset.context, overridePrompt,
          summary.map {
            "Earlier conversation summary. Use it as context, and prefer newer messages if there is a conflict.\n\($0.summary)"
          },
        ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        var payload = try client.requestBody(
          provider: provider, turns: visibleTurns(cachedMessages, summary: summary),
          assistant: requestAssistant, additionalSystemContext: context, tools: toolset.tools,
          reasoning: UserDefaults.standard.string(forKey: "reasoning." + provider.id),
          search: useWebSearch)
        payload["model"] = provider.model
        let formatted = try JSONSerialization.data(
          withJSONObject: payload, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let viewer = TextPage(title: "查看对话上下文", text: String(decoding: formatted, as: UTF8.self))
        push(viewer)
      } catch { notice("读取上下文失败", error.localizedDescription) }
    }
  }

  func exportChat() {
    let body = cachedMessages.map {
      "## " + ($0.role == "user" ? ChatPreferences.nickname : infoByID[$0.id]?.model ?? $0.role)
        + "\n\n" + displayContent($0.content)
    }.joined(separator: "\n\n")
    guard !body.isEmpty else {
      notice("暂无可导出的消息")
      return
    }
    do {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(
        conversation.id + ".md")
      try ("# " + conversation.title + "\n\n" + body).write(
        to: url, atomically: true, encoding: .utf8)
      share([url])
    } catch { notice("导出失败", error.localizedDescription) }
  }

  func clearChat() {
    guard !busy else {
      notice("请先停止当前任务")
      return
    }
    confirm("清空当前聊天的全部消息？", button: "清空") { [weak self] in
      guard let self else { return }
      do {
        try AppDatabase.shared.removeMessages(self.cachedMessages, in: self.conversation.id)
        self.renderSavedMessages()
      } catch { self.notice("清空失败", error.localizedDescription) }
    }
  }
}
