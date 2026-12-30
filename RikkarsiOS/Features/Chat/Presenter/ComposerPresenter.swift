import Foundation

@MainActor
protocol ComposerView: AnyObject {
  func displayDraft(_ text: String)
}

@MainActor
final class ComposerPresenter {
  private weak var view: ComposerView?
  private let store: DraftStore
  private var scope: DraftStore.Scope

  init(view: ComposerView, scope: DraftStore.Scope, store: DraftStore) {
    self.view = view
    self.scope = scope
    self.store = store
  }

  func restore() { view?.displayDraft(store.read(scope)) }

  func switchAssistant(_ id: String?) {
    guard case .newChat = scope, scope.key != DraftStore.Scope.newChat(assistantID: id).key else { return }
    scope = .newChat(assistantID: id)
    restore()
  }

  func changed(_ text: String) { store.write(text, to: scope) }

  // Only called after WCDB commits. A failed write must leave the original draft intact.
  func didPersist(threadID: String) {
    if case .newChat = scope {
      changed("")
      scope = .conversation(threadID)
    }
  }

  struct Controls {
    let canSend: Bool
    let canEnqueue: Bool
    let canPickModel: Bool
    let canDraft: Bool
    init(filled: Bool, generating: Bool, busy: Bool, processing: Bool, queued: Bool,
         hasReply: Bool, drafting: Bool) {
      canSend = generating || (!busy && filled)
      canEnqueue = filled && generating && !processing
      canPickModel = !busy && !queued
      canDraft = drafting || (!busy && hasReply)
    }
  }
}
