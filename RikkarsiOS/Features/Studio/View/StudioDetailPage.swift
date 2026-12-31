import ImageIO
import SnapKit
import UIKit

/// A single saved work. Reuse actions return to the editor and never submit a request.
final class StudioDetailPage: UIViewController {
  var onReference: (() -> Void)?
  var onChat: (() -> Void)?
  var onPrompt: (() -> Void)?
  var onReuse: ((ProviderRecord, ImageOptions) -> Void)?
  var onChange: ((StudioLibrary.Change) -> Void)?
  var hasDraft = false
  private let file: URL
  private var item: StudioEntry
  private let column = UI.stack(spacing: 14)
  private let scroll = UIScrollView()
  private let preview = UIImageView()
  private let dimensions = UI.label("", 13, .medium, color: Ink.onSurfaceVariant)
  private let favorite = UIBarButtonItem()

  init(_ item: StudioEntry, file: URL) {
    self.item = item
    self.file = file
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = "作品详情"
    let share = UIBarButtonItem(
      image: UI.icon("square.and.arrow.up"),
      primaryAction: UIAction {
        [weak self] _ in
        guard let self else { return }
        self.share([self.file])
      })
    share.accessibilityLabel = "分享原图"
    favorite.primaryAction = UIAction { [weak self] _ in self?.toggleFavorite() }
    favorite.accessibilityIdentifier = "artwork.favorite"
    navigationItem.rightBarButtonItems = item.deleted ? [share] : [share, favorite]
    refreshFavorite()
    view.addSubview(scroll)
    scroll.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
    let holder = UIView()
    scroll.addSubview(holder)
    holder.snp.makeConstraints {
      $0.edges.equalTo(scroll.contentLayoutGuide)
      $0.width.equalTo(scroll.frameLayoutGuide)
    }
    holder.addSubview(column)
    column.snp.makeConstraints {
      $0.top.equalToSuperview().inset(10)
      $0.bottom.equalToSuperview().inset(22)
      $0.centerX.equalToSuperview()
      $0.width.equalToSuperview().offset(-32).priority(999)
      $0.width.lessThanOrEqualTo(620)
    }
    artwork()
    if !item.deleted {
      let reference = UI.pill("用作参考图", symbol: "photo.badge.plus", selected: true) {
        [weak self] in self?.onReference?()
      }
      reference.accessibilityIdentifier = "artwork.reference"
      let chat = UI.pill("添加到对话", symbol: "bubble.left") { [weak self] in self?.onChat?() }
      chat.accessibilityIdentifier = "artwork.chat"
      let actions = UI.stack([reference, chat], axis: .horizontal, spacing: 10)
      actions.distribution = .fillEqually
      for button in [reference, chat] { button.snp.makeConstraints { $0.height.equalTo(44) } }
      column.addArrangedSubview(actions)
    }
    if !item.prompt.isEmpty { prompt() }
    details()
    let remove = UI.pill(
      item.deleted ? "恢复作品" : "移至回收站",
      symbol: item.deleted ? "arrow.uturn.backward" : "trash"
    ) { [weak self] in
      guard let self else { return }
      if self.item.deleted {
        self.onChange?(.restore)
      } else {
        self.confirm("移至回收站？", detail: "可在创作菜单的回收站中恢复。", button: "移至回收站") {
          [weak self] in self?.onChange?(.trash)
        }
      }
    }
    if !item.deleted { remove.configuration?.baseForegroundColor = .systemRed }
    remove.snp.makeConstraints { $0.height.equalTo(44) }
    column.addArrangedSubview(remove)
  }

  private func artwork() {
    let button = UIButton(type: .custom)
    button.accessibilityIdentifier = "artwork.original"
    button.accessibilityLabel = "查看原图"
    button.layer.cornerRadius = 22
    button.layer.cornerCurve = .continuous
    button.clipsToBounds = true
    button.backgroundColor = Ink.surfaceContainerHigh
    preview.contentMode = .scaleAspectFit
    button.addSubview(preview)
    preview.snp.makeConstraints { $0.edges.equalToSuperview() }
    column.addArrangedSubview(button)
    button.snp.makeConstraints {
      $0.height.equalTo(button.snp.width).multipliedBy(0.91).priority(999)
      $0.height.lessThanOrEqualTo(view.safeAreaLayoutGuide.snp.height).multipliedBy(0.43)
    }
    let zoom = UIImageView(image: UI.icon("arrow.up.left.and.arrow.down.right", 15))
    zoom.contentMode = .center
    zoom.tintColor = .white
    zoom.backgroundColor = UIColor.black.withAlphaComponent(0.46)
    zoom.layer.cornerRadius = 16
    button.addSubview(zoom)
    zoom.snp.makeConstraints {
      $0.size.equalTo(32)
      $0.trailing.bottom.equalToSuperview().inset(12)
    }
    button.addAction(
      UIAction { [weak self] _ in
        guard let self else { return }
        self.push(StudioPreview(file: self.file))
      }, for: .touchUpInside)
    column.setCustomSpacing(9, after: button)
    let date = item.date.formatted(
      .dateTime.year().month().day().hour().minute().locale(Locale(identifier: "zh_CN")))
    let time = UI.label(date, 13, color: Ink.onSurfaceVariant)
    time.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    dimensions.accessibilityIdentifier = "artwork.pixels"
    column.addArrangedSubview(
      UI.stack([time, UIView(), dimensions], axis: .horizontal, spacing: 4))
    Task { [weak self, file] in
      let art = await Self.readPreview(file)
      self?.preview.image = art?.image ?? UI.icon("exclamationmark.triangle", 36)
      self?.dimensions.text = art?.label ?? "原图不可用"
    }
  }

