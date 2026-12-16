import SnapKit
import UIKit

@MainActor
final class LongEditor: UIViewController {
  let editor = UITextView()
  let onSave: (String) -> Void
  init(title: String, text: String, onSave: @escaping (String) -> Void) {
    self.onSave = onSave
    super.init(nibName: nil, bundle: nil)
    self.title = title
    editor.text = text
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidLoad() {
    super.viewDidLoad()
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      title: "取消", primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "保存",
      primaryAction: UIAction { [weak self] _ in
        guard let self else { return }
        let text = self.editor.text ?? ""
        self.dismiss(animated: true) { self.onSave(text) }
      })
    view.backgroundColor = Ink.surfaceContainer
    view.tintColor = Ink.primary
    editor.font = .systemFont(ofSize: 16)
    editor.backgroundColor = Ink.surfaceBright
    editor.layer.cornerRadius = 18
    editor.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 16, right: 12)
    view.addSubview(editor)
    editor.snp.makeConstraints {
      $0.top.leading.trailing.equalTo(view.safeAreaLayoutGuide).inset(12)
      $0.bottom.equalTo(view.keyboardLayoutGuide.snp.top).offset(-12)
    }
  }
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    editor.becomeFirstResponder()
  }
}

@MainActor
final class TextLibrary: MaterialPage {
  let key: String
  init(key: String, title: String) {
    self.key = key
    super.init(nibName: nil, bundle: nil)
    self.title = title
  }
  required init?(coder: NSCoder) { fatalError() }
  static func url(_ key: String) -> URL {
    if key == "prompt" { return ChatViewController.promptPresetURL }
    return ChatViewController.promptPresetURL.deletingLastPathComponent().appendingPathComponent(
      key == "image" ? "image-messages.json" : "quick-messages.json")
  }
  static func load(_ key: String) -> [ChatPromptPreset] {
    (try? JSONDecoder().decode([ChatPromptPreset].self, from: Data(contentsOf: url(key)))) ?? []
  }
  override func viewDidLoad() {
    super.viewDidLoad()
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      systemItem: .add, primaryAction: UIAction { [weak self] _ in self?.edit(nil) })
    reload()
  }
  func reload() {
    clear()
    let items = Self.load(key)
    if items.isEmpty {
      add(UI.tile("plus", "添加" + (title ?? "")) { [weak self] in self?.edit(nil) })
    }
    for item in items {
      add(
        UI.tile(
          key == "prompt" ? "text.bubble" : "bolt", item.name, String(item.prompt.prefix(150))
        ) { [weak self] in
          self?.choose(
            item.name,
            options: [
              ("编辑", { [weak self] in self?.edit(item) }),
              ("复制", { UIPasteboard.general.string = item.prompt }),
              (
                "删除",
                { [weak self] in
                  self?.confirm("删除“\(item.name)”？") {
                    self?.save(items.filter { $0.id != item.id })
                  }
                }
              ),
            ])
        })
    }
  }
  func edit(_ item: ChatPromptPreset?) {
    ask("名称", value: item?.name ?? "") { [weak self] name in
      guard let self, !name.isEmpty else { return }
      let editor = LongEditor(title: name, text: item?.prompt ?? "") { [weak self] value in
        guard let self, !value.isEmpty else { return }
        var items = Self.load(self.key)
        let record = ChatPromptPreset(id: item?.id ?? UUID().uuidString, name: name, prompt: value)
        if let i = items.firstIndex(where: { $0.id == record.id }) {
          items[i] = record
        } else {
          items.append(record)
        }
        self.save(items)
      }
      self.present(UINavigationController(rootViewController: editor), animated: true)
    }
  }
  func save(_ items: [ChatPromptPreset]) {
    do {
      try JSONEncoder().encode(items).write(to: Self.url(key), options: .atomic)
      reload()
    } catch { notice("保存失败", error.localizedDescription) }
  }
}
