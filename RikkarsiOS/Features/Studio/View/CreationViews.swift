import SnapKit
import UIKit

extension StudioIdeas {
  static func featured(_ action: @escaping (String) -> Void) -> UIButton {
    let card = UIButton(type: .custom)
    card.accessibilityIdentifier = "studio.featured"
    card.accessibilityLabel = "月下行舟"
    card.accessibilityHint = "填入纸雕插画提示词"
    card.layer.cornerRadius = 24
    card.layer.cornerCurve = .continuous
    card.clipsToBounds = true
    let art = UIImageView(image: UIImage(named: "StudioMoon"))
    art.contentMode = .scaleAspectFill
    card.addSubview(art)
    art.snp.makeConstraints {
      $0.leading.trailing.top.equalToSuperview()
      $0.height.equalTo(art.snp.width).multipliedBy(2.0 / 3)
    }
    let shade = ArtGradient()
    card.addSubview(shade)
    shade.snp.makeConstraints { $0.edges.equalToSuperview() }
    let name = UI.label("月下行舟", 23, .bold, color: .white)
    let detail = UI.label("纸雕插画   ·   点按使用提示词", 13, .medium, color: .white)
    let use = UIImageView(image: UI.icon("arrow.down.left", 16))
    use.backgroundColor = UIColor.white.withAlphaComponent(0.92)
    use.tintColor = UIColor(red: 0.09, green: 0.15, blue: 0.26, alpha: 1)
    use.contentMode = .center
    use.layer.cornerRadius = 18
    use.snp.makeConstraints { $0.width.height.equalTo(36) }
    let row = UI.stack([UI.stack([name, detail], spacing: 5), UIView(), use], axis: .horizontal)
    row.isUserInteractionEnabled = false
    card.addSubview(row)
    row.snp.makeConstraints { $0.leading.trailing.bottom.equalToSuperview().inset(19) }
    card.snp.makeConstraints {
      $0.height.equalTo(card.snp.width).multipliedBy(0.605).priority(998)
    }
    card.addAction(
      UIAction { _ in
        action("一叶红帆驶过暮色中的山湖，象牙白的满月高悬，远山由青绿过渡到靛蓝，天空泛着桃粉色。分层纸雕插画，细腻纸张纹理，宁静留白。")
      }, for: .touchUpInside)
    return card
  }
}

private final class ArtGradient: UIView {
  override class var layerClass: AnyClass { CAGradientLayer.self }
  init() {
    super.init(frame: .zero)
    isUserInteractionEnabled = false
    let ink = UIColor(red: 0.02, green: 0.06, blue: 0.16, alpha: 1)
    let gradient = layer as? CAGradientLayer
    gradient?.colors = [ink.withAlphaComponent(0).cgColor, ink.withAlphaComponent(0.74).cgColor]
    gradient?.locations = [0.43, 1]
  }
  required init?(coder: NSCoder) { fatalError() }
}

extension UI {
  static func imageRecovery(
    _ issue: ImageChannelIssue, provider: ProviderRecord,
    select: @escaping (String) -> Void, configure: @escaping () -> Void,
    retry: (() -> Void)? = nil
  ) -> UIView {
    let card = stack(spacing: 13)
    UI.card(card, radius: 22)
    card.isLayoutMarginsRelativeArrangement = true
    card.layoutMargins = .init(top: 16, left: 16, bottom: 14, right: 16)
    let ready = retry != nil && issue.choices.contains(provider.model)
    let title = ready ? "已切换图像模型" : issue.choices.isEmpty ? "检查服务权限" : "模型与密钥不匹配"
    let headline = label(title, 17, .semibold, lines: 0)
    let icon = symbolPlate(
      ready ? "checkmark.circle.fill" : "key.fill", tint: ready ? .systemTeal : .systemOrange)
    card.addArrangedSubview(stack([icon, headline, UIView()], axis: .horizontal, spacing: 11))
    let options = ImageOptions.current(provider)
    let size = options.customSize.isEmpty ? options.ratio : options.customSize
    let detail = ready ? "\(provider.model)  ·  \(size)\n使用上一条描述和参考图，生成可能按张计费。" : issue.detail
    card.addArrangedSubview(label(detail, 14, color: Ink.onSurfaceVariant, lines: 0))
    if let first = issue.choices.first {
      let primary = pill(
        ready ? "生成 \(options.count) 张" : "换用 " + first,
        symbol: ready ? "sparkles" : "arrow.triangle.2.circlepath", selected: true
      ) {
        if ready { retry?() } else { select(first) }
      }
      primary.configuration?.background.backgroundColor = Ink.primary
      primary.configuration?.baseForegroundColor = Ink.onPrimary
      primary.accessibilityIdentifier = ready ? "channel.generate" : "channel.switch"
      primary.snp.makeConstraints { $0.height.greaterThanOrEqualTo(44) }
      card.addArrangedSubview(primary)
    }
    let settings = pill("配置提供商", symbol: "gearshape", action: configure)
    settings.accessibilityIdentifier = "channel.settings"
    let actions = stack([settings], axis: .horizontal)
    if issue.choices.count > 1 {
      let other = pill("其他模型", symbol: "chevron.down") {}
      other.showsMenuAsPrimaryAction = true
      other.menu = UIMenu(
        children: issue.choices.map { id in
          UIAction(title: id, state: id == provider.model ? .on : .off) { _ in select(id) }
        })
      actions.addArrangedSubview(other)
    }
    actions.distribution = .fillEqually
    card.addArrangedSubview(actions)
    return card
  }
}

final class ImageProgressView: UIView {
  private let elapsed = UILabel()
  private let start: Date
  private var timer: Timer?

  init(provider: ProviderRecord, start: Date) {
    self.start = start
    super.init(frame: .zero)
    UI.card(self)
    let indicator = UIActivityIndicatorView(style: .medium)
    indicator.color = Ink.primary
    indicator.startAnimating()
    let label = UI.label("正在生成图片", 16, .semibold)
    let info = UI.label(provider.model, 13, color: Ink.onSurfaceVariant)
    info.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    elapsed.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
    elapsed.textColor = Ink.primary
    elapsed.setContentCompressionResistancePriority(.required, for: .horizontal)
    let row = UI.stack(
      [indicator, UI.stack([label, info], spacing: 5), elapsed], axis: .horizontal, spacing: 14)
    addSubview(row)
    row.snp.makeConstraints { $0.edges.equalToSuperview().inset(17) }
    update()
  }
  required init?(coder: NSCoder) { fatalError() }
  override func didMoveToWindow() {
    super.didMoveToWindow()
    timer?.invalidate()
    if window != nil {
      timer = Timer.scheduledTimer(
        timeInterval: 1, target: self, selector: #selector(update), userInfo: nil, repeats: true)
    }
  }
  @objc private func update() {
    let seconds = max(0, Int(-start.timeIntervalSinceNow))
    elapsed.text = String(format: "%02d:%02d", seconds / 60, seconds % 60)
  }
}

extension ImageAPI {
  static func menu(selected: ImageAPI?, choose: @escaping (ImageAPI?) -> Void) -> UIMenu {
    let automatic = UIAction(title: "自动识别", state: selected == nil ? .on : .off) { _ in choose(nil)
    }
    let routes = ImageAPI.allCases.map { route in
      UIAction(title: route.title, state: selected == route ? .on : .off) { _ in choose(route) }
    }
    return UIMenu(title: "生图接口", image: UI.icon("paintpalette"), children: [automatic] + routes)
  }
}
