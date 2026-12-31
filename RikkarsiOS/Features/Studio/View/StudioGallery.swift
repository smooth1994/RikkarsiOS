import ImageIO
import SnapKit
import UIKit

/// Decode one visible thumbnail at a time. Album files are immutable and have unique URLs.
actor StudioThumbnails {
  static let shared = StudioThumbnails()
  private let cache = NSCache<NSURL, UIImage>()

  init() {
    cache.totalCostLimit = 32 * 1024 * 1024
    cache.countLimit = 96
  }

  func image(at file: URL) -> UIImage? {
    guard !Task.isCancelled else { return nil }
    if let cached = cache.object(forKey: file as NSURL) { return cached }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: 540,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
      let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    let image = UIImage(cgImage: bitmap)
    cache.setObject(image, forKey: file as NSURL, cost: bitmap.bytesPerRow * bitmap.height)
    return image
  }
}

private final class StudioPhotoCell: UICollectionViewCell {
  private let photo = UIButton(type: .custom)
  private let image = UIImageView()
  private let heart = UIImageView(image: UI.icon("heart.fill", 15))
  private let check = UIImageView()
  private var loading: Task<Void, Never>?
  private var tap: (() -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    photo.backgroundColor = Ink.surfaceContainerHigh
    photo.layer.cornerRadius = 16
    photo.layer.cornerCurve = .continuous
    photo.clipsToBounds = true
    contentView.addSubview(photo)
    photo.snp.makeConstraints { $0.edges.equalToSuperview() }
    photo.addSubview(image)
    image.snp.makeConstraints { $0.edges.equalToSuperview() }
    image.tintColor = Ink.onSurfaceVariant
    for badge in [heart, check] {
      badge.contentMode = .center
      badge.tintColor = .white
      badge.backgroundColor = UIColor.black.withAlphaComponent(0.42)
      badge.layer.cornerRadius = 14
      photo.addSubview(badge)
      badge.snp.makeConstraints { $0.size.equalTo(28) }
    }
    heart.snp.makeConstraints { $0.leading.bottom.equalToSuperview().inset(9) }
    check.snp.makeConstraints { $0.top.trailing.equalToSuperview().inset(9) }
    photo.addAction(UIAction { [weak self] _ in self?.tap?() }, for: .touchUpInside)
  }

  required init?(coder: NSCoder) { fatalError() }

  override func prepareForReuse() {
    super.prepareForReuse()
    loading?.cancel()
    tap = nil
    image.image = nil
  }

  func configure(_ item: StudioEntry, file: URL, selected: Bool?, tap: @escaping () -> Void) {
    self.tap = tap
    photo.accessibilityIdentifier = "studio.result." + item.filename
    photo.accessibilityLabel = item.prompt.isEmpty ? "生成图片" : item.prompt
    photo.accessibilityValue = [item.model, item.favorite ? "已收藏" : ""]
      .filter { !$0.isEmpty }.joined(separator: "，")
    heart.isHidden = !item.favorite
    mark(selected)
    loading?.cancel()
    loading = Task { [weak self] in
      let thumbnail = await StudioThumbnails.shared.image(at: file)
      guard !Task.isCancelled, let self else { return }
      image.contentMode = thumbnail == nil ? .center : .scaleAspectFill
      image.image = thumbnail ?? UI.icon("exclamationmark.triangle", 25)
    }
  }

  func mark(_ selected: Bool?) {
    check.isHidden = selected == nil
    let checked = selected == true
    check.image = UI.icon(checked ? "checkmark" : "circle", checked ? 15 : 21)
    check.backgroundColor = checked ? Ink.primary : UIColor.black.withAlphaComponent(0.42)
    check.tintColor = checked ? Ink.onPrimary : .white
    photo.isSelected = checked
    image.alpha = checked ? 0.68 : 1
    photo.layer.borderWidth = checked ? 3 : 0
    photo.layer.borderColor = Ink.primary.resolvedColor(with: traitCollection).cgColor
  }
}

private final class StudioGroupHeader: UICollectionReusableView {
  let prompt = UI.label("", 15, .semibold, lines: 2)
  let count = UI.label("", 13, color: Ink.onSurfaceVariant)
  override init(frame: CGRect) {
    super.init(frame: frame)
    count.setContentCompressionResistancePriority(.required, for: .horizontal)
    let row = UI.stack([prompt, count], axis: .horizontal, spacing: 12)
    addSubview(row)
    row.snp.makeConstraints {
      $0.leading.trailing.equalToSuperview().inset(3)
      $0.top.bottom.equalToSuperview().inset(10)
    }
  }
  required init?(coder: NSCoder) { fatalError() }
}

final class StudioGallery: UIView, UICollectionViewDataSource {
  var onOpen: ((StudioEntry) -> Void)?
  var onChange: ((StudioLibrary.Change, Set<String>) -> Void)?
  var onShare: (([URL]) -> Void)?
  var onBackup: ((Set<String>) -> Void)?
  var onGroup: (() -> Void)?

