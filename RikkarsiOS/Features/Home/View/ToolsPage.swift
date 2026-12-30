import SnapKit
import UIKit

@MainActor
final class ToolsPage: MaterialPage {
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "工具"
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    clear()
    view.backgroundColor = Ink.surfaceContainer
    let feature = UIButton(type: .custom)
    feature.accessibilityLabel = "多模型对比"
    feature.accessibilityIdentifier = "tools.compare"
    feature.backgroundColor = Ink.primaryContainer
    feature.layer.cornerRadius = 24
    feature.layer.cornerCurve = .continuous
    let heading = UI.label("多模型对比", 21, .bold, color: Ink.onPrimaryContainer)
    let caption = UI.label("一次提问，比较不同模型的回答", 14, color: Ink.onPrimaryContainer, lines: 0)
    let plate = UI.symbolPlate("rectangle.split.2x1", tint: Ink.primary, side: 44)
    let mark = UIImageView(image: UI.icon("arrow.up.right", 19))
    mark.tintColor = Ink.primary
    let top = UI.stack([plate, UIView(), mark], axis: .horizontal)
    let content = UI.stack([top, heading, caption], spacing: 6)
    content.setCustomSpacing(17, after: top)
    content.isUserInteractionEnabled = false
    feature.addSubview(content)
    content.snp.makeConstraints { $0.edges.equalToSuperview().inset(21) }
    feature.addAction(UIAction { [weak self] _ in self?.push(ComparisonPage()) }, for: .touchUpInside)
    add(feature)
    section("创作与表达")
    func route(_ icon: String, _ text: String, _ tint: UIColor, _ make: @escaping () -> UIViewController) -> UIButton {
      UI.row(icon, text, tint: tint) { [weak self] in self?.push(make()) }
    }
    add(UI.group([
      route("paintpalette", "图像创作", .systemPink) { ImageGenerationViewController() },
      route("character.book.closed", "AI 翻译", .systemTeal) { TranslationPage() },
      route("bolt.fill", "快捷消息", .systemOrange) { TextLibrary(key: "quick", title: "快捷消息") },
      route("text.bubble", "提示词库", Ink.primary) { TextLibrary(key: "prompt", title: "提示词") }
    ]))
    section("助手能力")
    add(UI.group([
      route("sparkles", "技能库", .systemPurple) { SkillLibraryViewController() },
      route("network", "MCP 服务器", .systemBlue) { MCPServersViewController() },
      route("calendar", "日历", .systemRed) { CalendarEventsViewController() },
      route("puzzlepiece.extension", "全部扩展", Ink.primary) { ExtensionsPage() }
    ]))
  }
}
