import SnapKit
import UIKit
import UniformTypeIdentifiers

/// Keeps image archives separate from chat JSON and Android imports.
final class StudioBackupPage: MaterialPage, UIDocumentPickerDelegate {
  private let selection: Set<String>?
  private var operation: Task<Void, Never>?
  private var temporaryExport: URL?
  private var importedCopy: URL?
  private var busy = false

  init(selection: Set<String>? = nil) {
    self.selection = selection
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = selection == nil ? "创作备份" : "备份所选作品"
    refresh()
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if isMovingFromParent || navigationController == nil {
      operation?.cancel()
      cleanUp()
    }
  }

  private func refresh() {
    run("正在统计原图") { [selection] in
      try await StudioStore.shared.inventory(selection: selection)
    } finished: { page, inventory in
      page.render(inventory)
    }
  }

  private func render(_ inventory: StudioBackup.Inventory) {
    clear()
    let items = inventory.items
    let count = items.count
    let favorites = items.filter(\.favorite).count
    let hero = UI.stack(spacing: 9)
    hero.isLayoutMarginsRelativeArrangement = true
    hero.layoutMargins = .init(top: 20, left: 20, bottom: 20, right: 20)
    hero.backgroundColor = Ink.primaryContainer
    hero.layer.cornerCurve = .continuous
    hero.layer.cornerRadius = 24
    let icon = UIImageView(image: UI.icon("photo.stack", 23))
    icon.tintColor = Ink.onPrimaryContainer
    let label = UI.label(
      selection == nil ? "本机原图" : "已选原图", 16, .medium, color: Ink.onPrimaryContainer)
    hero.addArrangedSubview(UI.stack([icon, label, UIView()], axis: .horizontal, spacing: 9))
    let size = UI.label(Self.size(inventory.bytes), 32, .bold, color: Ink.onPrimaryContainer)
    size.accessibilityIdentifier = "backup.studio.size"
    hero.addArrangedSubview(size)
    let numbers = UI.label("\(count) 张作品  ·  \(favorites) 张已收藏", 14, color: Ink.onPrimaryContainer)
    numbers.accessibilityIdentifier = "backup.studio.count"
    hero.addArrangedSubview(numbers)
    if !items.isEmpty {
      let strip = UI.stack(axis: .horizontal, spacing: 6)
      strip.distribution = .fillEqually
      for index in 0..<4 {
        let art = UIImageView()
        art.contentMode = .scaleAspectFill
        art.layer.cornerRadius = 12
        art.clipsToBounds = true
        strip.addArrangedSubview(art)
        art.snp.makeConstraints { $0.height.equalTo(art.snp.width).priority(999) }
        if items.indices.contains(index) {
          let url = StudioLibrary.defaultRoot.appendingPathComponent(items[index].filename)
          Task { [weak art] in
            let thumb = await StudioThumbnails.shared.image(at: url)
            art?.image = thumb
          }
        }
      }
      hero.setCustomSpacing(16, after: numbers)
      hero.addArrangedSubview(strip)
    }
    add(hero)
    if selection == nil && inventory.trashCount > 0 {
      add(
        UI.label(
          "回收站另有 \(inventory.trashCount) 张（\(Self.size(inventory.trashBytes))），不导出。",
          13, color: Ink.onSurfaceVariant, lines: 0))
    }
    section("原图与创作记录")
    let export = UI.row(
      "square.and.arrow.up", "导出 ZIP 备份",
      detail: count == 0 ? "暂无可备份的作品" : "保存 \(count) 张原图、提示词、生成参数和收藏状态",
      tint: Ink.primary, id: "backup.studio.export"
    ) { [weak self] in
      self?.confirmExport(inventory)
    }
    export.isEnabled = count > 0
    export.alpha = count > 0 ? 1 : 0.6
    var rows: [UIView] = [export]
    if selection == nil {
      rows.append(
        UI.row(
          "square.and.arrow.down", "从创作备份恢复",
          detail: "先检查文件和重复项，确认后再导入", tint: .systemTeal,
          id: "backup.studio.import"
        ) { [weak self] in self?.pickArchive() })
    }
    let choices = UI.group(rows)
    add(choices)
    let hint = UI.label(
      "ZIP 为明文文件，请妥善保管。解压后可直接查看原图。恢复到 RikkaRs 时请选择完整的 ZIP。\n\n不包含参考图、服务密钥和聊天记录。若要迁移聊天，请另行导出聊天备份。",
      14, color: Ink.onSurfaceVariant, lines: 0)
    column.setCustomSpacing(16, after: choices)
    add(hint)
  }

  private static func size(_ bytes: Int64) -> String {
    bytes == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
  }

