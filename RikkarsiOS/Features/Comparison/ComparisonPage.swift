import SnapKit
import UIKit

@MainActor
final class ComparisonPage: MaterialPage, UITextViewDelegate {
  private let session = ComparisonSession()
  private let input = UITextView()
  private let placeholder = UI.label("想让不同模型回答什么问题？", 16, color: Ink.onSurfaceVariant)
  private let choices = UI.stack()
  private let results = UI.stack(spacing: 14)
  private let submit = UIButton(type: .system)
  private var models: [ProviderRecord] = []
  private var cards: [AnswerCard] = []

  init(prompt: String = "") {
    super.init(nibName: nil, bundle: nil)
    title = "多模型对比"
    input.text = prompt
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    navigationItem.rightBarButtonItem = UIBarButtonItem(image: UI.icon("slider.horizontal.3"),
      primaryAction: UIAction { [weak self] _ in self?.push(ProviderSettingsViewController()) })
    navigationItem.rightBarButtonItem?.accessibilityLabel = "配置提供商"
    input.delegate = self
    input.font = .systemFont(ofSize: 16)
    input.backgroundColor = Ink.surfaceBright
    input.textColor = Ink.onSurface
    input.layer.cornerCurve = .continuous
    input.layer.cornerRadius = 20
    input.textContainerInset = .init(top: 15, left: 11, bottom: 15, right: 11)
    input.accessibilityIdentifier = "compare.prompt"
    input.accessibilityLabel = "对比问题"
    input.addSubview(placeholder)
    placeholder.snp.makeConstraints { $0.top.equalToSuperview().inset(15); $0.leading.equalToSuperview().inset(16) }
    placeholder.isHidden = !input.text.isEmpty
    input.snp.makeConstraints { $0.height.equalTo(112) }
    add(input)
    section("选择模型 · 2 至 3 个")
    add(choices)
    let note = UI.label("仅发送上方文字，不附带聊天记录或附件。所选服务可能分别计费。", 13,
                        color: Ink.onSurfaceVariant, lines: 0)
    add(note)
    column.setCustomSpacing(16, after: note)
    submit.accessibilityIdentifier = "compare.submit"
    submit.addAction(UIAction { [weak self] _ in self?.run() }, for: .touchUpInside)
    submit.snp.makeConstraints { $0.height.equalTo(50) }
    add(submit)
    column.setCustomSpacing(18, after: submit)
    add(results)
    if let model = activeChat?.provider, !model.id.isEmpty { models = [model] }
    session.onUpdate = { [weak self] index in self?.refresh(index) }
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    if !session.running {
      let available = (try? ChatPreferences.providers()) ?? []
      models = models.compactMap { selected in
        guard var current = available.first(where: { $0.id == selected.id }),
              ChatPreferences.models(current).contains(selected.model) else { return nil }
        current.model = selected.model
        return current
      }
      if models.isEmpty, let first = available.first { models.append(first) }
    }
    renderChoices()
    updateButton()
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if isMovingFromParent || navigationController == nil { session.stop() }
  }

  func textViewDidChange(_ textView: UITextView) {
    placeholder.isHidden = !textView.text.isEmpty
    updateButton()
  }

  private func renderChoices() {
    choices.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for (i, model) in models.enumerated() {
      let button = UI.row("cube", ModelCapabilities.load(model).displayName, detail: model.name,
                          tint: Ink.primary, id: "compare.model.\(i)") { [weak self] in self?.pick(i) }
      let remove = UI.button("minus.circle", "移除模型", side: 40) { [weak self] in
        guard let self else { return }
        self.models.remove(at: i)
        self.renderChoices()
        self.updateButton()
      }
      remove.tintColor = Ink.onSurfaceVariant
      let row = UI.stack([button, remove], axis: .horizontal, spacing: 0)
      row.backgroundColor = Ink.surfaceBright
      row.layer.cornerRadius = 17
      choices.addArrangedSubview(row)
    }
    if models.count < 3 {
      let add = UI.pill(models.isEmpty ? "选择模型" : "添加模型", symbol: "plus") { [weak self] in self?.pick(nil) }
      add.accessibilityIdentifier = "compare.add"
      add.snp.makeConstraints { $0.height.equalTo(46) }
      choices.addArrangedSubview(add)
    }
  }

  private func pick(_ index: Int?) {
    guard !session.running else { return }
    view.endEditing(true)
    let empty = ProviderRecord(id: "", name: "", baseURL: "", model: "", createdAt: 0)
    let picker = ModelPicker(current: index.map { models[$0] } ?? empty) { [weak self] model in
      guard let self else { return }
      if self.models.indices.contains(where: { $0 != index && ComparisonSession.same(self.models[$0], model) }) {
        self.notice("已选择这个模型，请换一个")
        return
      }
      if let index { self.models[index] = model } else { self.models.append(model) }
      self.renderChoices()
      self.updateButton()
    }
    picker.configure = { [weak self] in self?.push(ProviderSettingsViewController()) }
    present(picker, animated: true)
  }

