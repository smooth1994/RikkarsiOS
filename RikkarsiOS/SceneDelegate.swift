import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = MaterialNavigation.style
        var root = ChatViewController.newChat()
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-chat"),
           ProcessInfo.processInfo.arguments.contains("--sample-thread"),
           let thread = try? AppDatabase.shared.conversations().first,
           let provider = try? AppDatabase.shared.provider(id: thread.providerID) {
            root = ChatViewController(conversation:thread,provider:provider)
        }
#endif
        window.rootViewController = MaterialNavigation(rootViewController: root)
        window.makeKeyAndVisible()
        self.window = window
    }
}