  private let root: URL
  private var album = StudioAlbum([], section: .album)
  private var filtering: Task<Void, Never>?
  private var section: StudioAlbum.Section { album.section }
  private var grouped: Bool { album.grouped }
  private var selection: Set<String>?
  private let toolbar = UI.stack(axis: .horizontal)
  private let summary = UI.label("", 15, .medium, color: Ink.onSurfaceVariant)
  private let actions = UI.stack(axis: .horizontal)
  private lazy var grid = UICollectionView(frame: .zero, collectionViewLayout: layout())

  private lazy var column = UI.stack([toolbar, grid, actions], spacing: 10)

  init(root: URL = StudioLibrary.defaultRoot) {
    self.root = root
    super.init(frame: .zero)
    grid.accessibilityIdentifier = "studio.grid"
    grid.backgroundColor = .clear
    grid.alwaysBounceVertical = true
    grid.keyboardDismissMode = .onDrag
    grid.showsVerticalScrollIndicator = false
    grid.register(StudioPhotoCell.self, forCellWithReuseIdentifier: "photo")
    grid.register(
      StudioGroupHeader.self,
      forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
      withReuseIdentifier: "prompt")
    grid.dataSource = self
    summary.accessibilityIdentifier = "studio.count"
    actions.distribution = .fillEqually
    addSubview(column)
    column.snp.makeConstraints { $0.edges.equalToSuperview() }
  }
  required init?(coder: NSCoder) { fatalError() }

