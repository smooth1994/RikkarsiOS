import Foundation

/// The first send changes the key from an assistant's scratchpad to a durable thread.
struct DraftStore {
  let defaults: UserDefaults
  init(defaults: UserDefaults = .standard) { self.defaults = defaults }

  enum Scope: Equatable {
    case newChat(assistantID: String?)
    case conversation(String)

    var key: String {
      switch self {
      case .newChat(let id): return "composer.unsent." + (id ?? "default-assistant")
      case .conversation(let id): return "draft." + id
      }
    }
  }

  func read(_ scope: Scope) -> String {
    defaults.string(forKey: scope.key) ?? ""
  }

  func write(_ text: String, to scope: Scope) {
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      defaults.removeObject(forKey: scope.key)
    } else {
      defaults.set(text, forKey: scope.key)
    }
  }

  func clearNewChats() {
    for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("composer.unsent.") {
      defaults.removeObject(forKey: key)
    }
  }
}
