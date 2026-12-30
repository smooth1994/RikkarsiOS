import SnapKit
import UIKit

@MainActor
final class MaterialNavigation: UINavigationController, UINavigationControllerDelegate {
  override func viewDidLoad() {
    super.viewDidLoad()
    delegate = self
    applyAppearance()
  }

  override func pushViewController(_ viewController: UIViewController, animated: Bool) {
    if !viewControllers.isEmpty { viewController.hidesBottomBarWhenPushed = true }
    super.pushViewController(viewController, animated: animated)
  }

  func applyAppearance() {
    view.window?.overrideUserInterfaceStyle = Self.style
    view.tintColor = Ink.primary
    let appearance = UINavigationBarAppearance()
    appearance.configureWithOpaqueBackground()
    appearance.backgroundColor = Ink.surfaceContainer
    appearance.shadowColor = .clear
    appearance.largeTitleTextAttributes = [
      .foregroundColor: Ink.onSurface, .font: UIFont.systemFont(ofSize: 31, weight: .bold),
    ]
    navigationBar.prefersLargeTitles = true
    appearance.titleTextAttributes = [
      .foregroundColor: Ink.onSurface, .font: UIFont.systemFont(ofSize: 18, weight: .semibold),
    ]
    let back = UIImage(
      systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19))
    appearance.setBackIndicatorImage(back, transitionMaskImage: back)
    navigationBar.standardAppearance = appearance
    navigationBar.scrollEdgeAppearance = appearance
    navigationBar.compactAppearance = appearance
    navigationBar.tintColor = Ink.primary
  }

  static var style: UIUserInterfaceStyle {
    UIUserInterfaceStyle(rawValue: UserDefaults.standard.integer(forKey: "appearance.mode"))
      ?? .unspecified
  }

  func navigationController(
    _ navigationController: UINavigationController, willShow vc: UIViewController, animated: Bool
  ) {
    let large =
      (vc is MaterialPage && !(vc is TranslationPage) && !(vc is ComparisonPage)) || vc is ProviderSettingsViewController
      || vc is AssistantListViewController || vc is GlobalSearchViewController
    vc.navigationItem.largeTitleDisplayMode = large ? .always : .never
    vc.navigationItem.backButtonDisplayMode = .minimal
    setNavigationBarHidden(vc is ChatViewController, animated: animated)
    if !(vc is ChatViewController) {
      vc.view.backgroundColor = Ink.surfaceContainer
      vc.view.tintColor = Ink.primary
      if #available(iOS 26.0, *) {
        vc.navigationItem.rightBarButtonItems?.forEach {
          $0.style = .plain
          $0.tintColor = Ink.primary
          $0.hidesSharedBackground = true
        }
        vc.navigationItem.leftBarButtonItems?.forEach { $0.hidesSharedBackground = true }
      }
      if let list = vc as? UITableViewController {
        list.tableView.backgroundColor = Ink.surfaceContainer
        list.tableView.separatorColor = Ink.outlineVariant
      }
    }
  }
}

@MainActor
enum UI {
  static func badge(_ text: String, color: UIColor) -> UIView {
    let title = label(text, 11, .medium, color: color)
    title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let holder = stack([title], spacing: 0)
    holder.backgroundColor = color.withAlphaComponent(0.13)
    holder.layer.cornerRadius = 5
    holder.isLayoutMarginsRelativeArrangement = true
    holder.layoutMargins = .init(top: 3, left: 6, bottom: 3, right: 6)
    return holder
  }

  static func listCard() -> UIBackgroundConfiguration {
    var background = UIBackgroundConfiguration.clear()
    background.backgroundColor = Ink.surfaceBright
    background.backgroundInsets = .init(top: 4, leading: 0, bottom: 4, trailing: 0)
    background.cornerRadius = 19
    background.strokeColor = Ink.outlineVariant.withAlphaComponent(0.38)
    background.strokeWidth = 0.6
    return background
  }

