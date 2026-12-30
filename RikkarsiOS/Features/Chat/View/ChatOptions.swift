import CryptoKit
import PhotosUI
import SnapKit
import UIKit
import UniformTypeIdentifiers

enum ChatImage: String, CaseIterable {
  case background = "会话背景"
  case avatar = "助手头像"

  func url(_ thread: String) -> URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let hash = SHA256.hash(data: Data((rawValue + thread).utf8)).map { String(format: "%02x", $0) }
      .joined()
    return base.appendingPathComponent("chat-image-" + hash + ".jpg")
  }

  func read(_ id: String) -> UIImage? {
    UIImage(contentsOfFile: url(id).path)
  }

  func write(_ image: UIImage, id: String) throws {
    let limit: CGFloat = self == .avatar ? 256 : 1800
    let scale = min(1, limit / max(1, max(image.size.width, image.size.height)))
    let bounds = CGRect(
      origin: .zero,
      size: CGSize(width: image.size.width * scale, height: image.size.height * scale))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: bounds.size, format: format)
    let data = renderer.jpegData(withCompressionQuality: 0.85) { _ in image.draw(in: bounds) }
    try data.write(to: url(id), options: [.atomic, .completeFileProtection])
  }
}

@MainActor
final class FileOptionsPage: MaterialPage {
  weak var chat: ChatViewController?
  typealias Option = (String, String, (ChatViewController) -> Void)
  override func viewDidLoad() {
    super.viewDidLoad()
    guard let chat else { return }
    view.backgroundColor = Ink.surfaceContainerLow
    sheetPresentationController?.prefersGrabberVisible = true
    sheetPresentationController?.preferredCornerRadius = 28
    column.spacing = 9
    var options: [Option] = [
      ("camera", "拍照", { $0.takePhoto() }),
      ("photo", "照片", { $0.pickPhotos() }),
    ]
    if chat.provider.api == .google || chat.provider.astraVideo {
      options.append(("video", "视频", { $0.pickPhotos(video: true) }))
    }
    if chat.provider.apiType == "google" {
      options.append(("waveform", "音频", { $0.pickMedia(.audio) }))
    }
    options.append(("doc", "上传文件", { $0.chooseImages() }))
    options.append(("waveform.circle", "语音模式", { $0.toggleVoiceMode() }))
    options.append(("photo.on.rectangle.angled", "图像创作", { $0.studio(copyDraft: true) }))
    options.append(("rectangle.split.2x1", "多模型对比", { $0.push(ComparisonPage(prompt: $0.inputViewBox.text)) }))
    if chat.quickButton.isHidden {
      options.append(("bolt", "快捷消息", { $0.quickMessages() }))
    }
    if !chat.provider.isImageModel && chat.draftButton.isHidden && chat.draftButton.isEnabled {
      options.append(("wand.and.stars", "回复草稿", { $0.generateDraft() }))
    }
    for i in stride(from: 0, to: options.count, by: 3) {
      let row = UI.stack(axis: .horizontal, spacing: 16)
      row.distribution = .fillEqually
      for j in i..<i + 3 {
        guard options.indices.contains(j) else {
          row.addArrangedSubview(UIView())
          continue
        }
        let (symbol, name, perform) = options[j]
        let icon = UIImageView(image: UI.icon(symbol, 23))
        icon.tintColor = Ink.primary
        icon.contentMode = .center
        icon.layer.cornerRadius = 18
        icon.backgroundColor = Ink.surfaceBright
        icon.snp.makeConstraints { $0.height.equalTo(58) }
        let label = UI.label(name, 13)
        label.textAlignment = .center
        let content = UI.stack([icon, label], spacing: 4)
        content.isUserInteractionEnabled = false
        let button = UIButton(primaryAction: UIAction { [weak self] _ in self?.run(perform) })
        button.accessibilityLabel = name
        button.addSubview(content)
        content.snp.makeConstraints { $0.edges.equalToSuperview() }
        row.addArrangedSubview(button)
      }
      add(row)
    }
    let separator = UIView()
    separator.backgroundColor = Ink.outlineVariant
    separator.snp.makeConstraints { $0.height.equalTo(1) }
    add(separator)
    func item(
      _ symbol: String, _ name: String, _ detail: String? = nil,
      action: @escaping (ChatViewController) -> Void
    ) -> UIButton {
      let button = UI.tile(symbol, name, detail) { [weak self] in self?.run(action) }
      button.configuration?.background.backgroundColor = Ink.surfaceBright
      return button
    }
    let folders = (try? AppDatabase.shared.workspaces()) ?? []
    if !folders.isEmpty {
      let current = UserDefaults.standard.string(forKey: "chat.workspace." + chat.conversation.id)
      add(
        item(
          "folder", "工作区",
          folders.first { $0.id == current }?.name ?? (current == nil ? "全部授权目录" : "未绑定")
        ) { owner in
          let key = "chat.workspace." + owner.conversation.id
          var choices: [(String, () -> Void)] = folders.map { folder in
            (folder.name, { UserDefaults.standard.set(folder.id, forKey: key) })
          }
          choices += [
            ("解除绑定", { UserDefaults.standard.set("", forKey: key) }),
            ("全部授权目录", { UserDefaults.standard.removeObject(forKey: key) }),
            ("管理工作区", { owner.push(WorkspaceLibraryViewController()) }),
          ]
          owner.choose("工作区", options: choices)
        })
    }
    let servers = ((try? AppDatabase.shared.mcpServers()) ?? []).filter(\.enabled)
    if !servers.isEmpty {
      add(
        item("network", "MCP") { owner in
          let key = "chat.mcp." + owner.conversation.id
          let choices = servers.map { server -> (String, () -> Void) in
            let enabled = !ChatPreferences.strings(key).contains(server.id)
            return ((enabled ? "✓ " : "") + server.name, { ChatPreferences.toggle(key, server.id) })
          }
          owner.choose("当前会话的 MCP 服务", options: choices)
        })
    }
    let appearance = UI.stack(
      [
        item("photo", "会话背景") { $0.editImage(.background) },
        item("person.circle", "助手头像") { $0.editImage(.avatar) },
      ], axis: .horizontal, spacing: 12)
    appearance.distribution = .fillEqually
    add(appearance)
    add(
      item("shippingbox", "扩展管理") { owner in
        owner.choose(
          "扩展管理",
          options: [
            ("快捷消息", { owner.quickMessages() }),
            ("提示词", { owner.showPromptPresets() }),
            ("Agent Skills", { owner.push(SkillLibraryViewController()) }),
            ("全部扩展", { owner.push(ExtensionsPage()) }),
          ])
      })
    add(item("archivebox", "压缩历史") { $0.compressionOptions() })
    add(item("rectangle.on.rectangle", "对话工具") { $0.openDrawer(right: true) })
    if #available(iOS 16.0, *) {
      let extraRows = max(0, (options.count + 2) / 3 - 2)
      let height = CGFloat(490 + extraRows * 92 + (folders.isEmpty ? 0 : 80) + (servers.isEmpty ? 0 : 62))
      sheetPresentationController?.detents = [.custom { min($0.maximumDetentValue, height) }, .large()]
    } else {
      sheetPresentationController?.detents = [.large()]
    }
  }
  private func run(_ action: @escaping (ChatViewController) -> Void) {
    guard let chat else { return }
    dismiss(animated: true) { action(chat) }
  }
}

