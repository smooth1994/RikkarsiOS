import UIKit
import UserNotifications

@MainActor
enum ReplyNotifications {
  static let key = "notifications.reply"
  static func postIfNeeded(for conversationID: String) {
    guard ChatPreferences.flag(key), UIApplication.shared.applicationState == .background else {
      return
    }
    let content = UNMutableNotificationContent()
    content.title = "RikkaRs"
    content.body = "消息已生成，轻点查看回复。"
    content.sound = .default
    content.userInfo = ["thread": conversationID]
    let request = UNNotificationRequest(
      identifier: "reply." + conversationID, content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
  }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard let id = response.notification.request.content.userInfo["thread"] as? String,
      let thread = try? AppDatabase.shared.conversations().first(where: { $0.id == id }),
      let window = UIApplication.shared.connectedScenes.compactMap({
        ($0 as? UIWindowScene)?.keyWindow
      }).first,
      let nav = window.rootViewController as? MaterialNavigation,
      let chat = nav.viewControllers.first as? ChatViewController
    else { return }
    if nav.presentedViewController == nil { chat.openThread(thread) }
  }
}
