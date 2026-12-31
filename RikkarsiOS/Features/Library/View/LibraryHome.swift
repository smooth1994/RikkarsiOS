import UIKit

@MainActor
final class LibraryHome: MaterialPage {
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "资料库"
    navigationItem.rightBarButtonItem = UIBarButtonItem(image: UI.icon("magnifyingglass"),
      primaryAction: UIAction { [weak self] _ in self?.push(GlobalSearchViewController()) })
    navigationItem.rightBarButtonItem?.accessibilityLabel = "搜索消息"
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    clear()
    view.backgroundColor = Ink.surfaceContainer
    let index = (try? AppDatabase.shared.conversationIndex()) ?? ConversationIndex()
    let rows = index.visible(prioritizePins: false)
    let drafts = rows.filter { index.drafts.contains($0.id) }
    add(UI.group([
      UI.row("clock.arrow.circlepath", "聊天历史", tint: Ink.primary, id: "library.history") {
        [weak self] in self?.push(ConversationListViewController())
      },
      UI.row("pencil.line", "草稿箱", detail: "\(drafts.count) 个会话有未发送的文字",
             tint: .systemOrange, id: "library.drafts") { [weak self] in
        let page = ConversationListViewController()
        page.draftsOnly = true
        self?.push(page)
      },
      UI.row("heart.fill", "消息收藏", tint: .systemPink, id: "library.favorites") {
        [weak self] in self?.push(FavoritesPage())
      }
    ]))
    section("本机资料")
    add(UI.group([
      UI.row("photo.stack", "创作相册", detail: "查看和整理生成的图片", tint: .systemTeal,
             id: "library.album") { [weak self] in
        let page = ImageGenerationViewController()
        page.showAlbum = true
        self?.push(page)
      },
      UI.row("brain", "记忆", tint: .systemPurple) { [weak self] in self?.push(MemoryLibraryViewController()) },
      UI.row("folder", "工作区", tint: .systemBlue) { [weak self] in self?.push(WorkspaceLibraryViewController()) },
      UI.row("chart.bar", "使用统计", tint: .systemTeal) { [weak self] in self?.push(StatsPage()) },
      UI.row("externaldrive", "备份与恢复", tint: Ink.primary) { [weak self] in self?.push(BackupPage()) }
    ]))
    if !rows.isEmpty {
      section("最近对话")
      add(UI.group(rows.prefix(6).map { thread in
        let draft = index.drafts.contains(thread.id)
        let date = Date(timeIntervalSince1970: index.timestamp(thread))
        let detail = (draft ? "草稿 · " : "") + date.formatted(.dateTime.month().day().hour().minute().locale(Locale(identifier: "zh_CN")))
        return UI.row(draft ? "pencil" : "bubble.left", thread.title, detail: detail,
                      tint: draft ? .systemOrange : Ink.primary, id: "library.thread." + thread.id) {
          [weak self] in self?.activeChat?.openThread(thread)
        }
      }))
    }
  }
}