extension ChatViewController {
  func pickMedia(_ type: UTType) {
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [type], asCopy: true)
    picker.delegate = self
    present(picker, animated: true)
  }
  func reloadImages() {
    assistantAvatar = ChatImage.avatar.read(conversation.id)
    backdrop.image = ChatImage.background.read(conversation.id)
    backdrop.alpha = CGFloat(
      UserDefaults.standard.object(forKey: "chat.opacity." + conversation.id) as? Double ?? 0.35)
  }
  func editImage(_ kind: ChatImage) {
    let key = "chat.opacity." + conversation.id
    var choices: [(String, () -> Void)] = [
      (
        "从照片中选择",
        { [weak self] in
          self?.pickingImage = kind
          self?.pickPhotos()
        }
      )
    ]
    if kind.read(conversation.id) != nil {
      if kind == .background {
        choices.append(
          (
            "背景透明度",
            { [weak self] in
              self?.choose(
                "背景透明度",
                options: [10, 20, 35, 50, 65, 80, 100].map { percent in
                  (
                    "\(percent)%",
                    {
                      UserDefaults.standard.set(Double(percent) / 100, forKey: key)
                      self?.reloadImages()
                    }
                  )
                })
            }
          ))
      }
      choices.append(
        (
          "恢复默认",
          { [weak self] in
            guard let self else { return }
            do {
              try FileManager.default.removeItem(at: kind.url(self.conversation.id))
              if kind == .background { UserDefaults.standard.removeObject(forKey: key) }
              self.reloadImages()
              self.renderSavedMessages()
            } catch { self.notice("移除失败", error.localizedDescription) }
          }
        ))
    }
    choose(kind.rawValue, options: choices, message: "仅对当前会话生效，清除设置后恢复默认。")
  }

  func compressionOptions() {
    guard !busy else {
      notice("请先停止当前任务")
      return
    }
    let alert = UIAlertController(
      title: "压缩对话历史", message: "保留原始消息，后续请求使用摘要和最近的消息。", preferredStyle: .alert)
    alert.addTextField {
      $0.placeholder = "保留最近的消息数，默认 2"
      $0.keyboardType = .numberPad
    }
    alert.addTextField {
      $0.placeholder = "目标 Token 数，默认 1000"
      $0.keyboardType = .numberPad
    }
    alert.addTextField { $0.placeholder = "附加说明（可选）" }
    alert.addAction(UIAlertAction(title: "取消", style: .cancel))
    alert.addAction(
      UIAlertAction(title: "压缩", style: .default) { [weak self, weak alert] _ in
        guard let fields = alert?.textFields else { return }
        let values = fields.map { $0.text ?? "" }
        guard let keep = Int(values[0].isEmpty ? "2" : values[0]), keep >= 0,
          let size = Int(values[1].isEmpty ? "1000" : values[1]), (1...12000).contains(size)
        else {
          self?.notice("请检查消息数和目标 Token 数")
          return
        }
        self?.compressContext(keep: keep, size: size, instructions: values[2])
      })
    present(alert, animated: true)
  }
}
