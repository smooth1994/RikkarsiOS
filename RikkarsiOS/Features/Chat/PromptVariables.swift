import UIKit

@MainActor
struct PromptVariables {
  let provider: ProviderRecord
  let assistant: AssistantRecord?

  func expand(_ text: String) -> String {
    guard text.contains("{") else { return text }
    return text.replacing(#/\{\{[A-Za-z_]+\}\}|\{[A-Za-z_]+\}/#) { match in
      let key = String(match.output).trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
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
      default: return String(match.output)
      }
    }
  }

  func apply(to turn: ChatTurn) -> ChatTurn {
    guard turn.role != "tool" else { return turn }
    func render(_ text: String) -> String {
      guard let timestamp = turn.sentAt, let template = assistant?.messageTemplate,
        template.firstMatch(of: #/\{\{\s*message\s*\}\}/#) != nil,
        !template.contains("{%")
      else { return expand(text) }
      let date = Date(timeIntervalSince1970: timestamp)
      let composed = template.replacing(#/\{\{\s*(message|time|date|role)\s*\}\}/#) { match in
        switch match.output.1 {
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
