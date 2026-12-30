import SnapKit
import UIKit

@MainActor
final class ConversationListViewController: UIViewController, UITableViewDataSource,
  UITableViewDelegate
{
  private let tableView = UITableView(frame: .zero, style: .plain)
  private let scopeControl = UISegmentedControl(items: ["会话", "已归档", "回收站"])
  private var conversations: [ConversationRecord] = []
  private var archivedConversationIDs = Set<String>()
  private var selectedFolder: String?
  private var folderByID: [String: String] = [:]
  private var deletedAt: [String: Double] = [:]
  private var selected = Set<String>()
  private var selecting = false
  private var inTrash: Bool { scopeControl.selectedSegmentIndex == 2 }
  private let summary = UI.label("", 13, color: Ink.onSurfaceVariant, lines: 2)
  private let empty = UI.label("", 16, color: Ink.onSurfaceVariant, lines: 0)
  private let actions = UI.stack(axis: .horizontal)
  private let db = AppDatabase.shared
  private var root: ChatViewController? {
    navigationController?.viewControllers.first as? ChatViewController
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Ink.surfaceContainer
    empty.textAlignment = .center
    tableView.backgroundView = empty
    actions.distribution = .fillEqually
    scopeControl.accessibilityIdentifier = "history.scope"
    tableView.separatorStyle = .none
    tableView.backgroundColor = .clear
    scopeControl.selectedSegmentTintColor = Ink.primaryContainer
    scopeControl.selectedSegmentIndex = 0
    scopeControl.addTarget(self, action: #selector(scopeChanged), for: .valueChanged)
    tableView.dataSource = self
    tableView.delegate = self
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: "ConversationCell")
    let column = UI.stack([scopeControl, summary, tableView, actions], spacing: 10)
    view.addSubview(column)
    column.snp.makeConstraints {
      $0.top.bottom.equalTo(view.safeAreaLayoutGuide).inset(8)
      $0.leading.trailing.equalTo(view.safeAreaLayoutGuide).inset(16)
    }
    summary.setContentCompressionResistancePriority(.required, for: .vertical)
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    reloadConversations()
  }

  private func reloadConversations() {
    do {
      let metadata = try db.conversationMetadata()
      let pinned = Set(ChatPreferences.strings("chat.pinned"))
      folderByID = [:]
      metadata.forEach { folderByID[$0.conversationID] = $0.folderName }
      archivedConversationIDs = Set(metadata.filter(\.isArchived).map(\.conversationID))
      deletedAt = inTrash ? try db.trashDates() : [:]
      conversations = try db.conversations(inTrash: inTrash)
      if !inTrash {
        conversations = conversations.filter { item in
          archivedConversationIDs.contains(item.id) == (scopeControl.selectedSegmentIndex == 1)
            && (selectedFolder == nil || (folderByID[item.id] ?? "") == selectedFolder)
        }.sorted { a, b in
          if pinned.contains(a.id) != pinned.contains(b.id) { return pinned.contains(a.id) }
          return a.createdAt > b.createdAt
        }
      }
    } catch {
      conversations = []
      showError("读取会话失败：\(error.localizedDescription)")
    }
    selected.formIntersection(conversations.map(\.id))
    updateControls()
    tableView.reloadData()
  }

  private func updateControls() {
    let count = conversations.count
    title = selecting ? "已选 \(selected.count) 项" : "聊天历史"
    let folder = selectedFolder.map { $0.isEmpty ? "未分类" : $0 } ?? "全部文件夹"
    summary.text = inTrash ? "\(count) 个会话 · 手动清空前保留，不包含在备份中" : "\(folder) · \(count) 个会话"
    empty.text = ["暂无会话", "暂无归档会话", "回收站为空"][scopeControl.selectedSegmentIndex]
    empty.isHidden = count > 0
    actions.isHidden = !selecting
    actions.arrangedSubviews.forEach { $0.removeFromSuperview() }
    scopeControl.isEnabled = !selecting
    let toggle = UIBarButtonItem(title: selecting ? "取消" : "选择", style: .plain,
                                 target: self, action: #selector(toggleSelection))
    toggle.accessibilityIdentifier = "history.select"
    toggle.isEnabled = selecting || count > 0
    if selecting {
      let all = UIBarButtonItem(title: selected.count == count ? "全不选" : "全选", style: .plain,
                                target: self, action: #selector(toggleAllVisible))
      navigationItem.rightBarButtonItems = [toggle, all]
      if inTrash {
        addAction("恢复") { [weak self] in self?.applySelection(.restore) }
        addAction("永久删除", destructive: true) { [weak self] in self?.confirmRemoval() }
      } else {
        let archived = scopeControl.selectedSegmentIndex == 1
        addAction(archived ? "取消归档" : "归档") { [weak self] in self?.applySelection(.archive(!archived)) }
        addAction("移动") { [weak self] in self?.moveSelection() }
        addAction("回收站", destructive: true) { [weak self] in self?.confirmRemoval() }
      }
    } else if inTrash {
      let clear = UIBarButtonItem(title: "清空", style: .plain, target: self, action: #selector(emptyTrash))
      clear.tintColor = .systemRed
      clear.isEnabled = count > 0
      navigationItem.rightBarButtonItems = [toggle, clear]
    } else {
      let search = UIBarButtonItem(image: UI.icon("magnifyingglass"),
        primaryAction: UIAction { [weak self] _ in self?.push(GlobalSearchViewController()) })
      let folders = UIBarButtonItem(image: UI.icon(selectedFolder == nil ? "folder" : "folder.fill"),
        style: .plain, target: self, action: #selector(chooseFolder))
      search.accessibilityLabel = "搜索消息"
      folders.accessibilityLabel = "文件夹"
      navigationItem.rightBarButtonItems = [toggle, search, folders]
    }
  }

  private func addAction(_ title: String, destructive: Bool = false, action: @escaping () -> Void) {
    let button = UI.pill(title, selected: !destructive, action: action)
    if destructive { button.configuration?.baseForegroundColor = .systemRed }
    button.accessibilityIdentifier = "history.action." + title
    button.isEnabled = !selected.isEmpty
    button.snp.makeConstraints { $0.height.equalTo(46).priority(999) }
    actions.addArrangedSubview(button)
  }

  @objc private func toggleSelection() {
    selecting.toggle()
    selected.removeAll()
    updateControls()
    tableView.reloadData()
  }

  @objc private func toggleAllVisible() {
    selected = selected.count == conversations.count ? [] : Set(conversations.map(\.id))
    updateControls()
    tableView.reloadData()
  }

  @objc private func scopeChanged() {
    selectedFolder = nil
    reloadConversations()
  }

  private func folderNames() -> [String] {
    Set(((try? db.folderNames()) ?? []) + ChatPreferences.strings("emptyFolders")).sorted()
  }

  @objc private func chooseFolder() {
    let folders = folderNames()
    let alert = UIAlertController(title: "筛选文件夹", message: nil, preferredStyle: .actionSheet)
    alert.addAction(
      UIAlertAction(title: "全部会话", style: .default) { [weak self] _ in
        self?.selectedFolder = nil
        self?.reloadConversations()
      })
    alert.addAction(
      UIAlertAction(title: "未分类", style: .default) { [weak self] _ in
        self?.selectedFolder = ""
        self?.reloadConversations()
      })
    folders.forEach { name in
      alert.addAction(
        UIAlertAction(title: name, style: .default) { [weak self] _ in
          self?.selectedFolder = name
          self?.reloadConversations()
        })
    }
    alert.addAction(
      UIAlertAction(title: "管理文件夹…", style: .default) { [weak self] _ in self?.manageFolders() })
    alert.addAction(UIAlertAction(title: "取消", style: .cancel))
    if let popover = alert.popoverPresentationController {
      popover.barButtonItem = navigationItem.rightBarButtonItems?.last
    }
    present(alert, animated: true)
  }

  private func manageFolders() {
    let folders = folderNames()
    guard !folders.isEmpty else {
      showError("还没有文件夹。可在会话菜单中创建文件夹。")
      return
    }
    let menu = UIAlertController(
      title: "管理文件夹", message: "删除文件夹会将其中的会话移到未分类。", preferredStyle: .actionSheet)
    for folder in folders {
      menu.addAction(
        UIAlertAction(title: "重命名「\(folder)」", style: .default) { [weak self] _ in
          self?.renameFolder(folder)
        })
      menu.addAction(
        UIAlertAction(title: "删除「\(folder)」", style: .destructive) { [weak self] _ in
          self?.confirmDeleteFolder(folder)
        })
    }
    menu.addAction(UIAlertAction(title: "取消", style: .cancel))
    if let popover = menu.popoverPresentationController {
      popover.barButtonItem = navigationItem.rightBarButtonItems?.last
    }
    present(menu, animated: true)
  }

  private func renameFolder(_ oldName: String) {
    let alert = UIAlertController(title: "重命名文件夹", message: nil, preferredStyle: .alert)
    alert.addTextField { $0.text = oldName }
    alert.addAction(UIAlertAction(title: "取消", style: .cancel))
    alert.addAction(
      UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
        guard let self, let name = alert?.textFields?.first?.text else { return }
        do {
          let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
          try AppDatabase.shared.renameFolder(oldName, to: name)
          var stored = Set(ChatPreferences.strings("emptyFolders"))
          if stored.remove(oldName) != nil {
            stored.insert(name)
            ChatPreferences.defaults.set(stored.sorted(), forKey: "emptyFolders")
          }
          if self.selectedFolder == oldName { self.selectedFolder = name }
          self.reloadConversations()
        } catch { self.showError("重命名失败：\(error.localizedDescription)") }
      })
    present(alert, animated: true)
  }

  private func confirmDeleteFolder(_ name: String) {
    let alert = UIAlertController(
      title: "删除文件夹？", message: "文件夹中的会话会保留并移到未分类。", preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "取消", style: .cancel))
    alert.addAction(
      UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
        do {
          try AppDatabase.shared.deleteFolder(name)
          ChatPreferences.defaults.set(ChatPreferences.strings("emptyFolders").filter { $0 != name }, forKey: "emptyFolders")
          if self?.selectedFolder == name { self?.selectedFolder = nil }
          self?.reloadConversations()
        } catch { self?.showError("删除失败：\(error.localizedDescription)") }
      })
    present(alert, animated: true)
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    conversations.count
  }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "ConversationCell", for: indexPath)
    var content = cell.defaultContentConfiguration()
    content.text = conversations[indexPath.row].title
    let item = conversations[indexPath.row]
    let date = Date(timeIntervalSince1970: deletedAt[item.id] ?? item.createdAt).formatted(
      date: .abbreviated, time: .shortened)
    let folder = folderByID[item.id]
    let location = folder.map { " · " + $0 } ?? ""
    let archive = archivedConversationIDs.contains(item.id) ? " · 已归档" : ""
    content.secondaryText = inTrash ? "移入于 " + date + archive + location : date + location
    content.secondaryTextProperties.numberOfLines = 2
    content.textProperties.font = .systemFont(ofSize: 16, weight: .medium)
    content.textProperties.numberOfLines = 2
    content.textProperties.color = Ink.onSurface
    content.secondaryTextProperties.color = Ink.onSurfaceVariant
    content.directionalLayoutMargins = .init(top: 20, leading: 16, bottom: 20, trailing: 8)
    let pinned = ChatPreferences.strings("chat.pinned").contains(item.id)
    cell.accessoryView = nil
    cell.accessibilityIdentifier = "history.thread." + item.id
    cell.accessibilityTraits = selecting && selected.contains(item.id) ? [.selected, .button] : .button
    if selecting {
      content.image = UI.icon(selected.contains(item.id) ? "checkmark.circle.fill" : "circle", 22)
      content.imageProperties.tintColor = Ink.primary
    } else if pinned { content.image = UI.icon("pin.fill", 14) }
    cell.contentConfiguration = content
    cell.backgroundConfiguration = UI.listCard()
    if selecting { return cell }
    if inTrash {
      let restore = UI.button("arrow.uturn.backward", "恢复", side: 44) { [weak self] in
        self?.apply([item.id], .restore)
      }
      restore.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
      cell.accessoryView = restore
      return cell
    }
    let button = UI.button(pinned ? "pin.slash" : "pin", pinned ? "取消置顶" : "置顶", side: 40) {
      [weak self] in
      ChatPreferences.toggle("chat.pinned", item.id)
      self?.reloadConversations()
    }
    button.frame = CGRect(x: 0, y: 0, width: 40, height: 40)
    cell.accessoryView = button
    return cell
  }

  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    let conversation = conversations[indexPath.row]
    if selecting {
      if !selected.insert(conversation.id).inserted { selected.remove(conversation.id) }
      updateControls()
      tableView.reloadRows(at: [indexPath], with: .none)
    } else if inTrash {
      choose(conversation.title, options: [
        ("恢复", { [weak self] in self?.apply([conversation.id], .restore) }),
        ("永久删除…", { [weak self] in self?.confirmRemoval([conversation.id]) })
      ], at: tableView.cellForRow(at: indexPath))
    } else {
      root?.openThread(conversation)
    }
  }

  func tableView(
    _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    let conversation = conversations[indexPath.row]
    guard !selecting else { return nil }
    if inTrash {
      let purge = UIContextualAction(style: .destructive, title: "永久删除") { [weak self] _, _, done in
        done(true)
        self?.confirmRemoval([conversation.id])
      }
      let configuration = UISwipeActionsConfiguration(actions: [purge])
      configuration.performsFirstActionWithFullSwipe = false
      return configuration
    }
    let rename = UIContextualAction(style: .normal, title: "重命名") { [weak self] _, _, completion in
      completion(true)
      self?.rename(conversation)
    }
    rename.backgroundColor = .systemBlue
    let delete = UIContextualAction(style: .destructive, title: "回收站") {
      [weak self] _, _, completion in
      completion(true)
      self?.confirmRemoval([conversation.id])
    }
    return UISwipeActionsConfiguration(actions: [delete, rename])
  }

  func tableView(
    _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
  ) -> UIContextMenuConfiguration? {
    let conversation = conversations[indexPath.row]
    guard !selecting, !inTrash else { return nil }
    let isArchived = archivedConversationIDs.contains(conversation.id)
    return UIContextMenuConfiguration(identifier: conversation.id as NSString, previewProvider: nil)
    { [weak self] _ in
      let archiveTitle = isArchived ? "移出归档" : "归档"
      let archiveSymbol = isArchived ? "tray.and.arrow.up" : "archivebox"
      let archive = UIAction(title: archiveTitle, image: UIImage(systemName: archiveSymbol)) { _ in
        do {
          try AppDatabase.shared.setArchived(!isArchived, conversationID: conversation.id)
          self?.reloadConversations()
        } catch {
          self?.showError("更新归档状态失败：\(error.localizedDescription)")
        }
      }
      let rename = UIAction(title: "重命名", image: UIImage(systemName: "pencil")) { _ in
        self?.rename(conversation)
      }
      let delete = UIAction(
        title: "移入回收站", image: UIImage(systemName: "trash"), attributes: .destructive
      ) { _ in
        self?.confirmRemoval([conversation.id])
      }
      let folderNames = self?.folderNames() ?? []
      let folderActions = folderNames.map { name in
        UIAction(title: name, image: UIImage(systemName: "folder")) { _ in
          do {
            try AppDatabase.shared.setFolder(name, conversationID: conversation.id)
            self?.reloadConversations()
          } catch { self?.showError("移动会话失败：\(error.localizedDescription)") }
        }
      }
      let createFolder = UIAction(title: "新建文件夹…", image: UIImage(systemName: "folder.badge.plus"))
      { _ in self?.createFolder(for: conversation) }
      let folderMenu = UIMenu(
        title: "移动到文件夹", image: UIImage(systemName: "folder"),
        children: folderActions + [createFolder])
      var actions: [UIMenuElement] = [archive, rename, folderMenu]
      let currentFolder = (try? AppDatabase.shared.conversationMetadata())?.first {
        $0.conversationID == conversation.id
      }?.folderName
      if currentFolder != nil {
        actions.append(
          UIAction(title: "移出文件夹", image: UIImage(systemName: "folder.badge.minus")) { _ in
            do {
              try AppDatabase.shared.setFolder(nil, conversationID: conversation.id)
              self?.reloadConversations()
            } catch { self?.showError("更新文件夹失败：\(error.localizedDescription)") }
          })
      }
      actions.append(delete)
      return UIMenu(children: actions)
    }
  }

  private func createFolder(for conversation: ConversationRecord) {
    let alert = UIAlertController(title: "新建文件夹", message: nil, preferredStyle: .alert)
    alert.addTextField {
      $0.placeholder = "文件夹名称"
      $0.autocapitalizationType = .words
    }
    alert.addAction(UIAlertAction(title: "取消", style: .cancel))
    alert.addAction(
      UIAlertAction(title: "创建并移动", style: .default) { [weak self, weak alert] _ in
        guard let self,
          let name = alert?.textFields?.first?.text?.trimmingCharacters(
            in: .whitespacesAndNewlines), !name.isEmpty
        else { return }
        do {
          try AppDatabase.shared.setFolder(name, conversationID: conversation.id)
          self.reloadConversations()
        } catch { self.showError("创建文件夹失败：\(error.localizedDescription)") }
      })
    present(alert, animated: true)
  }

  private func rename(_ conversation: ConversationRecord) {
    let alert = UIAlertController(title: "重命名会话", message: nil, preferredStyle: .alert)
    alert.addTextField {
      $0.text = conversation.title
      $0.clearButtonMode = .whileEditing
    }
    alert.addAction(UIAlertAction(title: "取消", style: .cancel))
    alert.addAction(
      UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
        guard let self,
          let title = alert?.textFields?.first?.text?.trimmingCharacters(
            in: .whitespacesAndNewlines),
          !title.isEmpty
        else { return }
        var updated = conversation
        updated.title = title
        do {
          try AppDatabase.shared.save(updated)
          self.reloadConversations()
        } catch {
          self.showError("重命名失败：\(error.localizedDescription)")
        }
      })
    present(alert, animated: true)
  }

  private func moveSelection() {
    var choices: [(String, () -> Void)] = [
      ("未分类", { [weak self] in self?.applySelection(.folder(nil)) }),
      ("新建文件夹…", { [weak self] in
        self?.ask("新建文件夹", hint: "文件夹名称") { [weak self] name in
          self?.applySelection(.folder(name))
        }
      })
    ]
    for name in folderNames() {
      choices.append((name, { [weak self] in self?.applySelection(.folder(name)) }))
    }
    choose("移动到文件夹", options: choices, at: actions)
  }

  @objc private func emptyTrash() {
    confirmRemoval(Set(conversations.map(\.id)))
  }

  private func confirmRemoval(_ ids: Set<String>? = nil) {
    let targets = ids ?? selected
    let permanent = inTrash
    let verb = permanent ? "永久删除" : "移入回收站"
    let title = permanent ? "永久删除 \(targets.count) 个会话？" : "将 \(targets.count) 个会话移入回收站？"
    let detail = permanent ? "消息、附件、收藏和草稿都将删除，此操作无法撤销。" : "可在聊天历史的回收站中恢复。"
    confirm(title, detail: detail, button: verb) { [weak self] in
      self?.apply(targets, permanent ? .purge : .trash)
    }
  }

  private func applySelection(_ change: AppDatabase.ConversationChange) {
    apply(selected, change)
  }

  private func apply(_ ids: Set<String>, _ change: AppDatabase.ConversationChange) {
    var replaceChat = false
    if case .trash = change, let current = root, ids.contains(current.conversation.id) {
      guard !current.busy else { notice("请先停止当前任务"); return }
      replaceChat = true
    }
    do {
      try db.changeConversations(ids, change)
      if replaceChat, let nav = navigationController {
        nav.setViewControllers([ChatViewController.newChat()] + Array(nav.viewControllers.dropFirst()), animated: false)
      }
      selecting = false
      selected.removeAll()
    } catch { showError(error.localizedDescription) }
    reloadConversations()
  }

  private func showError(_ message: String) { notice("操作失败", message) }
}
