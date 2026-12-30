import SnapKit
import UIKit

@MainActor
final class ChatDrawer: UIView, UITableViewDelegate, UITableViewDataSource {
  private weak var chat: ChatViewController?
  private let right: Bool
  private let sheet = UIView()
  private let dim = UIButton()
  private let list = UITableView(frame: .zero, style: .plain)
  private var sections: [ConversationIndex.RecentSection] = []
  private var draftsOnly = false
  private let firstHeading = UI.label("", 13, .medium, color: Ink.onSurfaceVariant)
  private let filter = UI.button("line.3.horizontal.decrease.circle", "筛选会话", id: "drawer.filter") {
  }
  private var index = ConversationIndex()
  private var selectedFolder: String?
  private var selectedTag: String?
  private let db = AppDatabase.shared
  private var offset: CGFloat { right ? sheet.bounds.width : -sheet.bounds.width }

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
    sheet.backgroundColor = Ink.surfaceBright
    sheet.layer.cornerCurve = .continuous
    sheet.layer.cornerRadius = 28
    sheet.layer.maskedCorners =
      right
      ? [.layerMinXMinYCorner, .layerMinXMaxYCorner] : [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
    sheet.clipsToBounds = true
    addSubview(sheet)
    sheet.snp.makeConstraints {
      $0.top.bottom.equalToSuperview()
      $0.width.equalTo(350).priority(999)
      $0.width.lessThanOrEqualToSuperview().offset(-36)
      if right { $0.trailing.equalToSuperview() } else { $0.leading.equalToSuperview() }
    }
    let swipe = UISwipeGestureRecognizer(target: self, action: #selector(dismissDrawer))
    swipe.direction = right ? .right : .left
    sheet.addGestureRecognizer(swipe)
    if right { buildTools() } else { buildChats() }
  }
  required init?(coder: NSCoder) { fatalError() }

  func show() {
    guard let parent = chat?.appWorkspace?.view ?? chat?.view else { return }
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
    let brand = UI.label("RikkaRs", 23, .bold)
    brand.accessibilityTraits = .header
    let logo = UIImageView(image: UIImage(named: "LaunchRabbit"))
    logo.contentMode = .scaleAspectFit
    logo.snp.makeConstraints {
      $0.width.equalTo(28)
      $0.height.equalTo(36)
    }
    let search = UI.button("magnifyingglass", "搜索聊天", id: "drawer.search") { [weak self] in
      self?.close { $0.push(GlobalSearchViewController()) }
    }
    let dismiss = UI.button("xmark", "关闭侧栏", id: "drawer.close", size: 16) { [weak self] in
      self?.close()
    }
    let header = UI.stack([logo, brand, search, dismiss], axis: .horizontal, spacing: 8)
    header.setCustomSpacing(0, after: search)
    header.isLayoutMarginsRelativeArrangement = true
    header.layoutMargins = .init(top: 6, left: 10, bottom: 8, right: 0)

    list.backgroundColor = .clear
    list.dataSource = self
    list.delegate = self
    list.separatorStyle = .none
    list.sectionHeaderTopPadding = 0
    list.showsVerticalScrollIndicator = false
    list.rowHeight = 48
    list.register(UITableViewCell.self, forCellReuseIdentifier: "thread")
    list.accessibilityIdentifier = "drawer.list"

    func shortcut(
      _ symbol: String, _ text: String, _ id: String, action: @escaping (ChatViewController) -> Void
    ) -> UIButton {
      var c = UIButton.Configuration.plain()
      c.title = text
      c.image = UI.icon(symbol, 18)
      c.imagePadding = 14
      c.baseForegroundColor = Ink.onSurface
      c.contentInsets = .init(top: 0, leading: 12, bottom: 0, trailing: 10)
      c.titleTextAttributesTransformer = .init { attrs in
        var copy = attrs
        copy.font = .systemFont(ofSize: 16, weight: .medium)
        return copy
      }
      let button = UIButton(
        configuration: c, primaryAction: UIAction { [weak self] _ in self?.close(action) })
      button.contentHorizontalAlignment = .leading
      button.accessibilityIdentifier = id
      button.snp.makeConstraints { $0.height.equalTo(46) }
      return button
    }
    let studio = shortcut("photo.on.rectangle.angled", "图像创作", "drawer.studio") { $0.studio() }
    let favorites = shortcut("heart", "消息收藏", "drawer.favorites") { $0.push(FavoritesPage()) }
    let history = shortcut("clock.arrow.circlepath", "聊天历史", "drawer.history") {
      $0.push(ConversationListViewController())
    }
    let line = UIView()
    line.backgroundColor = Ink.outlineVariant.withAlphaComponent(0.65)
    line.snp.makeConstraints { $0.height.equalTo(1) }
    filter.showsMenuAsPrimaryAction = true
    firstHeading.accessibilityTraits = .header
    firstHeading.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let filterRow = UI.stack([firstHeading, filter], axis: .horizontal)
    filterRow.isLayoutMarginsRelativeArrangement = true
    filterRow.layoutMargins = .init(top: 3, left: 12, bottom: 3, right: 0)
    let links = UI.stack([studio, favorites, history, line, filterRow], spacing: 0)
    links.setCustomSpacing(12, after: history)
    links.frame = CGRect(x: 0, y: 0, width: 320, height: 201)
    list.tableHeaderView = links

    let profile = UI.avatar(ChatPreferences.nickname, side: 34)
    profile.isUserInteractionEnabled = false
    let name = UI.label(ChatPreferences.nickname, 15, .semibold)
    name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let label = UI.stack([profile, name], axis: .horizontal, spacing: 8)
    label.isUserInteractionEnabled = false
    let edit = UIButton(type: .system)
    edit.accessibilityLabel = "编辑昵称，" + ChatPreferences.nickname
    edit.addSubview(label)
    label.snp.makeConstraints { $0.leading.trailing.centerY.equalToSuperview() }
    edit.snp.makeConstraints {
      $0.height.equalTo(44)
      $0.width.greaterThanOrEqualTo(50)
    }
    edit.addAction(
      UIAction { [weak self] _ in
        self?.close { chat in
          chat.ask("编辑昵称", value: ChatPreferences.nickname) { name in
            ChatPreferences.defaults.set(name, forKey: "profile.nickname")
            chat.renderSavedMessages()
            chat.openDrawer()
          }
        }
      }, for: .touchUpInside)
    let settings = UI.button("gearshape", "设置", id: "drawer.settings") { [weak self] in
      self?.close { $0.push(SettingsPage()) }
    }
    let identity = UI.stack([edit, settings], axis: .horizontal, spacing: 0)
    identity.isLayoutMarginsRelativeArrangement = true
    identity.layoutMargins = .init(top: 3, left: 8, bottom: 3, right: 2)
    identity.backgroundColor = Ink.surfaceContainerHigh
    identity.layer.cornerRadius = 25
    let create = UI.pill("新对话", symbol: "square.and.pencil") { [weak self] in
      self?.close { $0.newConversationTapped() }
    }
    create.accessibilityIdentifier = "drawer.new"
    create.configuration?.background.backgroundColor = Ink.primary
    create.configuration?.baseForegroundColor = Ink.onPrimary
    create.configuration?.background.strokeWidth = 0
    create.configuration?.background.cornerRadius = 25
    create.configuration?.image = UI.icon("square.and.pencil", 17)
    create.snp.makeConstraints {
      $0.height.equalTo(50)
      $0.width.equalTo(112)
    }
    let dock = UI.stack([identity, UIView(), create], axis: .horizontal, spacing: 6)
    let stack = UI.stack([header, list, dock], spacing: 0)
    stack.setCustomSpacing(10, after: list)
    sheet.addSubview(stack)
    stack.snp.makeConstraints {
      $0.edges.equalTo(sheet.safeAreaLayoutGuide).inset(
        UIEdgeInsets(top: 0, left: 14, bottom: 12, right: 14))
    }
    reload()
  }

  private func reload() {
    index = (try? db.conversationIndex()) ?? ConversationIndex()
    sections = index.recents(folder: selectedFolder, draftsOnly: draftsOnly) { item in
      self.selectedTag.map { ChatPreferences.strings("tags." + item.id).contains($0) } ?? true
    }
    let conditions = [selectedFolder, selectedTag, draftsOnly ? "草稿" : nil].compactMap { $0 }
      .joined(separator: " / ")
    firstHeading.text = (sections.first?.title ?? "最近对话") + (filtered ? " · " + conditions : "")
    filter.tintColor = filtered ? Ink.primary : Ink.onSurfaceVariant
    filter.setImage(
      UI.icon(
        filtered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"),
      for: .normal)
    filter.menu = filterMenu()
    if sections.isEmpty {
      list.tableFooterView = UI.emptyState(
        "bubble.left.and.bubble.right", filtered ? "没有符合条件的对话" : "暂无对话",
        filtered ? "可在筛选菜单中重置条件" : "点下方「新对话」开始聊天")
      list.tableFooterView?.frame.size.height = 190
    } else {
      list.tableFooterView = nil
    }
    list.reloadData()
  }

  private var filtered: Bool { selectedFolder != nil || selectedTag != nil || draftsOnly }

  private func filterMenu() -> UIMenu {
    let names = Set(((try? db.folderNames()) ?? []) + ChatPreferences.strings("emptyFolders"))
      .sorted()
    var folders = names.map { name in
      UIAction(title: name, image: UI.icon("folder"), state: selectedFolder == name ? .on : .off) {
        [weak self] _ in
        guard let self else { return }
        self.selectedFolder = self.selectedFolder == name ? nil : name
        self.reload()
      }
    }
    folders.append(
      UIAction(title: "新建文件夹", image: UI.icon("folder.badge.plus")) { [weak self] _ in
        self?.manageFolder(nil)
      })
    if let selectedFolder {
      folders.append(
        UIAction(title: "重命名", image: UI.icon("pencil")) { [weak self] _ in
          self?.manageFolder(selectedFolder)
        })
      folders.append(
        UIAction(title: "删除文件夹", image: UI.icon("trash"), attributes: .destructive) {
          [weak self] _ in
          self?.manageFolder(selectedFolder, delete: true)
        })
    }
    var tags = ChatPreferences.strings("chat.tags").map { tag in
      UIAction(title: tag, state: selectedTag == tag ? .on : .off) { [weak self] _ in
        guard let self else { return }
        self.selectedTag = self.selectedTag == tag ? nil : tag
        self.reload()
      }
    }
    tags.append(
      UIAction(title: "管理标签", image: UI.icon("tag")) { [weak self] _ in
        self?.close { $0.push(TagPage()) }
      })
    return UIMenu(children: [
      UIAction(
        title: "全部会话", image: UI.icon("bubble.left.and.bubble.right"), state: filtered ? .off : .on
      ) { [weak self] _ in
        self?.selectedFolder = nil
        self?.selectedTag = nil
        self?.draftsOnly = false
        self?.reload()
      },
      UIAction(title: "仅看草稿", image: UI.icon("pencil.line"), state: draftsOnly ? .on : .off) {
        [weak self] _ in
        self?.draftsOnly.toggle()
        self?.reload()
      },
      UIMenu(title: selectedFolder ?? "文件夹", image: UI.icon("folder"), children: folders),
      UIMenu(title: selectedTag ?? "标签", image: UI.icon("tag"), children: tags),
    ])
  }

  func numberOfSections(in tableView: UITableView) -> Int { max(1, sections.count) }

  func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
    section == 0 ? .leastNormalMagnitude : 36
  }

  func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
    guard section > 0 else { return nil }
    let label = UI.label(sections[section].title, 13, .medium, color: Ink.onSurfaceVariant)
    label.accessibilityTraits = .header
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let header = UI.stack([label], axis: .horizontal)
    header.backgroundColor = Ink.surfaceBright
    header.isLayoutMarginsRelativeArrangement = true
    header.layoutMargins = .init(top: 0, left: 12, bottom: 0, right: 0)
    return header
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    sections.isEmpty ? 0 : sections[section].rows.count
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

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "thread", for: indexPath)
    let thread = sections[indexPath.section].rows[indexPath.row]
    let selected = thread.id == chat?.conversation.id
    let pinned = index.pinned.contains(thread.id)
    let tags = ChatPreferences.strings("tags." + thread.id)
    var content = cell.defaultContentConfiguration()
    content.text = (index.drafts.contains(thread.id) ? "草稿 · " : "") + thread.title
    content.textProperties.font = .systemFont(ofSize: 15, weight: selected ? .semibold : .regular)
    content.textProperties.numberOfLines = 1
    cell.accessibilityIdentifier = "drawer.thread." + thread.id
    content.directionalLayoutMargins = .init(top: 4, leading: 12, bottom: 4, trailing: 10)
    content.textProperties.color = selected ? Ink.onPrimaryContainer : Ink.onSurface
    content.secondaryTextProperties.numberOfLines = 1
    content.secondaryTextProperties.font = .systemFont(ofSize: 12)
    content.secondaryTextProperties.color = Ink.onSurfaceVariant
    content.image = UI.icon(pinned ? "pin.fill" : selected ? "bubble.left.fill" : "bubble.left", 15)
    content.imageProperties.tintColor = selected || pinned ? Ink.primary : Ink.outline
    content.imageToTextPadding = 12
    if !tags.isEmpty { content.secondaryText = tags.joined(separator: "  ·  ") }
    cell.contentConfiguration = content
    var background = UIBackgroundConfiguration.clear()
    background.backgroundColor = selected ? Ink.primaryContainer : .clear
    background.backgroundInsets = .init(top: 2, leading: 0, bottom: 2, trailing: 0)
    background.cornerRadius = 14
    cell.backgroundConfiguration = background
    return cell
  }

  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    let thread = sections[indexPath.section].rows[indexPath.row]
    close { $0.openThread(thread) }
  }

  func tableView(
    _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
  ) -> UIContextMenuConfiguration? {
    let item = sections[indexPath.section].rows[indexPath.row]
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
      let delete = UIAction(title: "移入回收站", image: UI.icon("trash"), attributes: .destructive) {
        _ in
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
    let stack = UI.stack(spacing: 4)
    let close = UI.button("xmark", "关闭侧栏", size: 16) { [weak self] in self?.close() }
    stack.addArrangedSubview(UI.stack([UI.label("对话工具", 22, .bold), close], axis: .horizontal))
    func group(_ name: String) {
      let caption = UI.label(name, 13, .medium, color: Ink.onSurfaceVariant)
      stack.setCustomSpacing(18, after: stack.arrangedSubviews.last!)
      stack.addArrangedSubview(caption)
    }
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
      let row = UI.row(
        icon, title, detail: detail, tint: icon == "trash" ? .systemRed : Ink.primary
      ) { [weak self] in self?.close(action) }
      row.layer.cornerRadius = 15
      stack.addArrangedSubview(row)
    }
    group("记忆与上下文")
    entry("tablecells", "对话记忆表", "查看并管理结构化记忆表") { $0.push(StructuredMemoryTablesViewController()) }
    entry("viewfinder", "查看对话上下文", "预览下一次模型请求的消息与工具") { $0.inspectContext() }
    entry("arrow.triangle.branch", "Git 状态", "选择已授权的工作区") {
      $0.push(WorkspaceLibraryViewController())
    }
    entry("text.bubble", "会话系统提示词") { $0.editSystemPrompt() }
    entry("arrow.down.right.and.arrow.up.left", "压缩上下文") { $0.compressionOptions() }
    group("会话操作")
    entry("point.topleft.down.to.point.bottomright.curvepath", "创建分支") { $0.createBranch() }
    entry("speaker.wave.2", "朗读最新回复") { $0.speakLatestReply() }
    entry("square.and.arrow.up", "导出对话") { $0.exportChat() }
    entry("trash", "清空消息") { $0.clearChat() }
  }
}

extension ChatViewController {
  func openThread(_ thread: ConversationRecord, messageID: String? = nil) {
    if conversation.id == thread.id {
      if navigationController?.topViewController === self && viewIfLoaded?.window != nil {
        if let messageID, let index = cachedMessages.firstIndex(where: { $0.id == messageID }) {
          jump(to: index)
        }
      } else {
        jumpTarget = messageID
        if let appWorkspace {
          appWorkspace.showChat()
        } else {
          navigationController?.popToViewController(self, animated: true)
        }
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
        self?.showChat(chat)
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
              self?.showChat(Self.newChat())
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

  func studio(copyDraft: Bool = false) {
    let studio = ImageGenerationViewController()
    if copyDraft {
      studio.initialPrompt = inputViewBox.text
      studio.initialImages = pendingImages
    }
    if provider.isImageModel { studio.initialModel = provider }
    push(studio)
  }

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
