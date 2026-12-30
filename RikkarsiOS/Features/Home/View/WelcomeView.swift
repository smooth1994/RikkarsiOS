import SnapKit
import UIKit

extension ChatViewController: WelcomeView {
  func displayWelcome(_ state: WelcomeState) {
    let column = UI.stack(spacing: 10)
    column.accessibilityIdentifier = "welcome"
    let compact = view.bounds.height < 750
    let hero = WelcomeMark(compact: compact)
    let greeting = UI.label(provider.isImageModel ? "想画点什么？" : state.greeting + "，今天想聊什么？", 24, .bold)
    greeting.adjustsFontSizeToFitWidth = true
    greeting.minimumScaleFactor = 0.78
    greeting.textAlignment = .center
    greeting.accessibilityTraits = .header
    column.addArrangedSubview(hero)
    column.addArrangedSubview(greeting)
    column.setCustomSpacing(compact ? 10 : 19, after: greeting)
    if provider.isImageModel {
      let explain = UI.label("只发送本次描述和参考图，生成可能按张计费", 13, color: Ink.onSurfaceVariant, lines: 0)
      explain.textAlignment = .center
      column.addArrangedSubview(explain)
      column.addArrangedSubview(StudioIdeas.cards { [weak self] prompt in self?.inputViewBox.insertText(prompt) })
      column.addArrangedSubview(UI.group([UI.row("photo.stack", "图像创作", detail: "调整画幅、查看相册与收藏", tint: Ink.primary) { [weak self] in self?.studio(copyDraft: true) }]))
      messageStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
      messageStack.addArrangedSubview(column)
      return
    }
    if state.needsSetup {
      let setup = UI.row("plus", "连接模型", detail: "添加提供商，开始第一次对话", tint: Ink.primary,
                         id: "welcome.setup") { [weak self] in self?.push(ProviderSettingsViewController()) }
      column.addArrangedSubview(UI.group([setup]))
    }
    column.addArrangedSubview(welcomeHeader("提问灵感", "换一组", "arrow.triangle.2.circlepath", "welcome.next") {
      [weak self] in self?.welcomePresenter.next()
    })
    let colors: [UIColor] = [Ink.primary, .systemTeal, .systemOrange, .systemPink]
    for i in [0, 2] {
      let row = UI.stack(axis: .horizontal, spacing: 10)
      row.distribution = .fillEqually
      row.alignment = .fill
      for j in i...(i+1) {
        let item = state.starters[j]
        let button = UIButton(type: .custom)
        button.accessibilityLabel = item.name
        button.accessibilityHint = item.detail + "，填入输入框"
        button.accessibilityIdentifier = "welcome.starter.\(j)"
        UI.card(button, radius: 20)
        let icon = UIImageView(image: UI.icon(item.symbol, 18))
        icon.tintColor = colors[j]
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let name = UI.label(item.name, 16, .semibold)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let hint = UI.label(item.detail, 13, color: Ink.onSurfaceVariant)
        let title = UI.stack([icon, name], axis: .horizontal, spacing: 8)
        let box = UI.stack([title, hint], spacing: 7)
        box.isUserInteractionEnabled = false
        button.addSubview(box)
        box.snp.makeConstraints { $0.edges.equalToSuperview().inset(compact ? 12 : 16) }
        button.addAction(UIAction { [weak self] _ in
          guard let self else { return }
          self.welcomePresenter.select(item, current: self.inputViewBox.text)
        }, for: .touchUpInside)
        row.addArrangedSubview(button)
      }
      column.addArrangedSubview(row)
    }
    if !state.needsSetup {
      let compare = UI.row("rectangle.split.2x1", "多模型对比", tint: Ink.primary,
                           id: "welcome.compare", arrow: "arrow.up.right") { [weak self] in
        guard let self else { return }
        self.push(ComparisonPage(prompt: self.inputViewBox.text))
      }
      column.addArrangedSubview(UI.group([compare]))
    }
    if !state.recent.isEmpty {
      column.addArrangedSubview(welcomeHeader("继续聊天", "全部历史", "chevron.right", "welcome.history") {
        [weak self] in self?.push(ConversationListViewController())
      })
      column.addArrangedSubview(UI.group(state.recent.map { thread in
        let draft = state.drafts.contains(thread.id)
        return UI.row(draft ? "pencil.line" : "bubble.left", (draft ? "草稿 · " : "") + thread.title,
                      tint: draft ? .systemOrange : Ink.primary, id: "welcome.thread." + thread.id) {
          [weak self] in self?.openThread(thread)
        }
      }))
    }
    messageStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    messageStack.addArrangedSubview(column)
  }

