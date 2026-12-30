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