  private func updateButton() {
    let busy = session.running
    navigationItem.rightBarButtonItem?.isEnabled = !busy
    input.isEditable = !busy
    choices.isUserInteractionEnabled = !busy
    choices.alpha = busy ? 0.64 : 1
    var config = UIButton.Configuration.filled()
    config.title = busy ? "停止生成" : "开始对比"
    config.image = UI.icon(busy ? "stop.fill" : "rectangle.split.2x1", 17)
    config.imagePadding = 8
    config.cornerStyle = .capsule
    config.baseBackgroundColor = busy ? Ink.errorContainer : Ink.primary
    config.baseForegroundColor = busy ? Ink.onErrorContainer : Ink.onPrimary
    submit.configuration = config
    submit.isEnabled = busy || (models.count >= 2 && !input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
  }

  private func run() {
    if session.running { session.stop(); return }
    view.endEditing(true)
    do {
      try session.start(input.text, models: models)
      results.arrangedSubviews.forEach { $0.removeFromSuperview() }
      cards = session.answers.enumerated().map { i, answer in
        let card = AnswerCard(model: answer.model, index: i) { [weak self] in self?.continueChat(i) }
        results.addArrangedSubview(card)
        return card
      }
      updateButton()
      view.layoutIfNeeded()
      scroll.scrollRectToVisible(results.convert(results.bounds, to: scroll), animated: true)
    } catch { notice(error.localizedDescription) }
  }

  private func refresh(_ index: Int) {
    let answer = session.answers[index]
    cards[index].display(answer)
    if !answer.running { updateButton() }
  }

  private func continueChat(_ index: Int) {
    let answer = session.answers[index]
    guard let result = answer.completion, let chat = activeChat else { return }
    let question = session.question
    chat.confirmSwitch { [weak self, weak chat] in
      guard let self, let chat else { return }
      do {
        guard let current = try ChatPreferences.providers().first(where: { $0.id == answer.model.id }),
              current.baseURL == answer.model.baseURL else { throw ComparisonSession.Validation.unavailable }
        let thread = try AppDatabase.shared.saveComparison(question: question, provider: answer.model, answer: result)
        self.session.stop()
        if self.navigationController !== chat.navigationController {
          self.navigationController?.popToRootViewController(animated: false)
        }
        chat.showChat(ChatViewController(conversation: thread, provider: answer.model))
      } catch { self.notice("无法保存回答", error.localizedDescription) }
    }
  }
}

private final class AnswerCard: UIView {
  private let status = UI.label("正在生成…", 13, color: Ink.onSurfaceVariant, lines: 0)
  private let body = UI.label("", 16, lines: 0)
  private let actions = UI.stack(axis: .horizontal)
  private var lastDraw = Date.distantPast
  private var original = ""

  init(model: ProviderRecord, index: Int, action: @escaping () -> Void) {
    super.init(frame: .zero)
    UI.card(self)
    let logo = UIImageView(image: UI.logo(model.model, size: 28))
    logo.contentMode = .scaleAspectFit
    logo.snp.makeConstraints { $0.width.height.equalTo(28) }
    let name = UI.label(ModelCapabilities.load(model).displayName, 16, .semibold, lines: 2)
    let provider = UI.label(model.name, 13, color: Ink.onSurfaceVariant)
    let top = UI.stack([logo, UI.stack([name, provider], spacing: 3)], axis: .horizontal, spacing: 11)
    let next = UI.pill("继续对话", symbol: "arrow.up.right", selected: true, action: action)
    next.accessibilityIdentifier = "compare.continue.\(index)"
    let copy = UI.button("doc.on.doc", "复制", side: 40, size: 17) { [weak self] in
      UIPasteboard.general.string = self?.original
    }
    [copy, UIView(), next].forEach(actions.addArrangedSubview)
    actions.isHidden = true
    let stack = UI.stack([top, status, body, actions], spacing: 12)
    addSubview(stack)
    stack.snp.makeConstraints { $0.edges.equalToSuperview().inset(17) }
  }
  required init?(coder: NSCoder) { fatalError() }

  func display(_ answer: ComparisonSession.Answer) {
    if answer.running && Date().timeIntervalSince(lastDraw) < 0.07 { return }
    lastDraw = Date()
    original = answer.text
    if answer.completion != nil {
      body.attributedText = MarkdownMessageRenderer.render(answer.text,
        baseFont: .systemFont(ofSize: 16), textColor: Ink.onSurface)
    } else {
      body.text = answer.text
    }
    if let completion = answer.completion {
      status.text = completion.tokens.map { "\($0) tokens" } ?? "已完成"
      actions.isHidden = false
    } else if let failure = answer.failure {
      status.text = failure
      status.textColor = Ink.onErrorContainer
    }
  }
}