  private func welcomeHeader(_ text: String, _ action: String, _ symbol: String, _ id: String,
                             handler: @escaping () -> Void) -> UIView {
    let button = UI.pill(action, symbol: symbol, action: handler)
    button.accessibilityIdentifier = id
    button.configuration?.background.backgroundColor = .clear
    button.configuration?.background.strokeWidth = 0
    button.configuration?.contentInsets = .init(top: 12, leading: 5, bottom: 6, trailing: 2)
    button.configuration?.baseForegroundColor = Ink.primary
    if symbol == "chevron.right" { button.configuration?.imagePlacement = .trailing }
    let title = UI.label(text, 18, .semibold)
    title.accessibilityTraits.insert(.header)
    let row = UI.stack([title, UIView(), button], axis: .horizontal)
    row.isLayoutMarginsRelativeArrangement = true
    row.layoutMargins = .init(top: 2, left: 3, bottom: 0, right: 2)
    return row
  }

  func compose(_ prompt: String) {
    inputViewBox.text = prompt
    inputViewBox.selectedRange = NSRange(location: prompt.utf16.count, length: 0)
    textViewDidChange(inputViewBox)
    inputViewBox.becomeFirstResponder()
    inputViewBox.scrollRangeToVisible(inputViewBox.selectedRange)
  }
}

/// The same rabbit as the launch screen, with a soft, theme-aware halo.
private final class WelcomeMark: UIView {
  init(compact: Bool) {
    super.init(frame: .zero)
    backgroundColor = .clear
    isOpaque = false
    contentMode = .redraw
    let logo = UIImageView(image: UIImage(named: "LaunchRabbit"))
    logo.contentMode = .scaleAspectFit
    addSubview(logo)
    logo.snp.makeConstraints {
      $0.center.equalToSuperview()
      $0.width.equalTo(52)
      $0.height.equalTo(compact ? 52 : 74)
    }
    snp.makeConstraints { $0.height.equalTo(compact ? 65 : 109) }
    for (dx, dy, size, color) in [(-67, 8, 11, Ink.primary), (58, -21, 14, UIColor.systemPink),
                                  (76, 15, 8, UIColor.systemTeal)] {
      let star = UIImageView(image: UI.icon("sparkle", CGFloat(size)))
      star.tintColor = color.withAlphaComponent(0.62)
      addSubview(star)
      star.snp.makeConstraints { $0.centerX.equalToSuperview().offset(dx); $0.centerY.equalToSuperview().offset(dy) }
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func draw(_ rect: CGRect) {
    guard let context = UIGraphicsGetCurrentContext() else { return }
    context.translateBy(x: bounds.midX, y: bounds.midY)
    context.scaleBy(x: 1.95, y: bounds.height / 109)
    for (x, color) in [(-16.0, Ink.primary), (16.0, UIColor.systemPink)] {
      let colors = [color.withAlphaComponent(0.14).cgColor, color.withAlphaComponent(0).cgColor]
      if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                   colors: colors as CFArray, locations: [0, 1]) {
        let center = CGPoint(x: x, y: 0)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: 54, options: [])
      }
    }
  }
}
