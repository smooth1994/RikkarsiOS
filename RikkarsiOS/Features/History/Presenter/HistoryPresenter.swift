import Foundation

@MainActor
protocol HistoryView: AnyObject {
  func showHistory(_ index: ConversationIndex, rows: [ConversationRecord])
  func showHistoryError(_ description: String)
}

@MainActor
final class HistoryPresenter {
  private weak var view: HistoryView?
  private let source: ConversationSource

  init(view: HistoryView, source: ConversationSource) {
    self.view = view
    self.source = source
  }

  enum Scope: Int { case active, archived, trash }

  func load(scope: Scope, folder: String?, draftsOnly: Bool) {
    do {
      let index = try source.conversationIndex(trash: scope == .trash)
      let rows = scope == .trash ? index.threads : index.visible(
        archived: scope == .archived, folder: folder, draftsOnly: draftsOnly)
      view?.showHistory(index, rows: rows)
    } catch {
      view?.showHistory(ConversationIndex(), rows: [])
      view?.showHistoryError(error.localizedDescription)
    }
  }
}
