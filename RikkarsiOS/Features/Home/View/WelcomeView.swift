import SnapKit
import UIKit

extension ChatViewController: WelcomeView {
  func displayWelcome(_ state: WelcomeState) {
    let column = UI.stack(spacing: 10)
    column.accessibilityIdentifier = "welcome"
    let art = UIImageView(image: UIImage(named: "SkyFlight"))
    art.contentMode = .scaleToFill
    art.layer.cornerRadius = 26
    art.layer.cornerCurve = .continuous
    art.clipsToBounds = true
    art.snp.makeConstraints { $0.height.equalTo(art.snp.width).multipliedBy(156.0 / 360.0) }
    let greeting = UI.label(state.greeting, 28, .bold, color: .label)
    let caption = UI.label("今天想聊点什么？", 16, .medium, color: .label.withAlphaComponent(0.72))
    let intro = UI.stack([greeting, caption], spacing: 8)
    art.addSubview(intro)
    intro.snp.makeConstraints {
      $0.leading.equalToSuperview().inset(22)
      $0.centerY.equalToSuperview().offset(-5)
      $0.trailing.lessThanOrEqualTo(art.snp.centerX)
    }
    [greeting, caption].forEach {
      $0.adjustsFontSizeToFitWidth = true
      $0.minimumScaleFactor = 0.75
    }
    column.addArrangedSubview(art)
    if state.needsSetup {
      let setup = UI.tile("plus.circle.fill", "连接模型", "添加提供商后即可发送消息", id: "welcome.setup") {
        [weak self] in self?.push(ProviderSettingsViewController())
      }
      column.addArrangedSubview(setup)
    }
    column.addArrangedSubview(welcomeHeader("提问灵感", "换一组", "arrow.triangle.2.circlepath", "welcome.next") {
      [weak self] in self?.welcomePresenter.next()
    })
    let colors: [UIColor] = [Ink.primary, .systemTeal, .systemOrange, .systemPurple]
    for i in [0, 2] {
      let row = UI.stack(axis: .horizontal, spacing: 11)
      row.distribution = .fillEqually
      row.alignment = .fill
      for j in i...(i+1) {
        let item = state.starters[j]
        let button = UIButton(type: .custom)
        button.accessibilityLabel = item.name
        button.accessibilityHint = item.detail + "，填入输入框"
        button.accessibilityIdentifier = "welcome.starter.\(j)"
        UI.card(button)
        let arrow = UIImageView(image: UI.icon("arrow.up.right", 13))
        arrow.tintColor = Ink.outline
        let heading = UI.stack([UI.symbolPlate(item.symbol, tint: colors[j], side: 32), UIView(), arrow], axis: .horizontal)
        let name = UI.label(item.name, 16, .semibold)
        let hint = UI.label(item.detail, 13, color: Ink.onSurfaceVariant)
        let box = UI.stack([heading, name, hint], spacing: 4)
        box.setCustomSpacing(9, after: heading)
        box.isUserInteractionEnabled = false
        button.addSubview(box)
        box.snp.makeConstraints { $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 13, left: 15, bottom: 14, right: 15)) }
        button.addAction(UIAction { [weak self] _ in
          guard let self else { return }
          self.welcomePresenter.select(item, current: self.inputViewBox.text)
        }, for: .touchUpInside)
        row.addArrangedSubview(button)
      }
      column.addArrangedSubview(row)
    }
    if !state.recent.isEmpty {
      column.addArrangedSubview(welcomeHeader("继续聊天", "全部历史", "chevron.right", "welcome.history") {
        [weak self] in self?.push(ConversationListViewController())
      })
      for thread in state.recent {
        let draft = state.drafts.contains(thread.id)
        let button = UI.tile(draft ? "pencil.line" : "bubble.left", (draft ? "草稿 · " : "") + thread.title,
                             id: "welcome.thread." + thread.id) { [weak self] in self?.openThread(thread) }
        button.titleLabel?.numberOfLines = 1
        button.titleLabel?.lineBreakMode = .byTruncatingTail
        column.addArrangedSubview(button)
      }
    } else if !state.needsSetup {
      column.addArrangedSubview(welcomeHeader("常用工具", "管理快捷消息", "chevron.right", "welcome.manage") {
        [weak self] in self?.push(TextLibrary(key: "quick", title: "快捷消息"))
      })
      let tools = UI.stack(axis: .horizontal, spacing: 8)
      tools.distribution = .fillEqually
      for (title, symbol, run) in [
        ("翻译", "character.book.closed", { (chat: ChatViewController) in chat.push(TranslationPage()) }),
        ("绘图", "paintpalette", { $0.studio() }),
        ("助手", "person.2", { $0.pickAssistant() }),
      ] {
        let button = UI.pill(title, symbol: symbol) { [weak self] in if let self { run(self) } }
        button.configuration?.contentInsets = .init(top: 13, leading: 4, bottom: 13, trailing: 4)
        tools.addArrangedSubview(button)
      }
      column.addArrangedSubview(tools)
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