  private func confirmExport(_ inventory: StudioBackup.Inventory) {
    let names = inventory.names
    let alert = UIAlertController(
      title: "备份 \(names.count) 张作品？",
      message: "原图约 \(Self.size(inventory.bytes))。备份包含提示词和模型信息，请选择可信的保存位置。", preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "取消", style: .cancel))
    alert.addAction(
      UIAlertAction(title: "导出", style: .default) { [weak self] _ in
        guard let self else { return }
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyyMMdd-HHmmss"
        let file: URL
        do {
          file = try StudioBackup.transferURL(
            "RikkaRs-Studio-" + date.string(from: Date()) + "-"
              + String(UUID().uuidString.prefix(6)) + ".zip")
        } catch {
          self.notice("无法准备备份文件", error.localizedDescription)
          return
        }
        self.temporaryExport = file
        self.run("正在打包原图") {
          try await StudioStore.shared.exportBackup(names: names, to: file)
        } finished: { page, _ in
          let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
          picker.delegate = page
          page.present(picker, animated: true)
        }
      })
    present(alert, animated: true)
  }

  private func pickArchive() {
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.zip], asCopy: true)
    picker.delegate = self
    present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    cleanUp()
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL])
  {
    if temporaryExport != nil {
      cleanUp()
      return
    }
    guard var file = urls.first else { return }
    // Move only picker-created temporary copies into our own scratch directory.
    let fm = FileManager.default
    if file.resolvingSymlinksInPath().path.hasPrefix(
      fm.temporaryDirectory.resolvingSymlinksInPath().path + "/")
    {
      do {
        let copy = try StudioBackup.transferURL(UUID().uuidString + ".zip")
        try fm.moveItem(at: file, to: copy)
        file = copy
      } catch {
        try? fm.removeItem(at: file)
        notice("无法读取备份文件", error.localizedDescription)
        return
      }
    }
    importedCopy = file
    run("正在检查备份") {
      try await StudioStore.shared.reviewBackup(file)
    } finished: { page, review in
      page.review(review)
    }
  }

  private func review(_ review: StudioBackup.Review) {
    let count = review.pending.count
    if count == 0 {
      cleanUp()
      notice("没有新作品", "这 \(review.skipped) 张作品已在本机相册或回收站中，未修改任何记录。")
      return
    }
    let message =
      "新增 \(count) 张原图（\(Self.size(review.bytes))），跳过 \(review.skipped) 张已有作品。保留本机收藏和回收站状态。只导入可信来源的文件。"
    let alert = UIAlertController(title: "恢复创作备份？", message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak self] _ in self?.cleanUp() })
    alert.addAction(
      UIAlertAction(title: "恢复", style: .default) { [weak self] _ in
        self?.run("正在恢复作品", commitsChanges: true) {
          try await StudioStore.shared.restoreBackup(review)
        } finished: { page, added in
          page.cleanUp()
          page.refresh()
          page.notice("恢复完成", "新增 \(added) 张作品，跳过 \(review.entries.count - added) 张。")
        }
      })
    present(alert, animated: true)
  }

  private func cleanUp() {
    if let file = temporaryExport { try? FileManager.default.removeItem(at: file) }
    if let file = importedCopy,
      file.deletingLastPathComponent().standardizedFileURL == StudioBackup.staging.standardizedFileURL
    {
      try? FileManager.default.removeItem(at: file)
    }
    temporaryExport = nil
    importedCopy = nil
  }

  private func run<Result: Sendable>(
    _ text: String, commitsChanges: Bool = false,
    work: @escaping () async throws -> Result,
    finished: @escaping (StudioBackupPage, Result) -> Void
  ) {
    guard !busy else { return }
    busy = true
    column.isUserInteractionEnabled = false
    let spinner = UIActivityIndicatorView(style: .medium)
    spinner.startAnimating()
    let cancel = UI.pill("取消") { [weak self] in self?.operation?.cancel() }
    let panel = UI.stack(
      [spinner, UI.label(text, 15, .medium), cancel], axis: .horizontal, spacing: 12)
    panel.isLayoutMarginsRelativeArrangement = true
    panel.layoutMargins = .init(top: 14, left: 16, bottom: 14, right: 16)
    UI.card(panel, elevated: true)
    view.addSubview(panel)
    panel.snp.makeConstraints { $0.center.equalToSuperview() }
    operation = Task { [weak self] in
      let result: Swift.Result<Result, Error>
      do {
        try Task.checkCancellation()
        let value = try await work()
        // A committed restore must still report its outcome even if Cancel was tapped at the end.
        if !commitsChanges { try Task.checkCancellation() }
        result = .success(value)
      } catch { result = .failure(error) }
      panel.removeFromSuperview()
      guard let self else { return }
      self.busy = false
      self.operation = nil
      self.column.isUserInteractionEnabled = true
      guard self.navigationController?.topViewController === self else {
        self.cleanUp()
        return
      }
      switch result {
      case .success(let value): finished(self, value)
      case .failure(let error):
        self.cleanUp()
        if self.column.arrangedSubviews.isEmpty {
          self.add(UI.tile("arrow.clockwise", "重新读取相册") { [weak self] in self?.refresh() })
        }
        if !(error is CancellationError) { self.notice("创作备份未完成", error.localizedDescription) }
      }
    }
  }
}
