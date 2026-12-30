// 将消息正文、角色和时间填入助手模板，并展开模型、昵称和设备信息等变量。

import UIKit

enum PromptPattern {
  static let message = #"\{\{\s*message\s*\}\}"#
  static let task = try! NSRegularExpression(pattern: #"\{[a-z_]+\}"#)
  static let variable = try! NSRegularExpression(pattern: #"\{\{[A-Za-z_]+\}\}|\{[A-Za-z_]+\}"#)
  static let field = try! NSRegularExpression(pattern: #"\{\{\s*(message|time|date|role)\s*\}\}"#)
}

@MainActor
struct PromptVariables {
  let provider: ProviderRecord
  let assistant: AssistantRecord?

  func expand(_ text: String) -> String {
    guard text.contains("{") else { return text }
    return PromptPattern.variable.replacingTokens(in: text) { match in
      let key = match.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
        .lowercased()
      switch key {
      case "model_id": return provider.model
      case "model_name": return ModelCapabilities.load(provider).displayName
      case "char": return assistant?.name ?? "默认助手"
      case "nickname", "user": return ChatPreferences.nickname
      case "cur_date": return Date.now.formatted(date: .abbreviated, time: .omitted)
      case "locale":
        return Locale.current.localizedString(forIdentifier: Locale.current.identifier)
          ?? Locale.current.identifier
      case "timezone":
        return TimeZone.current.localizedName(for: .generic, locale: .current)
          ?? TimeZone.current.identifier
      case "system_version":
        return UIDevice.current.systemName + " " + UIDevice.current.systemVersion
      case "device_info": return "Apple " + UIDevice.current.model
      case "battery_level":
        let device = UIDevice.current
        let previous = device.isBatteryMonitoringEnabled
        device.isBatteryMonitoringEnabled = true
        defer { device.isBatteryMonitoringEnabled = previous }
        return device.batteryLevel < 0 ? "未知" : String(Int((device.batteryLevel * 100).rounded()))
      default: return match
      }
    }
  }

  func apply(to turn: ChatTurn) -> ChatTurn {
    guard turn.role != "tool" else { return turn }
    func render(_ text: String) -> String {
      guard let timestamp = turn.sentAt, let template = assistant?.messageTemplate,
        template.range(of: PromptPattern.message, options: .regularExpression) != nil,
        !template.contains("{%")
      else { return expand(text) }
      let date = Date(timeIntervalSince1970: timestamp)
      let composed = PromptPattern.field.replacingTokens(in: template, group: 1) { field in
        switch field {
        case "role": return turn.role
        case "date": return date.formatted(date: .numeric, time: .omitted)
        case "time": return date.formatted(date: .omitted, time: .standard)
        default: return text
        }
      }
      return expand(composed)
    }
    var updated = turn
    if let text = turn.content as? String { updated.content = render(text) }
    if let parts = turn.content as? [JSONObject] {
      updated.content = parts.map { part in
        var value = part
        if let text = part["text"] as? String { value["text"] = render(text) }
        return value
      }
    }
    return updated
  }
}