  static func label(
    _ text: String, _ size: CGFloat = 16, _ weight: UIFont.Weight = .regular, color: UIColor? = nil,
    lines: Int = 1
  ) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = .systemFont(ofSize: size, weight: weight)
    label.textColor = color ?? Ink.onSurface
    label.numberOfLines = lines
    return label
  }

  static func stack(
    _ views: [UIView] = [], axis: NSLayoutConstraint.Axis = .vertical, spacing: CGFloat = 8
  ) -> UIStackView {
    let stack = UIStackView(arrangedSubviews: views)
    stack.axis = axis
    stack.spacing = spacing
    if axis == .horizontal { stack.alignment = .center }
    return stack
  }

  static func icon(_ name: String, _ size: CGFloat = 19) -> UIImage? {
    UIImage(
      systemName: name,
      withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .medium))
  }

  static func logo(_ name: String, size: CGFloat) -> UIImage? {
    let value = name.lowercased()
    let id =
      [
        "deepseek", "gemini", "claude", "qwen", "openrouter", "siliconflow", "google", "ollama",
        "mistral", "kimi", "doubao", "grok", "openai", "anthropic",
      ].first(where: value.contains)
      ?? (value.contains("gpt") ? "openai" : value.contains("硅基") ? "siliconflow" : "rikkahub")
    guard let image = UIImage(named: "ai-" + id) else { return icon("sparkles", size) }
    let bounds = CGRect(x: 0, y: 0, width: size, height: size)
    return UIGraphicsImageRenderer(size: bounds.size).image { _ in image.draw(in: bounds) }
      .withRenderingMode(image.renderingMode)
  }

  static func button(
    _ symbol: String, _ label: String, id: String? = nil, side: CGFloat = 44, size: CGFloat = 19,
    action: @escaping () -> Void
  ) -> UIButton {
    let button = UIButton(type: .system)
    button.setImage(icon(symbol, size), for: .normal)
    button.tintColor = Ink.onSurface
    button.accessibilityLabel = label
    button.accessibilityIdentifier = id
    button.snp.makeConstraints { $0.width.height.equalTo(side).priority(999) }
    button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    return button
  }

  static func pill(
    _ title: String, symbol: String? = nil, selected: Bool = false, action: @escaping () -> Void
  ) -> UIButton {
    var c = UIButton.Configuration.plain()
    c.title = title
    c.image = symbol.flatMap { icon($0, 14) }
    c.imagePadding = 6
    c.contentInsets = .init(top: 8, leading: 12, bottom: 8, trailing: 12)
    c.baseForegroundColor = selected ? Ink.onPrimaryContainer : Ink.onSurfaceVariant
    c.background.backgroundColor = selected ? Ink.primaryContainer : Ink.surfaceBright
    c.background.cornerRadius = 15
    c.background.strokeWidth = selected ? 0 : 0.6
    c.background.strokeColor = Ink.outlineVariant
    c.titleTextAttributesTransformer = .init { attrs in
      var copy = attrs
      copy.font = .systemFont(ofSize: 14, weight: .medium)
      return copy
    }
    let button = UIButton(configuration: c, primaryAction: UIAction { _ in action() })
    button.titleLabel?.lineBreakMode = .byTruncatingTail
    return button
  }

  static func horizontalScroll(_ stack: UIStackView, height: CGFloat = 40) -> UIScrollView {
    let scroll = UIScrollView()
    scroll.showsHorizontalScrollIndicator = false
    scroll.addSubview(stack)
    stack.snp.makeConstraints {
      $0.edges.equalTo(scroll.contentLayoutGuide)
      $0.height.equalTo(scroll.frameLayoutGuide)
    }
    scroll.snp.makeConstraints { $0.height.equalTo(height).priority(999) }
    return scroll
  }

  static func avatar(_ name: String, side: CGFloat = 42) -> UILabel {
    let avatar = label(
      String(name.prefix(1)).uppercased(), side * 0.43, .medium, color: Ink.onPrimaryContainer)
    avatar.textAlignment = .center
    avatar.backgroundColor = Ink.primaryContainer
    avatar.layer.cornerRadius = side / 2
    avatar.clipsToBounds = true
    avatar.snp.makeConstraints { $0.width.height.equalTo(side) }
    return avatar
  }

  static func search(_ hint: String, target: Any, action: Selector) -> UISearchTextField {
    let field = UISearchTextField()
    field.placeholder = hint
    field.autocorrectionType = .no
    field.autocapitalizationType = .none
    field.returnKeyType = .search
    field.backgroundColor = Ink.surfaceBright
    field.textColor = Ink.onSurface
    field.layer.cornerCurve = .continuous
    field.layer.cornerRadius = 16
    field.tintColor = Ink.primary
    field.leftView?.tintColor = Ink.onSurfaceVariant
    field.clipsToBounds = true
    field.font = .systemFont(ofSize: 16)
    field.addTarget(target, action: action, for: .editingChanged)
    field.addAction(
      UIAction { [weak field] _ in field?.resignFirstResponder() }, for: .editingDidEndOnExit)
    field.snp.makeConstraints { $0.height.equalTo(48).priority(999) }
    return field
  }

  static func tile(
    _ symbol: String, _ title: String, _ detail: String? = nil, id: String? = nil,
    action: @escaping () -> Void
  ) -> UIButton {
    var config = UIButton.Configuration.plain()
    config.baseForegroundColor = Ink.onSurface
    config.title = title
    config.subtitle = detail
    config.titleAlignment = .leading
    config.titlePadding = 4
    config.image = icon(symbol, 18)
    config.imageColorTransformer = UIConfigurationColorTransformer { _ in Ink.primary }
    config.imagePadding = 19
    config.contentInsets = .init(top: 14, leading: 16, bottom: 14, trailing: 12)
    config.background.backgroundColor = Ink.surfaceBright
    config.background.cornerRadius = 17
    config.background.strokeColor = Ink.outlineVariant.withAlphaComponent(0.33)
    config.background.strokeWidth = 0.6
    config.titleTextAttributesTransformer = .init { incoming in
      var a = incoming
      a.font = .systemFont(ofSize: 16, weight: .medium)
      return a
    }
    config.subtitleTextAttributesTransformer = .init { incoming in
      var a = incoming
      a.font = .systemFont(ofSize: 13)
      a.foregroundColor = Ink.onSurfaceVariant
      return a
    }
    let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
    button.accessibilityIdentifier = id
    button.contentHorizontalAlignment = .leading
    button.titleLabel?.numberOfLines = 0
    button.subtitleLabel?.numberOfLines = 0
    button.snp.makeConstraints { $0.height.greaterThanOrEqualTo(detail == nil ? 54 : 70).priority(999) }
    return button
  }
}

