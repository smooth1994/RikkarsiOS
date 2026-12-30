import UIKit

/// Each tab owns its navigation history. Only the conversation stack owns a live chat.
@MainActor
final class WorkspaceController: UITabBarController {
  enum Section: Int, CaseIterable {
    case chat, assistants, tools, library, settings

    var item: (String, String, String) {
      switch self {
      case .chat: return ("对话", "bubble.left", "bubble.left.fill")
      case .assistants: return ("助手", "person.2", "person.2.fill")
      case .tools: return ("工具", "square.grid.2x2", "square.grid.2x2.fill")
      case .library: return ("资料库", "folder", "folder.fill")
      case .settings: return ("设置", "gearshape", "gearshape.fill")
      }
    }
  }

  private let stacks: [MaterialNavigation]
  var chat: ChatViewController? { stacks[Section.chat.rawValue].viewControllers.first as? ChatViewController }
  var visiblePage: UIViewController? { (selectedViewController as? UINavigationController)?.topViewController }

  init(chat: ChatViewController) {
    stacks = Section.allCases.map { section in
      let root: UIViewController
      switch section {
      case .chat: root = chat
      case .assistants: root = AssistantListViewController()
      case .tools: root = ToolsPage()
      case .library: root = LibraryHome()
      case .settings: root = SettingsPage()
      }
      let nav = MaterialNavigation(rootViewController: root)
      let (title, icon, active) = section.item
      nav.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: icon),
                                  selectedImage: UIImage(systemName: active))
      nav.tabBarItem.accessibilityIdentifier = "tab.\(section)"
      return nav
    }
    super.init(nibName: nil, bundle: nil)
    setViewControllers(stacks, animated: false)
    applyAppearance()
  }
  required init?(coder: NSCoder) { fatalError() }

  func applyAppearance() {
    view.tintColor = Ink.primary
    tabBar.tintColor = Ink.primary
    tabBar.unselectedItemTintColor = Ink.onSurfaceVariant
    stacks.filter(\.isViewLoaded).forEach { $0.applyAppearance() }
  }

  func showChat(_ replacement: ChatViewController? = nil) {
    let navigation = stacks[Section.chat.rawValue]
    if let replacement {
      navigation.setViewControllers([replacement], animated: false)
    } else {
      navigation.popToRootViewController(animated: selectedViewController === navigation)
    }
    selectedViewController = navigation
  }
}

extension UIViewController {
  var appWorkspace: WorkspaceController? { tabBarController as? WorkspaceController }
  var activeChat: ChatViewController? {
    appWorkspace?.chat ?? (navigationController?.viewControllers.first as? ChatViewController)
  }
}

extension ChatViewController {
  func showChat(_ replacement: ChatViewController) {
    if let appWorkspace { appWorkspace.showChat(replacement) }
    else { navigationController?.setViewControllers([replacement], animated: false) }
  }
}
