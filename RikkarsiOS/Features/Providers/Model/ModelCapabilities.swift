import SnapKit
import UIKit

struct ModelCapabilities: Codable {
  var displayName: String
  var tools: Bool
  var vision: Bool
  var reasoning: Bool

  private static func key(_ item: ProviderRecord) -> String {
    "model.options." + item.id + "." + item.model
  }
  static func load(_ item: ProviderRecord) -> ModelCapabilities {
    if let data = UserDefaults.standard.data(forKey: key(item)),
      let saved = try? JSONDecoder().decode(Self.self, from: data)
    {
      return saved
    }
    let name = item.model.lowercased()
    let vision = ["vision", "-vl", "gemini", "claude", "gpt-4o", "gpt-4.1", "gpt-5", "pixtral"]
      .contains(where: name.contains)
    let reasoning = [
      "deepseek", "reason", "think", "o1", "o3", "o4", "gpt-5", "gemini", "qwen", "claude",
    ].contains(where: name.contains)
    return Self(displayName: item.model, tools: true, vision: vision, reasoning: reasoning)
  }
  func save(_ item: ProviderRecord) {
    UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key(item))
  }
  func badges() -> UIView {
    let badges = UI.stack(axis: .horizontal, spacing: 4)
    func badge(_ title: String?, _ symbols: [String], _ color: UIColor) {
      let group = UI.stack(axis: .horizontal, spacing: 3)
      group.backgroundColor = color.withAlphaComponent(0.15)
      group.layer.cornerRadius = 4
      group.isLayoutMarginsRelativeArrangement = true
      group.layoutMargins = .init(top: 3, left: 5, bottom: 3, right: 5)
      if let title { group.addArrangedSubview(UI.label(title, 11, .medium, color: color)) }
      for symbol in symbols {
        let image = UIImageView(image: UI.icon(symbol, 11))
        image.tintColor = color
        group.addArrangedSubview(image)
      }
      badges.addArrangedSubview(group)
    }
    badge("聊天", [], .systemBlue)
    badge(
      nil,
      vision
        ? ["textformat", "photo", "arrow.right", "textformat"]
        : ["textformat", "arrow.right", "textformat"], .systemGreen)
    if tools { badge(nil, ["hammer"], .systemOrange) }
    if reasoning { badge(nil, ["brain"], .systemPurple) }
    badges.addArrangedSubview(UIView())
    return badges
  }
}
