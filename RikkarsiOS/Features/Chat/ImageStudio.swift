import ImageIO
import PhotosUI
import SnapKit
import UIKit

struct StudioEntry: Codable {
  let filename: String
  let prompt: String
  let model: String
  let date: Date
  var favorite: Bool
  var deleted: Bool
}

struct StudioLibrary {
  let root: URL
  private(set) var entries: [StudioEntry] = []
  var catalog: URL { root.appendingPathComponent("catalog.json") }
  init(
    root: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("GeneratedImages")
  ) throws {
    self.root = root
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let previous =
      FileManager.default.fileExists(atPath: catalog.path)
      ? try JSONDecoder().decode([StudioEntry].self, from: Data(contentsOf: catalog)) : []
    for folder in ["", "Favorites"] {
      let path = folder.isEmpty ? root : root.appendingPathComponent(folder)
      guard FileManager.default.fileExists(atPath: path.path) else { continue }
      for file in try FileManager.default.contentsOfDirectory(
        at: path, includingPropertiesForKeys: [.creationDateKey]) where file.pathExtension == "png"
      {
        let name = (folder.isEmpty ? "" : folder + "/") + file.lastPathComponent
        let date =
          (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        entries.append(
          previous.first { $0.filename == name }
            ?? StudioEntry(
              filename: name, prompt: "", model: "", date: date, favorite: !folder.isEmpty,
              deleted: false))
      }
    }
    entries.sort { $0.date > $1.date }
  }
  func url(_ entry: StudioEntry) -> URL { root.appendingPathComponent(entry.filename) }
  mutating func add(_ data: Data, prompt: String, model: String) throws -> String {
    let name = UUID().uuidString + ".png"
    let item = StudioEntry(
      filename: name, prompt: prompt, model: model, date: Date(), favorite: false, deleted: false)
    try data.write(to: url(item), options: [.atomic, .completeFileProtection])
    try save([item] + entries)
    return name
  }
  mutating func update(_ item: StudioEntry, change: (inout StudioEntry) -> Void) throws {
    var copy = entries
    guard let index = copy.firstIndex(where: { $0.filename == item.filename }) else { return }
    change(&copy[index])
    try save(copy)
  }
  mutating func clearTrash() throws {
    for item in entries where item.deleted { try FileManager.default.removeItem(at: url(item)) }
    try save(entries.filter { !$0.deleted })
  }
  private mutating func save(_ values: [StudioEntry]) throws {
    try JSONEncoder().encode(values).write(
      to: catalog, options: [.atomic, .completeFileProtection])
    entries = values
  }
}

@MainActor
final class ImageGenerationViewController: UIViewController, UITextViewDelegate,
  PHPickerViewControllerDelegate
{
  private var provider: ProviderRecord?
  private var library: StudioLibrary?
  private var references: [Data] = []
  private var recent: [String] = []
  private var job: Task<Void, Never>?
  private var studioSection = 0
  private var grouped = ChatPreferences.flag("images.grouped")
  private let scroll = UIScrollView()
  private let results = UI.stack(spacing: 12)
  private let input = UITextView()
  private let placeholder = UI.label("描述您想要生成的图片...", 14, color: Ink.outline)
  private let composer = UI.stack()
  private let tabs = UI.stack(axis: .horizontal)
  private let referenceBar = UI.stack(axis: .horizontal)
  private lazy var search = UI.search("搜索图片", target: self, action: #selector(reload))
  private lazy var modelButton = UI.button("cube", "选择图像模型") { [weak self] in self?.pickModel() }
  private lazy var send = UI.button("arrow.up", "生成图片", side: 40) { [weak self] in self?.submit() }
  private var inputHeight: Constraint?
  private var size = UserDefaults.standard.string(forKey: "images.size") ?? "1024x1024"
  private var count = max(1, UserDefaults.standard.integer(forKey: "images.count"))
  private var quality = UserDefaults.standard.string(forKey: "images.quality") ?? ""
  private var style = UserDefaults.standard.string(forKey: "images.style") ?? ""

  override func viewDidLoad() {
    super.viewDidLoad()
    do { library = try StudioLibrary() } catch { notice("无法读取相册", error.localizedDescription) }
    let selected = ChatPreferences.strings("images.model")
    if selected.count == 2,
      var record = try? ChatPreferences.providers().first(where: {
        $0.id == selected[0] && $0.api == .openAI
      })
    {
      record.model = selected[1]
      provider = record
    }
    navigationItem.rightBarButtonItems = [
      UIBarButtonItem(
        image: UI.icon("ellipsis"), primaryAction: UIAction { [weak self] _ in self?.options() }),
      UIBarButtonItem(
        image: UI.icon("magnifyingglass"),
        primaryAction: UIAction { [weak self] _ in
          guard let self else { return }
          if self.studioSection == 0 { self.studioSection = 1 }
          self.search.isHidden.toggle()
          if !self.search.isHidden {
            self.search.becomeFirstResponder()
          } else {
            self.search.text = ""
            self.search.resignFirstResponder()
          }
          self.reload()
        }),
    ]
    search.isHidden = true
    scroll.addSubview(results)
    scroll.keyboardDismissMode = .interactive
    results.snp.makeConstraints {
      $0.edges.equalTo(scroll.contentLayoutGuide).inset(2)
      $0.width.equalTo(scroll.frameLayoutGuide).offset(-4)
    }
    input.backgroundColor = .clear
    input.layer.cornerRadius = 16
    input.layer.borderWidth = 0.8
    input.layer.borderColor = Ink.outline.cgColor
    input.font = .systemFont(ofSize: 14)
    input.accessibilityIdentifier = "studio.prompt"
    input.textContainerInset = .init(top: 16, left: 12, bottom: 16, right: 12)
    input.delegate = self
    input.addSubview(placeholder)
    placeholder.snp.makeConstraints { $0.leading.top.equalToSuperview().inset(17) }
    input.snp.makeConstraints { inputHeight = $0.height.equalTo(54).constraint }
    composer.addArrangedSubview(UI.horizontalScroll(referenceBar, height: 60))
    composer.addArrangedSubview(input)
    let settings = UI.button("wrench.and.screwdriver", "生成设置") { [weak self] in self?.configure() }
    let add = UI.button("plus", "添加参考图") { [weak self] in self?.pickReference() }
    let quick = UI.button("bolt", "图像快捷消息") { [weak self] in self?.quickPrompts() }
    send.layer.cornerRadius = 20
    composer.addArrangedSubview(
      UI.stack([modelButton, settings, add, quick, UIView(), send], axis: .horizontal, spacing: 6))
    tabs.distribution = .fillEqually
    let layout = UI.stack([search, scroll, composer, tabs], spacing: 14)
    view.addSubview(layout)
    layout.snp.makeConstraints {
      $0.leading.trailing.equalTo(view.safeAreaLayoutGuide).inset(16)
      $0.top.equalTo(view.safeAreaLayoutGuide).offset(12)
      $0.bottom.equalTo(view.keyboardLayoutGuide.snp.top).offset(-4)
    }
    reload()
  }
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    if isMovingFromParent { job?.cancel() }
  }

  @objc private func reload() {
    title = ["图片生成", "相册", "空间", "回收站"][studioSection]
    tabs.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for (i, item) in [("paintpalette", "图片生成"), ("photo", "相册"), ("heart", "空间")].enumerated() {
      let button = UI.pill(item.1, symbol: item.0, selected: studioSection == i) { [weak self] in
        self?.view.endEditing(true)
        self?.studioSection = i
        self?.search.isHidden = true
        self?.search.text = ""
        self?.reload()
      }
      button.configuration?.imagePlacement = .top
      button.configuration?.imagePadding = 6
      button.configuration?.background.strokeWidth = 0
      button.configuration?.background.cornerRadius = 22
      if studioSection != i { button.configuration?.background.backgroundColor = .clear }
      button.accessibilityIdentifier = "studio.tab.\(i)"
      tabs.addArrangedSubview(button)
    }
    composer.isHidden = studioSection != 0
    modelButton.setImage(
      provider.map { UI.logo($0.model, size: 24) } ?? UI.icon("cube"), for: .normal)
    modelButton.accessibilityValue = provider?.model
    referenceBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
    composer.arrangedSubviews.first?.isHidden = references.isEmpty
    for (i, data) in references.enumerated() {
      let button = UIButton(type: .custom)
      button.setImage(UIImage(data: data), for: .normal)
      button.imageView?.contentMode = .scaleAspectFill
      button.layer.cornerRadius = 8
      button.clipsToBounds = true
      button.snp.makeConstraints { $0.width.height.equalTo(56) }
      button.accessibilityLabel = "移除参考图 \(i+1)"
      button.addAction(
        UIAction { [weak self] _ in
          self?.references.remove(at: i)
          self?.reload()
        }, for: .touchUpInside)
      referenceBar.addArrangedSubview(button)
    }
    textViewDidChange(input)
    results.arrangedSubviews.forEach { $0.removeFromSuperview() }
    var items = (library?.entries ?? []).filter { item in
      if studioSection == 3 { return item.deleted }
      return !item.deleted
        && (studioSection == 0
          ? recent.contains(item.filename) : studioSection == 1 || item.favorite)
    }
    if let text = search.text, !text.isEmpty {
      items = items.filter { ($0.model + $0.prompt).localizedCaseInsensitiveContains(text) }
    }
    if studioSection == 0 && job != nil {
      results.addArrangedSubview(
        UI.tile("stop.circle", "生成中", "点击停止生成") { [weak self] in self?.job?.cancel() })
    }
    if studioSection == 3 && !items.isEmpty {
      results.addArrangedSubview(
        UI.pill("清空回收站", symbol: "trash") { [weak self] in
          self?.confirm("清空回收站？", detail: "将彻底删除回收站内的所有图片和记录，无法恢复。", button: "清空") {
            do {
              try self?.library?.clearTrash()
              self?.reload()
            } catch { self?.notice("清空失败", error.localizedDescription) }
          }
        })
    }
    scroll.viewWithTag(8103)?.removeFromSuperview()
    if items.isEmpty && results.arrangedSubviews.isEmpty {
      let icon = UIImageView(image: UI.icon(studioSection == 2 ? "heart" : "photo", 50))
      icon.tintColor = Ink.onSurfaceVariant
      icon.contentMode = .center
      let text = search.isHidden ? ["暂无生成的图片", "暂无生成的图片", "暂无收藏", "回收站为空"][studioSection] : "无结果"
      let label = UI.label(text, 16, color: Ink.onSurfaceVariant)
      label.textAlignment = .center
      let empty = UI.stack([icon, label], spacing: 16)
      empty.tag = 8103
      scroll.addSubview(empty)
      empty.snp.makeConstraints { $0.center.equalTo(scroll.frameLayoutGuide) }
    }
    var group: String?
    var available: [UIView] = []
    for item in items {
      if grouped && group != item.prompt {
        group = item.prompt
        results.addArrangedSubview(
          UI.label(item.prompt.isEmpty ? "无提示词" : item.prompt, 14, .medium, lines: 3))
        available.removeAll()
      }
      if available.isEmpty {
        available = [UIView(), UIView()]
        let line = UI.stack(available, axis: .horizontal, spacing: 10)
        line.distribution = .fillEqually
        for slot in available { slot.snp.makeConstraints { $0.height.equalTo(slot.snp.width) } }
        results.addArrangedSubview(line)
      }
      let slot = available.removeFirst()
      let photo = UIButton(type: .custom)
      photo.backgroundColor = Ink.surfaceContainerHigh
      photo.imageView?.contentMode = .scaleAspectFill
      photo.clipsToBounds = true
      photo.layer.cornerRadius = 14
      photo.accessibilityLabel = item.prompt.isEmpty ? "生成图片" : item.prompt
      if let file = library?.url(item), let src = CGImageSourceCreateWithURL(file as CFURL, nil),
        let thumb = CGImageSourceCreateThumbnailAtIndex(
          src, 0,
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 460,
          ] as CFDictionary)
      {
        photo.setImage(UIImage(cgImage: thumb), for: .normal)
      }
      photo.addAction(UIAction { [weak self] _ in self?.actions(item) }, for: .touchUpInside)
      slot.addSubview(photo)
      photo.snp.makeConstraints { $0.edges.equalToSuperview() }
    }
  }
  func textViewDidChange(_ textView: UITextView) {
    placeholder.isHidden = !input.text.isEmpty
    if input.bounds.width > 0 {
      let height = input.sizeThatFits(
        CGSize(width: input.bounds.width, height: .greatestFiniteMagnitude)
      ).height
      inputHeight?.update(offset: min(140, max(54, height)))
      input.isScrollEnabled = height > 140
    }
    send.isEnabled =
      job != nil || !input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    send.setImage(UI.icon(job == nil ? "arrow.up" : "stop.fill"), for: .normal)
    send.backgroundColor = send.isEnabled ? Ink.primary : Ink.surfaceContainerHigh
    send.tintColor = send.isEnabled ? Ink.onPrimary : Ink.onSurfaceVariant
    send.accessibilityLabel = job == nil ? "生成图片" : "取消生成"
  }
  private func pickModel() {
    let providers = ((try? ChatPreferences.providers()) ?? []).filter { $0.api == .openAI }
    var choices = providers.map { record -> (String, () -> Void) in
      (
        record.name,
        { [weak self] in
          guard let self else { return }
          let model = self.provider?.id == record.id ? self.provider?.model : nil
          self.ask("图片模型 ID", value: model ?? record.model) { name in
            guard !name.isEmpty else { return }
            var selected = record
            selected.model = name
            self.provider = selected
            UserDefaults.standard.set([record.id, name], forKey: "images.model")
            self.reload()
          }
        }
      )
    }
    choices.append(("配置提供商", { [weak self] in self?.push(ProviderSettingsViewController()) }))
    choose("选择图像服务", options: choices, message: "支持兼容 OpenAI 的图片生成和编辑接口。")
  }
  private func configure() {
    let alert = UIAlertController(title: "生成设置", message: "尺寸、张数、质量、风格", preferredStyle: .alert)
    for (hint, value) in [
      ("尺寸", size), ("张数 1–4", String(count)), ("质量（可选）", quality), ("风格（可选）", style),
    ] {
      alert.addTextField {
        $0.placeholder = hint
        $0.text = value
        $0.autocapitalizationType = .none
        $0.autocorrectionType = .no
      }
    }
    alert.addAction(UIAlertAction(title: "取消", style: .cancel))
    alert.addAction(
      UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
        guard let self, let fields = alert?.textFields else { return }
        let values = fields.map { ($0.text ?? "").trimmingCharacters(in: .whitespaces) }
        guard values[0].range(of: #"^\d{2,5}x\d{2,5}$"#, options: .regularExpression) != nil,
          let count = Int(values[1]), (1...4).contains(count)
        else {
          self.notice("请填写如 1024x1024 的尺寸以及 1 到 4 的张数")
          return
        }
        self.size = values[0]
        self.count = count
        self.quality = values[2]
        self.style = values[3]
        for (i, key) in ["size", "count", "quality", "style"].enumerated() {
          UserDefaults.standard.set(values[i], forKey: "images." + key)
        }
      })
    present(alert, animated: true)
  }
  private func options() {
    choose(
      "菜单",
      options: [
        ("管理图像快捷消息", { [weak self] in self?.push(TextLibrary(key: "image", title: "图像快捷消息")) }),
        (
          grouped ? "网格显示" : "分组显示",
          { [weak self] in
            guard let self else { return }
            self.grouped.toggle()
            UserDefaults.standard.set(self.grouped, forKey: "images.grouped")
            self.reload()
          }
        ),
        (
          "回收站",
          { [weak self] in
            self?.studioSection = 3
            self?.search.text = ""
            self?.reload()
          }
        ),
      ])
  }
  private func quickPrompts() {
    let items = TextLibrary.load("image")
    if items.isEmpty {
      push(TextLibrary(key: "image", title: "图像快捷消息"))
      return
    }
    choose(
      "图像快捷消息",
      options: items.map { item in
        (item.name, { [weak self] in self?.input.insertText(item.prompt) })
      })
  }
  private func pickReference() {
    var config = PHPickerConfiguration()
    config.filter = .images
    config.selectionLimit = 0
    let picker = PHPickerViewController(configuration: config)
    picker.delegate = self
    present(picker, animated: true)
  }
  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    for item in results {
      item.itemProvider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
        guard let image = object as? UIImage, let data = image.jpegData(compressionQuality: 0.85)
        else { return }
        DispatchQueue.main.async {
          self?.references.append(data)
          self?.reload()
        }
      }
    }
  }
  private func actions(_ item: StudioEntry) {
    guard let file = library?.url(item) else { return }
    var choices: [(String, () -> Void)] = [
      ("查看原图", { [weak self] in self?.push(StudioPreview(file: file)) }),
      ("分享", { [weak self] in self?.share([file]) }),
    ]
    if !item.deleted {
      choices.append(
        (
          item.favorite ? "取消收藏" : "收藏",
          { [weak self] in
            do {
              try self?.library?.update(item) { $0.favorite.toggle() }
              self?.reload()
            } catch { self?.notice("收藏失败", error.localizedDescription) }
          }
        ))
      choices.append(
        (
          "用作参考图",
          { [weak self] in
            guard let image = UIImage(contentsOfFile: file.path),
              let data = image.jpegData(compressionQuality: 0.9)
            else { return }
            self?.references.append(data)
            self?.studioSection = 0
            self?.search.isHidden = true
            self?.search.text = ""
            self?.reload()
          }
        ))
      if !item.prompt.isEmpty {
        choices.append(
          (
            "使用提示词",
            { [weak self] in
              self?.input.text = item.prompt
              self?.studioSection = 0
              self?.search.isHidden = true
              self?.search.text = ""
              self?.reload()
            }
          ))
      }
    }
    choices.append(
      (
        item.deleted ? "恢复" : "移至回收站",
        { [weak self] in
          do {
            try self?.library?.update(item) { $0.deleted.toggle() }
            self?.reload()
          } catch { self?.notice("更新失败", error.localizedDescription) }
        }
      ))
    choose(item.model.isEmpty ? "图片" : item.model, options: choices, message: item.prompt)
  }
  private func submit() {
    if let job {
      job.cancel()
      return
    }
    guard let chosen = provider,
      var latest = try? ChatPreferences.providers().first(where: {
        $0.id == chosen.id && $0.api == .openAI
      })
    else {
      pickModel()
      return
    }
    guard library != nil else {
      notice("请先检查相册存储")
      return
    }
    latest.model = chosen.model
    let text = input.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let attachments = references
    view.endEditing(true)
    job = Task { [weak self] in
      guard let self else { return }
      defer {
        self.job = nil
        self.reload()
      }
      do {
        let images = try await OpenAICompatibleImageGenerator().generate(
          prompt: text, model: chosen.model, provider: latest, count: count, size: size,
          quality: quality, style: style, references: attachments)
        try Task.checkCancellation()
        for image in images {
          if let data = image.pngData(),
            let name = try library?.add(data, prompt: text, model: chosen.model)
          {
            recent.append(name)
          }
        }
      } catch { if !Task.isCancelled { notice("图片生成失败", error.localizedDescription) } }
    }
    reload()
  }
}

private final class StudioPreview: UIViewController {
  let file: URL
  init(file: URL) {
    self.file = file
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "查看原图"
    let image = UIImageView(image: UIImage(contentsOfFile: file.path))
    image.contentMode = .scaleAspectFit
    view.addSubview(image)
    image.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      image: UI.icon("square.and.arrow.up"),
      primaryAction: UIAction { [weak self] _ in
        if let self { self.share([self.file]) }
      })
  }
}