  private func layout() -> UICollectionViewLayout {
    UICollectionViewCompositionalLayout { [weak self] _, environment in
      let width = environment.container.effectiveContentSize.width
      let columns = max(2, min(4, Int((width + 10) / 166)))
      let side = max(1, (width - CGFloat(columns - 1) * 10) / CGFloat(columns))
      let size = NSCollectionLayoutSize(
        widthDimension: .absolute(side), heightDimension: .absolute(side))
      let group = NSCollectionLayoutGroup.horizontal(
        layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(side)),
        subitems: Array(repeating: NSCollectionLayoutItem(layoutSize: size), count: columns))
      group.interItemSpacing = .fixed(10)
      let section = NSCollectionLayoutSection(group: group)
      section.interGroupSpacing = 10
      if self?.grouped == true {
        section.boundarySupplementaryItems = [
          NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(48)),
            elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
        ]
      }
      return section
    }
  }

  func show(_ entries: [StudioEntry], section: StudioAlbum.Section, query: String?, grouped: Bool) {
    guard let query, !query.isEmpty else {
      display(StudioAlbum(entries, section: section, query: query, grouped: grouped))
      return
    }
    // Do not allow actions on the previous result while matching a new query.
    filtering?.cancel()
    column.isUserInteractionEnabled = false
    filtering = Task { [weak self] in
      let result = await StudioAlbum.search(
        entries, section: section, query: query, grouped: grouped)
      guard !Task.isCancelled, let self else { return }
      self.filtering = nil
      self.display(result)
    }
  }

  func display(_ album: StudioAlbum) {
    filtering?.cancel()
    filtering = nil
    column.isUserInteractionEnabled = true
    if section != album.section || album.items.isEmpty { selection = nil }
    if selection != nil { selection?.formIntersection(album.items.map(\.filename)) }
    let layoutChanged = grouped != album.grouped
    self.album = album
    if layoutChanged { grid.collectionViewLayout.invalidateLayout() }
    grid.backgroundView = album.items.isEmpty && section != .creation ? emptyState() : nil
    grid.reloadData()
    updateControls()
  }

  func finishSelection() { selection = nil }

  func reset() {
    filtering?.cancel()
    selection = nil
    grid.setContentOffset(.zero, animated: false)
  }

  private func emptyState() -> UIView {
    if album.filtered { return UI.emptyState("magnifyingglass", "没有匹配的图片", "试试其他提示词或模型名") }
    switch section {
    case .favorites: return UI.emptyState("heart", "暂无收藏", "点开相册中的图片，选择「收藏」")
    case .trash: return UI.emptyState("trash", "回收站为空")
    default: return UI.emptyState("photo.on.rectangle", "暂无生成的图片", "聊天和图像创作中生成的图片会保存在这里")
    }
  }

  private func updateControls() {
    toolbar.arrangedSubviews.forEach { $0.removeFromSuperview() }
    actions.arrangedSubviews.forEach { $0.removeFromSuperview() }
    actions.isHidden = selection == nil
    toolbar.isHidden = section == .creation || album.items.isEmpty
    guard !toolbar.isHidden else { return }
    toolbar.addArrangedSubview(summary)
    toolbar.addArrangedSubview(UIView())
    let count = album.items.count
    if let selection {
      summary.text = "已选 \(selection.count) / \(count) 张"
      let all = selection.count == count
      let toggle = UI.pill(all ? "全不选" : "全选") { [weak self] in
        guard let self else { return }
        self.setSelection(all ? [] : Set(self.album.items.map(\.filename)))
      }
      toggle.accessibilityIdentifier = "studio.selectAll"
      toolbar.addArrangedSubview(toggle)
      let cancel = UI.pill("取消", selected: true) { [weak self] in self?.setSelection(nil) }
      cancel.accessibilityIdentifier = "studio.cancelSelection"
      toolbar.addArrangedSubview(cancel)
      if section == .trash {
        action("恢复", "arrow.uturn.backward", "restore") { [weak self] in
          self?.onChange?(.restore, selection)
        }
        action("永久删除", "trash", "purge", destructive: true) { [weak self] in
          self?.onChange?(.purge, selection)
        }
      } else {
        let remove =
          !selection.isEmpty
          && !album.items.contains {
            !$0.favorite && selection.contains($0.filename)
          }
        action("分享", "square.and.arrow.up", "share") { [weak self] in
          guard let self else { return }
          let chosen = self.album.items.filter { selection.contains($0.filename) }
          self.onShare?(chosen.map { self.root.appendingPathComponent($0.filename) })
        }
        action("备份", "archivebox", "backup") { [weak self] in
          self?.onBackup?(selection)
        }
        action(remove ? "取消收藏" : "收藏", remove ? "heart.slash" : "heart", "favorite") {
          [weak self] in self?.onChange?(.favorite(!remove), selection)
        }
        action("回收站", "trash", "trash", destructive: true) { [weak self] in
          self?.onChange?(.trash, selection)
        }
      }
    } else {
      summary.text = album.filtered ? "找到 \(count) 张" : "\(count) 张图片"
      if section == .trash && !album.searching {
        let clear = UI.pill("清空回收站") { [weak self] in
          guard let self else { return }
          self.onChange?(.purge, Set(self.album.items.map(\.filename)))
        }
        clear.accessibilityIdentifier = "studio.emptyTrash"
        clear.configuration?.baseForegroundColor = .systemRed
        toolbar.addArrangedSubview(clear)
      } else if section != .trash {
        let mode = UI.button(
          grouped ? "square.grid.2x2" : "rectangle.grid.1x2",
          grouped ? "网格显示" : "按提示词分组", id: "studio.group", side: 38, size: 17
        ) {
          [weak self] in self?.onGroup?()
        }
        toolbar.addArrangedSubview(mode)
      }
      let start = UI.pill("选择", symbol: "checkmark.circle", selected: true) { [weak self] in
        self?.window?.endEditing(true)
        self?.setSelection([])
      }
      start.accessibilityIdentifier = "studio.select"
      toolbar.addArrangedSubview(start)
    }
  }

  private func action(
    _ title: String, _ icon: String, _ id: String, destructive: Bool = false,
    perform: @escaping () -> Void
  ) {
    let button = UI.pill(title, symbol: title == "取消收藏" ? nil : icon, selected: !destructive, action: perform)
    button.configuration?.contentInsets = .init(top: 10, leading: 4, bottom: 10, trailing: 4)
    if destructive { button.configuration?.baseForegroundColor = .systemRed }
    button.accessibilityIdentifier = "studio.batch." + id
    button.isEnabled = selection?.isEmpty == false
    button.snp.makeConstraints { $0.height.equalTo(46).priority(999) }
    actions.addArrangedSubview(button)
  }

  private func setSelection(_ ids: Set<String>?) {
    selection = ids
    updateControls()
    for path in grid.indexPathsForVisibleItems {
      let entry = album.groups[path.section][path.item]
      (grid.cellForItem(at: path) as? StudioPhotoCell)?.mark(ids?.contains(entry.filename))
    }
  }

  func numberOfSections(in collectionView: UICollectionView) -> Int { album.groups.count }

  func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int)
    -> Int
  {
    album.groups[section].count
  }

  func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath)
    -> UICollectionViewCell
  {
    let cell =
      collectionView.dequeueReusableCell(withReuseIdentifier: "photo", for: indexPath)
      as! StudioPhotoCell
    let item = album.groups[indexPath.section][indexPath.item]
    let file = root.appendingPathComponent(item.filename)
    cell.configure(item, file: file, selected: selection?.contains(item.filename)) { [weak self] in
      guard let self else { return }
      guard var ids = self.selection else {
        self.onOpen?(item)
        return
      }
      if !ids.insert(item.filename).inserted { ids.remove(item.filename) }
      self.setSelection(ids)
    }
    return cell
  }

  func collectionView(
    _ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String,
    at indexPath: IndexPath
  ) -> UICollectionReusableView {
    let header =
      collectionView.dequeueReusableSupplementaryView(
        ofKind: kind, withReuseIdentifier: "prompt", for: indexPath) as! StudioGroupHeader
    let items = album.groups[indexPath.section]
    let prompt = items.first?.prompt ?? ""
    header.prompt.text = prompt.isEmpty ? "无提示词" : prompt
    header.count.text = "\(items.count) 张"
    return header
  }
}