extension UIViewController {
  func push(_ controller: UIViewController) {
    navigationController?.pushViewController(controller, animated: true)
  }

  func choose(
    _ title: String, options: [(String, () -> Void)], at source: UIView? = nil,
    message: String? = nil
  ) {
    let menu = UIAlertController(title: title, message: message, preferredStyle: .actionSheet)
    for (name, action) in options {
      menu.addAction(UIAlertAction(title: name, style: .default) { _ in action() })
    }
    menu.addAction(UIAlertAction(title: "取消", style: .cancel))
    anchor(menu, source)
    present(menu, animated: true)
  }

  func anchor(_ controller: UIViewController, _ source: UIView? = nil) {
    if let pop = controller.popoverPresentationController {
      pop.sourceView = source ?? view
      pop.sourceRect =
        source?.bounds ?? CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
    }
  }

  func ask(
    _ title: String, value: String = "", hint: String? = nil, onSave: @escaping (String) -> Void
  ) {
    let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
    alert.addTextField {
      $0.text = value
      $0.placeholder = hint
      $0.clearButtonMode = .whileEditing
      $0.autocorrectionType = .no
      $0.autocapitalizationType = .none
    }
    alert.addAction(UIAlertAction(title: "取消", style: .cancel))
    alert.addAction(
      UIAlertAction(title: "保存", style: .default) { [weak alert] _ in
        onSave(
          alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
      })
    present(alert, animated: true)
  }

  func confirm(
    _ title: String, detail: String? = nil, button: String = "确定", action: @escaping () -> Void
  ) {
    let alert = UIAlertController(title: title, message: detail, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "取消", style: .cancel))
    alert.addAction(UIAlertAction(title: button, style: .destructive) { _ in action() })
    present(alert, animated: true)
  }

  func notice(_ title: String, _ message: String? = nil) {
    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "好", style: .default))
    present(alert, animated: true)
  }

  func share(_ items: [Any], from source: UIView? = nil) {
    let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
    anchor(sheet, source)
    present(sheet, animated: true)
  }
}

@MainActor
class MaterialPage: UIViewController {
  let scroll = UIScrollView()
  let column = UI.stack(spacing: 8)
  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Ink.surfaceContainer
    scroll.keyboardDismissMode = .onDrag
    view.addSubview(scroll)
    scroll.addSubview(column)
    scroll.snp.makeConstraints {
      $0.top.equalTo(view.safeAreaLayoutGuide)
      $0.centerX.equalTo(view.safeAreaLayoutGuide)
      $0.width.equalTo(view.safeAreaLayoutGuide).priority(999)
      $0.width.lessThanOrEqualTo(772)
      $0.bottom.equalTo(view.keyboardLayoutGuide.snp.top)
      $0.bottom.lessThanOrEqualTo(view.safeAreaLayoutGuide)
    }
    column.snp.makeConstraints {
      $0.edges.equalTo(scroll.contentLayoutGuide).inset(16)
      $0.width.equalTo(scroll.frameLayoutGuide).offset(-32)
    }
  }

  func add(_ view: UIView) { column.addArrangedSubview(view) }
  func section(_ text: String) {
    let label = UI.label(text, 17, .semibold)
    let container = UIView()
    container.addSubview(label)
    label.snp.makeConstraints {
      $0.leading.trailing.equalToSuperview().inset(4)
      $0.top.equalToSuperview().inset(14)
      $0.bottom.equalToSuperview().inset(6)
    }
    add(container)
  }
  func clear() { column.arrangedSubviews.forEach { $0.removeFromSuperview() } }
}
