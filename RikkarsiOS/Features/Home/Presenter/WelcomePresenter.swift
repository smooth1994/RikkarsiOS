import Foundation

struct WelcomeState {
  let greeting: String
  let needsSetup: Bool
  let starters: [Starter]
  let recent: [ConversationRecord]
  let drafts: Set<String>
}

@MainActor
protocol WelcomeView: AnyObject {
  func displayWelcome(_ state: WelcomeState)
  func compose(_ prompt: String)
}

@MainActor
final class WelcomePresenter {
  private weak var view: WelcomeView?
  private let source: ConversationSource
  private var page = 0
  private var deck: [Starter] = []
  private var recent: [ConversationRecord] = []
  private var drafts: Set<String> = []
  private var needsSetup = false

  init(view: WelcomeView, source: ConversationSource) {
    self.view = view
    self.source = source
  }

  static func greeting(hour: Int) -> String {
    switch hour {
    case 5..<11: return "早上好"
    case 11..<14: return "中午好"
    case 14..<18: return "下午好"
    case 18..<23: return "晚上好"
    default: return "夜深了"
    }
  }

  func load(needsSetup: Bool, shortcuts: [ChatPromptPreset], showRecent: Bool) {
    self.needsSetup = needsSetup
    deck = shortcuts.filter { !$0.prompt.isEmpty }.map {
      Starter($0.name, "我的快捷消息", "bolt.fill", $0.prompt)
    } + Starter.suggestions
    if page >= deck.count { page = 0 }
    if showRecent, let index = try? source.conversationIndex(trash: false) {
      recent = Array(index.visible(prioritizePins: false).prefix(3))
      drafts = index.drafts
    } else {
      recent = []
      drafts = []
    }
    render()
  }

  func next() {
    page = page + 4 >= deck.count ? 0 : page + 4
    render()
  }

  private func render() {
    guard !deck.isEmpty else { return }
    let hour = Calendar.current.component(.hour, from: Date())
    view?.displayWelcome(WelcomeState(
      greeting: Self.greeting(hour: hour), needsSetup: needsSetup,
      starters: (0..<4).map { deck[(page + $0) % deck.count] }, recent: recent, drafts: drafts))
  }

  func select(_ item: Starter, current: String) {
    let separator = current.isEmpty || current.hasSuffix("\n") ? "" : "\n"
    view?.compose(current + separator + item.prompt)
  }
}
