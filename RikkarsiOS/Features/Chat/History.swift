import SnapKit
import UIKit

@MainActor
final class ConversationListViewController: UIViewController, UITableViewDataSource,
  UITableViewDelegate
{
  private let tableView = UITableView(frame: .zero, style: .plain)
  private let scopeControl = UISegmentedControl(items: ["会话", "已归档"])
  private var conversations: [ConversationRecord] = []
  private var archivedConversationIDs = Set<String>()
  private var selectedFolder: String?
  private var pendingDeletion: ConversationRecord?
  private var deletionTask: Task<Void, Never>?
  private var banner: UIView?
  private var folderByID: [String: String] = [:]

  override func viewDidLoad() {
    super.viewDidLoad()
    title = "聊天历史"
    view.backgroundColor = Ink.surfaceContainer
    navigationItem.rightBarButtonItems = [
      UIBarButtonItem(
        image: UI.icon("trash"), primaryAction: UIAction { [weak self] _ in self?.deleteAll() }),
      UIBarButtonItem(
        image: UI.icon("magnifyingglass"),
        primaryAction: UIAction { [weak self] _ in self?.push(GlobalSearchViewController()) }),
      UIBarButtonItem(
        image: UI.icon("folder"), style: .plain, target: self, action: #selector(chooseFolder)),
    ]
    navigationItem.rightBarButtonItems?[0].accessibilityLabel = "删除全部对话"
    navigationItem.rightBarButtonItems?[1].accessibilityLabel = "搜索消息"
    navigationItem.rightBarButtonItems?[2].accessibilityLabel = "文件夹"
    tableView.separatorStyle = .none
    tableView.backgroundColor = .clear
    scopeControl.selectedSegmentTintColor = Ink.primaryContainer
    scopeControl.selectedSegmentIndex = 0
    scopeControl.addTarget(self, action: #selector(scopeChanged), for: .valueChanged)
    tableView.dataSource = self
    tableView.delegate = self
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: "ConversationCell")
    view.addSubview(scopeControl)
    view.addSubview(tableView)
    scopeControl.snp.makeConstraints {
      $0.top.equalTo(view.safeAreaLayoutGuide).offset(8)
      $0.leading.trailing.equalTo(view.layoutMarginsGuide)
    }
    tableView.snp.makeConstraints {
      $0.top.equalTo(scopeControl.snp.bottom).offset(8)
      $0.leading.trailing.equalTo(view.safeAreaLayoutGuide).inset(16)
      $0.bottom.equalTo(view.safeAreaLayoutGuide)
    }
    reloadConversations()
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    reloadConversations()
  }

  private func reloadConversations() {
    do {
      let metadata = try AppDatabase.shared.conversationMetadata()
      let pinned = Set(ChatPreferences.strings("chat.pinned"))
      folderByID = [:]
      metadata.forEach { folderByID[$0.conversationID] = $0.folderName }
      archivedConversationIDs = Set(metadata.filter(\.isArchived).map(\.conversationID))
      conversations = try AppDatabase.shared.conversations().filter { conversation in
        conversation.id != self.pendingDeletion?.id
          && archivedConversationIDs.contains(conversation.id)
            == (scopeControl.selectedSegmentIndex == 1)
          && (selectedFolder == nil
            || (selectedFolder == ""
              ? metadata.first { $0.conversationID == conversation.id }?.folderName == nil
              : metadata.first { $0.conversationID == conversation.id }?.folderName
                == selectedFolder))
      }.sorted { a, b in
        if pinned.contains(a.id) != pinned.contains(b.id) { return pinned.contains(a.id) }
        return a.createdAt > b.createdAt
      }
    } catch {
      conversations = []
      showError("读取会话失败：\(error.localizedDescription)")
    }
    tableView.reloadData()
  }

  @objc private func scopeChanged() {
    title = scopeControl.selectedSegmentIndex == 0 ? "聊天历史" : "已归档"
    reloadConversations()
  }

  @objc private func chooseFolder() {
    let folders = (try? AppDatabase.shared.folderNames()) ?? []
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
      popover.barButtonItem = navigationItem.rightBarButtonItem
    }
    present(alert, animated: true)
  }

  private func manageFolders() {
    let folders = (try? AppDatabase.shared.folderNames()) ?? []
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
      popover.barButtonItem = navigationItem.rightBarButtonItem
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
          try AppDatabase.shared.renameFolder(oldName, to: name)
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
    let date = Date(timeIntervalSince1970: item.createdAt).formatted(
      date: .abbreviated, time: .shortened)
    let folder = folderByID[item.id]
    content.secondaryText = folder.map { "\(date) · 📁 \($0)" } ?? date
    content.textProperties.font = .systemFont(ofSize: 16, weight: .medium)
    content.textProperties.numberOfLines = 2
    content.textProperties.color = Ink.onSurface
    content.secondaryTextProperties.color = Ink.onSurfaceVariant
    content.directionalLayoutMargins = .init(top: 20, leading: 16, bottom: 20, trailing: 8)
    let pinned = ChatPreferences.strings("chat.pinned").contains(item.id)
    if pinned { content.image = UI.icon("pin.fill", 14) }
    cell.contentConfiguration = content
    cell.backgroundConfiguration = UI.listCard()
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
    (navigationController?.viewControllers.first as? ChatViewController)?.openThread(conversation)
  }

  func tableView(
    _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    let conversation = conversations[indexPath.row]
    let rename = UIContextualAction(style: .normal, title: "重命名") { [weak self] _, _, completion in
      completion(true)
      self?.rename(conversation)
    }
    rename.backgroundColor = .systemBlue
    let delete = UIContextualAction(style: .destructive, title: "删除") {
      [weak self] _, _, completion in
      completion(true)
      self?.confirmDelete(conversation)
    }
    return UISwipeActionsConfiguration(actions: [delete, rename])
  }

  func tableView(
    _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
  ) -> UIContextMenuConfiguration? {
    let conversation = conversations[indexPath.row]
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
        title: "删除", image: UIImage(systemName: "trash"), attributes: .destructive
      ) { _ in
        self?.confirmDelete(conversation)
      }
      let folderNames = (try? AppDatabase.shared.folderNames()) ?? []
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

  private func confirmDelete(_ conversation: ConversationRecord) {
    let root = navigationController?.viewControllers.first as? ChatViewController
    let deletingCurrent = root?.conversation.id == conversation.id
    if deletingCurrent && root?.busy == true {
      notice("请先停止当前任务")
      return
    }
    commitDelete()
    pendingDeletion = conversation
    reloadConversations()
    let undo = UI.pill("撤销", selected: true) { [weak self] in
      self?.cancelDelete()
      self?.reloadConversations()
    }
    let row = UI.stack([UI.label("会话已删除", 15, color: Ink.surface), undo], axis: .horizontal)
    row.isLayoutMarginsRelativeArrangement = true
    row.layoutMargins = .init(top: 9, left: 16, bottom: 9, right: 10)
    row.backgroundColor = Ink.onSurface
    row.layer.cornerRadius = 14
    view.addSubview(row)
    row.snp.makeConstraints {
      $0.leading.trailing.bottom.equalTo(view.safeAreaLayoutGuide).inset(16)
    }
    banner = row
    deletionTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 6_000_000_000)
      if !Task.isCancelled { self?.commitDelete() }
    }
  }

  private func cancelDelete() {
    deletionTask?.cancel()
    deletionTask = nil
    pendingDeletion = nil
    banner?.removeFromSuperview()
    banner = nil
  }

  private func commitDelete(replaceRoot: Bool = true) {
    guard let item = pendingDeletion else { return }
    cancelDelete()
    do {
      try AppDatabase.shared.deleteConversation(id: item.id)
      if replaceRoot, let nav = navigationController,
        (nav.viewControllers.first as? ChatViewController)?.conversation.id == item.id
      {
        nav.setViewControllers(
          [ChatViewController.newChat()] + Array(nav.viewControllers.dropFirst()), animated: false)
      }
    } catch {
      reloadConversations()
      showError(error.localizedDescription)
    }
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    if pendingDeletion != nil { commitDelete(replaceRoot: false) }
  }

  private func deleteAll() {
    let root = navigationController?.viewControllers.first as? ChatViewController
    guard root?.busy != true else {
      notice("请先停止当前任务")
      return
    }
    confirm("删除全部对话", detail: "确定要删除所有对话吗？此操作无法撤销。", button: "删除") { [weak self] in
      guard let self else { return }
      self.cancelDelete()
      do {
        try AppDatabase.shared.deleteAllConversations()
        if root?.isPersisted == true {
          self.navigationController?.setViewControllers(
            [ChatViewController.newChat(), self], animated: false)
        }
        self.reloadConversations()
      } catch { self.showError(error.localizedDescription) }
    }
  }

  private func showError(_ message: String) {
    let alert = UIAlertController(title: "操作失败", message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "好", style: .default))
    present(alert, animated: true)
  }
}