  @concurrent private static func readPreview(_ file: URL) async -> (image: UIImage, label: String)?
  {
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = props[kCGImagePropertyPixelWidth] as? Int,
      let height = props[kCGImagePropertyPixelHeight] as? Int,
      let thumb = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 1280,
          kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    else { return nil }
    let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    let formatted = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    return (UIImage(cgImage: thumb), "\(width) × \(height) · \(formatted)")
  }

  private func card(_ views: [UIView]) -> UIStackView {
    let box = UI.stack(views, spacing: 13)
    box.isLayoutMarginsRelativeArrangement = true
    box.layoutMargins = .init(top: 15, left: 16, bottom: 16, right: 16)
    UI.card(box)
    column.addArrangedSubview(box)
    return box
  }

  private func prompt() {
    let copy = UI.button("doc.on.doc", "复制提示词", id: "artwork.copy", side: 34, size: 16) {
      [weak self] in
      guard let self else { return }
      UIPasteboard.general.string = self.item.prompt
      self.notice("提示词已复制")
    }
    copy.tintColor = Ink.primary
    let title = UI.stack([UI.label("提示词", 17, .semibold), UIView(), copy], axis: .horizontal)
    let prompt = UI.label(item.prompt, 15, color: Ink.onSurfaceVariant, lines: 0)
    prompt.accessibilityIdentifier = "artwork.prompt"
    let box = card([title, prompt])
    box.setCustomSpacing(4, after: title)
    guard !item.deleted else { return }
    let use = UI.pill("使用提示词", symbol: "text.cursor") { [weak self] in
      guard let self else { return }
      if self.hasDraft {
        self.confirm("替换当前描述？", detail: "保留创作页的参考图和生成设置。", button: "替换") {
          [weak self] in self?.onPrompt?()
        }
      } else {
        self.onPrompt?()
      }
    }
    use.accessibilityIdentifier = "artwork.usePrompt"
    let actions = UI.stack([use], axis: .horizontal)
    actions.distribution = .fillEqually
    if let recipe = item.recipe,
      let provider = recipe.resolve(model: item.model, in: StudioModels.available)
    {
      let reuse = UI.pill("复用参数", symbol: "wand.and.stars", selected: true) { [weak self] in
        self?.confirmRecipe(recipe, provider: provider)
      }
      reuse.accessibilityIdentifier = "artwork.reuse"
      actions.addArrangedSubview(reuse)
    }
    box.addArrangedSubview(actions)
    if item.recipe != nil && actions.arrangedSubviews.count == 1 {
      box.addArrangedSubview(
        UI.label(
          "原服务、模型或接口已变更，仍可单独使用提示词。", 13,
          color: Ink.onSurfaceVariant, lines: 0))
    }
  }

  private func confirmRecipe(_ recipe: StudioRecipe, provider: ProviderRecord) {
    let shape = recipe.options.customSize.isEmpty ? recipe.options.ratio : recipe.options.customSize
    var message = "\(provider.name) · \(provider.model)\n\(shape) · 1 张\n\n仅填入创作页，点生成后才会请求服务。"
    if recipe.references > 0 { message += "原作使用的 \(recipe.references) 张参考图需重新添加。" }
    if hasDraft { message += "\n当前描述和参考图会被替换。" }
    let alert = UIAlertController(title: "复用提示词和参数？", message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "取消", style: .cancel))
    alert.addAction(
      UIAlertAction(title: "填入创作页", style: .default) { [weak self] _ in
        self?.onReuse?(provider, recipe.draft)
      })
    present(alert, animated: true)
  }

  private func details() {
    let title = UI.label("创作记录", 17, .semibold)
    let box = card([title])
    func field(_ name: String, _ value: String) {
      guard !value.isEmpty else { return }
      let label = UI.label(name, 14, color: Ink.onSurfaceVariant)
      label.setContentCompressionResistancePriority(.required, for: .horizontal)
      let text = UI.label(value, 14, .medium, lines: 0)
      text.textAlignment = .right
      box.addArrangedSubview(UI.stack([label, UIView(), text], axis: .horizontal))
    }
    field("模型", item.model)
    guard let recipe = item.recipe else {
      box.addArrangedSubview(UI.label("旧版作品没有记录生成参数。", 13, color: Ink.onSurfaceVariant))
      return
    }
    field("来源", recipe.source == .chat ? "对话" : "图像创作")
    field("服务", recipe.serviceName)
    field("接口", ImageAPI(rawValue: recipe.route)?.title ?? recipe.route)
    field(
      recipe.options.customSize.isEmpty ? "所选画幅" : "自定义尺寸",
      recipe.options.customSize.isEmpty ? recipe.options.ratio : recipe.options.customSize)
    field("请求张数", "\(recipe.options.count) 张")
    field("参考图", recipe.references == 0 ? "无" : "\(recipe.references) 张，仅记录数量")
    field("质量", recipe.options.quality)
    field("风格", recipe.options.style)
  }

  private func refreshFavorite() {
    favorite.image = UI.icon(item.favorite ? "heart.fill" : "heart")
    favorite.accessibilityLabel = item.favorite ? "取消收藏" : "收藏"
    favorite.tintColor = item.favorite ? .systemPink : Ink.primary
  }

  private func toggleFavorite() {
    let value = !item.favorite
    favorite.isEnabled = false
    Task {
      defer { favorite.isEnabled = true }
      do {
        let library = try await StudioStore.shared.apply(.favorite(value), to: [item.filename])
        guard
          let updated = library.entries.first(where: { $0.filename == item.filename && !$0.deleted }
          )
        else {
          throw StudioBackup.Failure.changed
        }
        item = updated
        refreshFavorite()
      } catch { notice("收藏失败", error.localizedDescription) }
    }
  }
}
