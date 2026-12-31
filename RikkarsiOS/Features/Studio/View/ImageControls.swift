import SnapKit
import UIKit

enum StudioModels {
  static var available: [ProviderRecord] {
    ((try? ChatPreferences.providers()) ?? []).filter { $0.api != .claude }
  }

  static var selected: ProviderRecord? {
    let saved = ChatPreferences.strings("images.model")
    if saved.count == 2 {
      guard var p = available.first(where: { $0.id == saved[0] }) else { return nil }
      p.model = saved[1]
      return p
    }
    // Never silently switch to another provider if the previous one was disabled.
    return available.first { $0.isImageModel }
  }

  static func select(_ item: ProviderRecord) {
    ChatPreferences.defaults.set([item.id, item.model], forKey: "images.model")
  }
}

final class ImageModelPage: MaterialPage {
  var current: ProviderRecord?
  var onSelect: ((ProviderRecord) -> Void)?

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    title = "图像模型"
    clear()
    let services = StudioModels.available
    let help = UI.label(
      "选择已启用的服务，也可以手动填写图像模型 ID。生成时只会发送图片描述和参考图。", 14, color: Ink.onSurfaceVariant, lines: 0)
    add(help)
    let chosen = current ?? StudioModels.selected
    for p in services {
      section(p.name)
      let ids = ChatPreferences.models(p)
      var candidates = ids.filter { id in
        var option = p
        option.model = id
        return option.isImageModel
      }
      if let chosen, chosen.id == p.id, !candidates.contains(chosen.model) {
        candidates.insert(chosen.model, at: 0)
      }
      var rows: [UIView] = candidates.map { id in
        var option = p
        option.model = id
        let selected = chosen?.id == p.id && chosen?.model == id
        return UI.row(
          "photo", id, detail: option.imageAPI.title, tint: Ink.primary, id: "studio.model." + id,
          arrow: selected ? "checkmark" : "chevron.right"
        ) {
          [weak self] in self?.select(option)
        }
      }
      rows.append(
        UI.row("plus", "手动填写模型 ID", tint: Ink.primary, id: "studio.custom." + p.id) { [weak self] in
          let example =
            p.api == .google
            ? "gemini-2.5-flash-image" : p.isShenwen ? "gpt-image-2" : "gpt-image-1"
          self?.ask("图像模型 ID", hint: example) { [weak self] name in
            let id = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else { return }
            var option = p
            option.model = id
            self?.select(option)
          }
        })
      add(UI.group(rows))
    }
    section("接入图像 API")
    add(
      UI.group([
        UI.row(
          "server.rack", "配置提供商", detail: "添加服务、填写密钥或获取模型列表", tint: Ink.primary,
          id: "studio.providers"
        ) {
          [weak self] in self?.push(ProviderSettingsViewController())
        }
      ]))
    add(
      UI.label(
        "可在生成设置中指定生图接口。使用神稳 AI 时，GPT Image 与 Grok Imagine 需使用各自通道的密钥。",
        14, color: Ink.onSurfaceVariant, lines: 0))
  }

  private func select(_ option: ProviderRecord) {
    StudioModels.select(option)
    ChatPreferences.rememberModel(option)
    onSelect?(option)
    navigationController?.popViewController(animated: true)
  }
}

extension UIViewController {
  func presentImageOptions(_ model: ProviderRecord, draft: ImageOptions? = nil, changed: @escaping (ImageOptions?) -> Void) {
    let sheet = ImageSettingsSheet(model: model, draft: draft, changed: changed)
    sheet.sheetPresentationController?.detents = [.medium(), .large()]
    sheet.sheetPresentationController?.prefersGrabberVisible = true
    sheet.sheetPresentationController?.preferredCornerRadius = 28
    present(sheet, animated: true)
  }
}

private final class ImageSettingsSheet: MaterialPage {
  private let model: ProviderRecord
  private let changed: (ImageOptions?) -> Void
  private var editingDraft: Bool
  private var options: ImageOptions
  init(model: ProviderRecord, draft: ImageOptions?, changed: @escaping (ImageOptions?) -> Void) {
    self.model = model
    self.changed = changed
    editingDraft = draft != nil
    options = draft ?? .current(model)
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.tintColor = Ink.primary
    reload()
  }

  private func reload() {
    clear()
    let done = UI.button("checkmark", "完成", id: "studio.settings.done") { [weak self] in
      guard let self else { return }
      if !self.editingDraft { self.options.save(for: self.model) }
      self.changed(self.editingDraft ? self.options : nil)
      self.dismiss(animated: true)
    }
    done.backgroundColor = Ink.primary
    done.tintColor = Ink.onPrimary
    done.layer.cornerRadius = 22
    let reset = UI.pill("重置") { [weak self] in
      self?.options = ImageOptions()
      self?.reload()
    }
    add(UI.stack([UI.label(editingDraft ? "本次生成设置" : "生成设置", 21, .bold), UIView(), reset, done], axis: .horizontal))
    if editingDraft {
      add(UI.label("点完成仅更新当前草稿。切换接口会结束参数复用。", 13, color: Ink.onSurfaceVariant, lines: 0))
    }
    let route = UI.row(
      "arrow.triangle.branch", "生图接口",
      detail: (model.routeOverride == nil ? "自动 · " : "") + model.imageAPI.title,
      tint: Ink.primary, id: "studio.route", arrow: "chevron.down"
    ) {}
    route.showsMenuAsPrimaryAction = true
    route.menu = ImageAPI.menu(selected: model.routeOverride) { [weak self] route in
      guard let self else { return }
      self.model.setImageRoute(route)
      self.options = .current(self.model)
      self.editingDraft = false
      self.changed(nil)
      self.reload()
    }
    add(UI.group([route]))
    if ImageOptions.ratios(model).count > 1 {
      section("画幅")
      let choices = UI.stack(axis: .horizontal)
      for ratio in ImageOptions.ratios(model) {
        let button = UI.pill(ratio, selected: options.customSize.isEmpty && options.ratio == ratio)
        {
          [weak self] in
          self?.options.customSize = ""
          self?.options.ratio = ratio
          self?.reload()
        }
        button.accessibilityIdentifier = "settings.ratio." + ratio
        choices.addArrangedSubview(button)
      }
      add(UI.horizontalScroll(choices, height: 44))
    }
    if model.imageAPI == .images && !model.imageID.hasPrefix("dall-e-")
      && !model.imageID.hasPrefix("grok-2-image")
    {
      add(
        UI.row("aspectratio", "自定义尺寸", detail: options.size, tint: Ink.primary) { [weak self] in
          self?.ask("尺寸", value: self?.options.size ?? "", hint: "1024x1024") { value in
            let size = value.lowercased().replacingOccurrences(of: "×", with: "x")
            guard ImageOptions.isValidSize(size) else {
              self?.notice("请填写如 1024x1024 的尺寸")
              return
            }
            self?.options.customSize = size
            self?.reload()
          }
        })
    }
    if model.maxImages > 1 {
      section("张数")
      let count = UISegmentedControl(items: ["1", "2", "3", "4"])
      UI.styleSegments(count)
      count.selectedSegmentIndex = options.count - 1
      count.addAction(
        UIAction { [weak self, weak count] _ in
          self?.options.count = (count?.selectedSegmentIndex ?? 0) + 1
        }, for: .valueChanged)
      add(count)
    }
    if model.imageAPI == .images && !model.isShenwen {
      section("高级设置")
      func field(_ label: String, _ key: WritableKeyPath<ImageOptions, String>, _ hint: String)
        -> UIButton
      {
        let value = options[keyPath: key]
        return UI.row(
          "slider.horizontal.3", label, detail: value.isEmpty ? "跟随服务" : value, tint: Ink.primary
        ) { [weak self] in
          self?.ask(label, value: value, hint: hint) { text in
            self?.options[keyPath: key] = text.trimmingCharacters(in: .whitespaces)
            self?.reload()
          }
        }
      }
      add(UI.group([field("质量", \.quality, "如 high"), field("风格", \.style, "如 vivid")]))
    }
    add(
      UI.label(
        "接口切换后立即生效，其他设置点完成保存。仅用于 \(model.model)，实际支持的参数与费用以服务商为准。", 13, color: Ink.onSurfaceVariant,
        lines: 0))
  }
}
