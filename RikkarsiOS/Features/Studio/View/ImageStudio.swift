import PhotosUI
import SnapKit
import UIKit

@MainActor
final class ImageGenerationViewController: UIViewController, UITextViewDelegate,
  PHPickerViewControllerDelegate
{
  var initialPrompt = ""
  var initialImages: [Data] = []
  var initialModel: ProviderRecord?
  var showAlbum = false
  private var provider: ProviderRecord?
  // A recipe is temporary until the user saves settings, switches a model or leaves the page.
  private var recipeOptions: ImageOptions?
  private var library: StudioLibrary?
  private var references: [Data] = []
  private var recent = Set<String>()
  private var loading: Task<Void, Never>?
  private let gallery = StudioGallery()
  private let progress = UI.stack()
  private var issue: ImageChannelIssue?
  private var started = Date()
  private var job: Task<Void, Never>?
  private var requestID = UUID().uuidString
  private var studioSection: StudioAlbum.Section = .creation
  private var grouped = ChatPreferences.flag("images.grouped")
  private let scroll = UIScrollView()
  private let results = UI.stack(spacing: 12)
  private let input = UITextView()
  private let placeholder = UI.label("描述你想生成的图片…", 16, color: Ink.onSurfaceVariant)
  private let composer = UI.stack(spacing: 4)
  private let tabs = UI.stack(axis: .horizontal, spacing: 4)
  private let ratios = UI.stack(axis: .horizontal, spacing: 6)
  private let referenceBar = UI.stack(axis: .horizontal)
  private lazy var search = UI.search("搜索提示词、模型或服务", target: self, action: #selector(searchChanged))
  private lazy var modelButton = UI.pill("选择图像模型", symbol: "cube", selected: true) { [weak self] in
    self?.pickModel()
  }
  private lazy var send = UI.button("arrow.up", "生成图片", id: "studio.send", side: 42) {
    [weak self] in self?.submit()
  }
  private var inputHeight: Constraint?
  private lazy var ratioScroll = UI.horizontalScroll(ratios, height: 42)
  private lazy var referenceScroll = UI.horizontalScroll(referenceBar, height: 60)
  private var loadingPhotos = 0

  override func viewDidLoad() {
    super.viewDidLoad()
    studioSection = showAlbum ? .album : .creation
    input.text = initialPrompt
    references = initialImages
    provider = initialModel ?? StudioModels.selected
    navigationItem.rightBarButtonItems = [
      UIBarButtonItem(
        image: UI.icon("ellipsis"), primaryAction: UIAction { [weak self] _ in self?.options() }),
      UIBarButtonItem(
        image: UI.icon("magnifyingglass"),
        primaryAction: UIAction { [weak self] _ in
          guard let self else { return }
          if self.studioSection == .creation { self.show(.album) }
          self.search.isHidden.toggle()
          self.search.text = ""
          self.searchChanged()
          if !self.search.isHidden {
            self.search.becomeFirstResponder()
          } else {
            self.search.resignFirstResponder()
          }
        }),
    ]
    navigationItem.rightBarButtonItems?.first?.accessibilityLabel = "创作菜单"
    navigationItem.rightBarButtonItems?.last?.accessibilityLabel = "搜索图片"
    search.isHidden = true
    search.accessibilityIdentifier = "studio.search"
    gallery.onOpen = { [weak self] item in self?.actions(item) }
    gallery.onChange = { [weak self] change, files in self?.change(change, files: files) }
    gallery.onShare = { [weak self] urls in self?.share(urls) }
    gallery.onBackup = { [weak self] names in self?.push(StudioBackupPage(selection: names)) }
    gallery.onGroup = { [weak self] in self?.toggleGrouping() }
    gallery.isHidden = true
    progress.isHidden = true
    scroll.addSubview(results)
    scroll.accessibilityIdentifier = "studio.inspiration"
    scroll.keyboardDismissMode = .interactive
    scroll.alwaysBounceVertical = true
    scroll.showsVerticalScrollIndicator = false
    results.snp.makeConstraints {
      $0.edges.equalTo(scroll.contentLayoutGuide).inset(2)
      $0.width.equalTo(scroll.frameLayoutGuide).offset(-4)
    }
    input.backgroundColor = .clear
    input.font = .systemFont(ofSize: 16)
    input.textColor = Ink.onSurface
    input.accessibilityIdentifier = "studio.prompt"
    input.accessibilityLabel = "图片描述"
    input.textContainerInset = .init(top: 11, left: 5, bottom: 10, right: 5)
    input.delegate = self
    input.addSubview(placeholder)
    placeholder.snp.makeConstraints {
      $0.leading.equalToSuperview().inset(10)
      $0.top.equalToSuperview().inset(11)
    }
    input.snp.makeConstraints { inputHeight = $0.height.equalTo(64).priority(999).constraint }
    UI.card(composer, radius: 26, elevated: true)
    composer.isLayoutMarginsRelativeArrangement = true
    composer.layoutMargins = .init(top: 6, left: 10, bottom: 10, right: 10)
    composer.addArrangedSubview(referenceScroll)
    composer.addArrangedSubview(input)
    let settings = UI.button("slider.horizontal.3", "生成设置", id: "studio.settings", side: 40) {
      [weak self] in
      guard let self, self.job == nil else { return }
      guard let provider = self.provider else {
        self.pickModel()
        return
      }
      self.presentImageOptions(provider, draft: self.recipeOptions) { [weak self] draft in
        self?.recipeOptions = draft
        self?.parametersChanged()
      }
    }
    let add = UI.button("plus", "添加参考图", id: "studio.add", side: 40) { [weak self] in
      self?.pickReference()
    }
    let quick = UI.button("bolt", "图像快捷消息", side: 36) { [weak self] in self?.quickPrompts() }
    modelButton.accessibilityIdentifier = "studio.model"
    modelButton.configuration?.titleLineBreakMode = .byTruncatingTail
    modelButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    modelButton.snp.makeConstraints { $0.width.lessThanOrEqualTo(265) }
    send.layer.cornerRadius = 21
    composer.addArrangedSubview(
      UI.stack([add, modelButton, settings, quick, UIView(), send], axis: .horizontal, spacing: 2))
    tabs.distribution = .fillEqually
    tabs.backgroundColor = Ink.surfaceContainerHigh
    tabs.layer.cornerRadius = 20
    tabs.isLayoutMarginsRelativeArrangement = true
    tabs.layoutMargins = .init(top: 4, left: 4, bottom: 4, right: 4)
    let layout = UI.stack([tabs, search, progress, scroll, gallery, ratioScroll, composer], spacing: 10)
    view.addSubview(layout)
    layout.snp.makeConstraints {
      $0.centerX.equalTo(view.safeAreaLayoutGuide)
      $0.width.equalTo(view.safeAreaLayoutGuide).offset(-28).priority(999)
      $0.width.lessThanOrEqualTo(708)
      $0.top.equalTo(view.safeAreaLayoutGuide).offset(10)
      $0.bottom.equalTo(view.keyboardLayoutGuide.snp.top).offset(-9)
      $0.bottom.lessThanOrEqualTo(view.safeAreaLayoutGuide).offset(-9)
    }
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    loadLibrary()
    if let chosen = provider,
      var latest = StudioModels.available.first(where: { $0.id == chosen.id })
    {
      latest.model = chosen.model
      provider = latest
    } else {
      recipeOptions = nil
      provider = StudioModels.selected
    }
    reload()
  }

  private func loadLibrary() {
    loading?.cancel()
    loading = Task { [weak self] in
      do {
        let library = try await StudioStore.shared.load()
        guard !Task.isCancelled, let self else { return }
        self.library = library
        self.reload()
      } catch {
        guard !Task.isCancelled else { return }
        self?.library = nil
        self?.reload()
        self?.notice("无法读取相册", error.localizedDescription)
      }
    }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    if input.bounds.width != lastWidth {
      lastWidth = input.bounds.width
      updateComposer()
    }
  }
  private var lastWidth: CGFloat = 0

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    if isMovingFromParent {
      loading?.cancel()
      job?.cancel()
    }
  }

  private func parametersChanged() {
    requestID = UUID().uuidString
    reload()
  }

  private func refreshRatios() {
    ratioScroll.isHidden = studioSection != .creation || provider == nil
      || (provider?.imageAPI == .chat && recipeOptions == nil)
    ratios.arrangedSubviews.forEach { $0.removeFromSuperview() }
    guard let provider else { return }
    let options = recipeOptions ?? ImageOptions.current(provider)
    if recipeOptions != nil {
      let reset = UI.pill("已复用 · \(options.count) 张", symbol: "xmark.circle", selected: true) { [weak self] in
        self?.recipeOptions = nil
        self?.parametersChanged()
      }
      reset.accessibilityIdentifier = "studio.recipe"
      reset.accessibilityHint = "恢复此模型平时使用的生成设置"
      ratios.addArrangedSubview(reset)
    }
    guard provider.imageAPI != .chat else { return }
    for ratio in ImageOptions.ratios(provider) {
      let selected = options.customSize.isEmpty && ratio == options.ratio
      let icon =
        ratio == "1:1"
        ? "square" : ["9:16", "3:4", "2:3"].contains(ratio) ? "rectangle.portrait" : "rectangle"
      let button = UI.pill(ratio, symbol: icon, selected: selected) { [weak self] in
        var value = options
        value.customSize = ""
        value.ratio = ratio
        if self?.recipeOptions != nil { self?.recipeOptions = value }
        else { value.save(for: provider) }
        self?.parametersChanged()
      }
      button.accessibilityIdentifier = "studio.ratio." + ratio
      if selected { button.accessibilityTraits.insert(.selected) }
      button.configuration?.background.strokeWidth = 0
      ratios.addArrangedSubview(button)
    }
    if !options.customSize.isEmpty {
      ratios.insertArrangedSubview(UI.badge(options.customSize, color: Ink.primary), at: 0)
    }
    if options.count > 1 && recipeOptions == nil {
      ratios.insertArrangedSubview(UI.badge("\(options.count) 张", color: Ink.primary), at: 0)
    }
  }

  private func reload() {
    title = ["图像创作", "相册", "收藏", "回收站"][studioSection.rawValue]
    tabs.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for (i, name) in ["创作", "相册", "收藏"].enumerated() {
      let button = UI.pill(name) { [weak self] in self?.show(StudioAlbum.Section(rawValue: i) ?? .creation) }
      button.configuration?.background.strokeWidth = 0
      button.configuration?.background.cornerRadius = 16
      button.configuration?.background.backgroundColor =
        studioSection.rawValue == i ? Ink.surfaceBright : .clear
      button.configuration?.baseForegroundColor =
        studioSection.rawValue == i ? Ink.primary : Ink.onSurfaceVariant
      button.accessibilityIdentifier = "studio.tab.\(i)"
      if studioSection.rawValue == i { button.accessibilityTraits.insert(.selected) }
      tabs.addArrangedSubview(button)
    }
    composer.isHidden = studioSection != .creation
    results.arrangedSubviews.forEach { $0.removeFromSuperview() }
    progress.arrangedSubviews.forEach { $0.removeFromSuperview() }
    progress.isHidden = true
    if studioSection != .creation {
      ratioScroll.isHidden = true
      scroll.isHidden = true
      gallery.isHidden = false
      refreshAlbum()
      return
    }
    modelButton.configuration?.title = provider?.model ?? "选择模型"
    modelButton.configuration?.image =
      provider.map { UI.logo($0.model, size: 16) } ?? UI.icon("cube", 15)
    modelButton.accessibilityValue = provider?.name
    modelButton.isEnabled = job == nil
    refreshRatios()
    referenceBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
    referenceScroll.isHidden = references.isEmpty
    for (i, data) in references.enumerated() {
      let button = UIButton(type: .custom)
      button.setImage(UIImage(data: data), for: .normal)
      button.imageView?.contentMode = .scaleAspectFill
      button.layer.cornerRadius = 12
      button.clipsToBounds = true
      let remove = UIImageView(image: UI.icon("xmark.circle.fill", 16))
      remove.tintColor = .white
      remove.backgroundColor = .black.withAlphaComponent(0.55)
      remove.layer.cornerRadius = 9
      button.addSubview(remove)
      remove.snp.makeConstraints { $0.top.trailing.equalToSuperview().inset(3) }
      button.snp.makeConstraints { $0.width.height.equalTo(56) }
      button.accessibilityLabel = "移除参考图 \(i+1)"
      button.addAction(
        UIAction { [weak self] _ in
          self?.references.remove(at: i)
          self?.parametersChanged()
        }, for: .touchUpInside)
      referenceBar.addArrangedSubview(button)
    }
    updateComposer()
    let album = StudioAlbum(library?.entries ?? [], section: .creation, recent: recent, grouped: grouped)
    let showIdeas = album.items.isEmpty && job == nil && issue == nil
    scroll.isHidden = !showIdeas && issue == nil
    gallery.isHidden = !scroll.isHidden
    if showIdeas {
      inspiration()
    } else if let provider {
      if job != nil {
        progress.addArrangedSubview(ImageProgressView(provider: provider, start: started))
        progress.isHidden = false
      } else if let issue {
        results.addArrangedSubview(UI.imageRecovery(issue, provider: provider) { [weak self] id in
          var chosen = provider
          chosen.model = id
          ImageOptions.carrySelection(from: provider, to: chosen)
          StudioModels.select(chosen)
          ChatPreferences.rememberModel(chosen)
          self?.recipeOptions = nil
          self?.provider = chosen
          self?.issue = nil
          self?.parametersChanged()
        } configure: { [weak self] in self?.push(ProviderSettingsViewController()) })
      }
    }
    if !gallery.isHidden {
      gallery.display(album)
    }
  }

  @objc private func searchChanged() {
    gallery.reset()
    refreshAlbum()
  }

  private func refreshAlbum() {
    gallery.show(library?.entries ?? [], section: studioSection,
                 query: search.isHidden ? nil : (search.text ?? ""), grouped: grouped)
  }

  private func toggleGrouping() {
    grouped.toggle()
    UserDefaults.standard.set(grouped, forKey: "images.grouped")
    gallery.reset()
    reload()
  }

  private func show(_ section: StudioAlbum.Section) {
    view.endEditing(true)
    studioSection = section
    search.isHidden = true
    search.text = ""
    gallery.reset()
    scroll.setContentOffset(.zero, animated: false)
    reload()
  }

  private func change(_ change: StudioLibrary.Change, files: Set<String>) {
    guard !files.isEmpty else { return }
    let apply = { [weak self] in
      guard let self else { return }
      self.gallery.isUserInteractionEnabled = false
      Task {
        defer { self.gallery.isUserInteractionEnabled = true }
        do {
          let updated = try await StudioStore.shared.apply(change, to: files)
          self.library = updated
          self.gallery.finishSelection()
          self.reload()
        } catch {
          self.loadLibrary()
          self.notice("更新相册失败", error.localizedDescription)
        }
      }
    }
    switch change {
    case .purge:
      confirm("永久删除 \(files.count) 张图片？", detail: "原图和创作记录将从本机移除，无法恢复。",
              button: "永久删除", action: apply)
    case .trash where files.count > 1:
      confirm("将 \(files.count) 张图片移至回收站？", detail: "可在创作菜单的回收站中恢复。",
              button: "移至回收站", action: apply)
    default: apply()
    }
  }

  private func inspiration() {
    if provider == nil {
      results.addArrangedSubview(
        UI.group([
          UI.row("plus", "连接图像模型", detail: "选择已有服务或接入生图 API", tint: Ink.primary, id: "studio.setup")
          {
            [weak self] in self?.pickModel()
          }
        ]))
    }
    let title = UI.label("创作灵感", 21, .bold)
    let tip = UI.label("点选填入提示词", 13, color: Ink.onSurfaceVariant)
    let header = UI.stack([title, UIView(), tip], axis: .horizontal)
    header.isLayoutMarginsRelativeArrangement = true
    header.layoutMargins = .init(top: 12, left: 4, bottom: 0, right: 4)
    results.addArrangedSubview(header)
    results.addArrangedSubview(StudioIdeas.featured { [weak self] prompt in
      self?.input.insertText(prompt)
      self?.updateComposer()
    })
    results.addArrangedSubview(
      StudioIdeas.cards { [weak self] prompt in
        self?.input.insertText(prompt)
        self?.updateComposer()
      })
    let saved = (library?.entries ?? []).filter { !$0.deleted }
    if !saved.isEmpty {
      results.addArrangedSubview(
        UI.row("photo.stack", "最近作品", detail: saved.first?.prompt, tint: Ink.primary) {
          [weak self] in self?.show(.album)
        })
    } else if let provider {
      let hint = UI.label(provider.name + " · 生成可能按张计费", 13, color: Ink.onSurfaceVariant, lines: 2)
      hint.textAlignment = .center
      results.addArrangedSubview(hint)
    }
  }

  func textViewDidChange(_ textView: UITextView) {
    requestID = UUID().uuidString
    updateComposer()
  }

  private func updateComposer() {
    placeholder.isHidden = !input.text.isEmpty
    if input.bounds.width > 0 {
      let height = input.sizeThatFits(
        CGSize(width: input.bounds.width, height: .greatestFiniteMagnitude)
      ).height
      inputHeight?.update(offset: min(128, max(64, height)))
      input.isScrollEnabled = height > 128
    }
    send.isEnabled = job != nil || (library != nil && loadingPhotos == 0
      && !input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    send.setImage(UI.icon(job == nil ? "sparkles" : "stop.fill"), for: .normal)
    send.backgroundColor = send.isEnabled ? Ink.primary : Ink.surfaceContainerHigh
    send.tintColor = send.isEnabled ? Ink.onPrimary : Ink.onSurfaceVariant
    send.accessibilityLabel = job == nil ? "生成图片" : "取消生成"
  }

  private func pickModel() {
    let page = ImageModelPage()
    page.current = provider
    page.onSelect = { [weak self] value in
      self?.issue = nil
      self?.recipeOptions = nil
      self?.provider = value
      self?.parametersChanged()
    }
    push(page)
  }

  private func options() {
    choose(
      "菜单",
      options: [
        ("管理图像快捷消息", { [weak self] in self?.push(TextLibrary(key: "image", title: "图像快捷消息")) }),
        (
          grouped ? "网格显示" : "分组显示",
          { [weak self] in self?.toggleGrouping() }
        ),
        ("创作备份", { [weak self] in self?.push(StudioBackupPage()) }),
        ("回收站", { [weak self] in self?.show(.trash) }),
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
  private func addReference(from file: URL) {
    guard remainingReferences() > 0 else { return }
    loadingPhotos += 1
    gallery.isUserInteractionEnabled = false
    updateComposer()
    Task { [weak self] in
      let data = await ImageService.referenceJPEG(at: file)
      guard let self else { return }
      self.loadingPhotos -= 1
      self.gallery.isUserInteractionEnabled = true
      self.updateComposer()
      guard self.viewIfLoaded?.window != nil else { return }
      guard let data else {
        self.notice("无法加入参考图，请使用 8 MB 以内的图片。")
        return
      }
      guard self.remainingReferences() > 0 else { return }
      self.references.append(data)
      self.requestID = UUID().uuidString
      self.show(.creation)
    }
  }

  private func remainingReferences() -> Int {
    let limit = provider?.maxReferences ?? 4
    let remaining = limit - references.count - loadingPhotos
    if remaining <= 0 {
      notice(limit == 0 ? "此模型不支持参考图" : "最多添加 \(limit) 张参考图")
    }
    return remaining
  }

  private func pickReference() {
    var config = PHPickerConfiguration()
    config.filter = .images
    let remaining = remainingReferences()
    guard remaining > 0 else { return }
    config.selectionLimit = remaining
    let picker = PHPickerViewController(configuration: config)
    picker.delegate = self
    present(picker, animated: true)
  }
  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    loadingPhotos += results.count
    updateComposer()
    for item in results {
      item.itemProvider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
        let data = (object as? UIImage)?.jpegData(compressionQuality: 0.85)
        DispatchQueue.main.async {
          guard let self else { return }
          self.loadingPhotos -= 1
          defer { self.parametersChanged() }
          guard let data, data.count <= 8_388_608, self.references.count < 4 else {
            self.notice("无法加入参考图，请使用 8 MB 以内的图片。")
            return
          }
          self.references.append(data)
        }
      }
    }
  }
  private func actions(_ item: StudioEntry) {
    guard let file = library?.url(item) else { return }
    let page = StudioDetailPage(item, file: file)
    page.hasDraft = !input.text.isEmpty || !references.isEmpty
    page.onReference = { [weak self, weak page] in
      guard let self, let page else { return }
      let limit = self.provider?.maxReferences ?? 4
      guard self.references.count + self.loadingPhotos < limit else {
        page.notice(limit == 0 ? "此模型不支持参考图" : "最多添加 \(limit) 张参考图")
        return
      }
      self.navigationController?.popViewController(animated: true)
      self.addReference(from: file)
    }
    page.onChat = { [weak self, weak page] in
      guard let self, let chat = self.activeChat else { return }
      guard !chat.busy, self.job == nil else { page?.notice("请等当前任务结束"); return }
      guard let image = UIImage(contentsOfFile: file.path) else { page?.notice("无法读取原图"); return }
      self.appWorkspace?.showChat()
      chat.addImage(image)
    }
    page.onPrompt = { [weak self, weak page] in
      guard let self else { return }
      guard self.job == nil else { page?.notice("请等当前任务结束"); return }
      self.input.text = item.prompt
      self.requestID = UUID().uuidString
      self.show(.creation)
      self.navigationController?.popViewController(animated: true)
    }
    page.onReuse = { [weak self, weak page] provider, options in
      guard let self else { return }
      guard self.job == nil, self.loadingPhotos == 0 else { page?.notice("请等当前任务结束"); return }
      self.references = []
      self.input.text = item.prompt
      self.issue = nil
      self.provider = provider
      self.recipeOptions = options
      self.requestID = UUID().uuidString
      self.ratioScroll.setContentOffset(.zero, animated: false)
      self.show(.creation)
      self.navigationController?.popViewController(animated: true)
    }
    page.onChange = { [weak self] change in
      self?.navigationController?.popViewController(animated: true)
      self?.change(change, files: [item.filename])
    }
    push(page)
  }

  private func submit() {
    if let job {
      job.cancel()
      return
    }
    guard let chosen = provider,
      var latest = StudioModels.available.first(where: { $0.id == chosen.id })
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
    let options = recipeOptions ?? ImageOptions.current(latest)
    let recipe = StudioRecipe(source: .studio, provider: latest, options: options, references: attachments.count)
    let id = requestID
    view.endEditing(true)
    started = Date()
    issue = nil
    scroll.setContentOffset(.zero, animated: false)
    job = Task { [weak self] in
      guard let self else { return }
      defer {
        self.job = nil
        self.reload()
      }
      do {
        let images = try await ImageService.generate(
          prompt: text, provider: latest, options: options,
          references: attachments, requestID: id)
        try Task.checkCancellation()
        let saved = try await StudioStore.shared.add(images, prompt: text, model: chosen.model, recipe: recipe)
        library = saved.library
        recent.formUnion(saved.files)
        requestID = UUID().uuidString
        if studioSection == .creation {
          gallery.reset()
          scroll.setContentOffset(.zero, animated: false)
        }
      } catch let failure as ImageChannelIssue {
        if !Task.isCancelled { issue = failure }
      } catch {
        if !Task.isCancelled { notice("图片生成失败", error.localizedDescription) }
      }
    }
    reload()
  }
}

enum StudioIdeas {
  static let prompts = [
    ("山湖晨雾", "清晨的高山湖泊，一叶白帆穿过薄雾，青绿松林层层叠叠，远处是金色日出，丝网印刷旅行海报，细腻纸张颗粒。"),
    ("海边列车", "落日余晖洒在海面，一列复古绿皮火车沿海岸高架桥驶过，粉橙色云霞，日系电影构图，胶片质感。"),
    ("星夜露营", "深蓝山谷里一顶亮着暖光的橙色帐篷，松树剪影，星河与一轮弯月，静谧梦幻的儿童绘本插画。"),
  ]

  static func cards(_ action: @escaping (String) -> Void) -> UIView {
    let row = UI.stack(axis: .horizontal, spacing: 9)
    row.distribution = .fillEqually
    row.alignment = .fill
    for (i, item) in prompts.enumerated() {
      let card = UIButton(type: .custom)
      card.accessibilityIdentifier = "studio.idea.\(i)"
      card.accessibilityLabel = item.0
      card.accessibilityHint = "填入提示词"
      let illustration = UIImageView(image: UIImage(named: "StudioIdea\(i)"))
      illustration.contentMode = .scaleAspectFill
      card.addSubview(illustration)
      illustration.snp.makeConstraints { $0.edges.equalToSuperview() }
      card.clipsToBounds = true
      card.layer.cornerRadius = 18
      card.layer.cornerCurve = .continuous
      card.snp.makeConstraints {
        $0.height.equalTo(card.snp.width).multipliedBy(1.36).priority(998)
        $0.height.lessThanOrEqualTo(260)
      }
      let label = UI.label(item.0, 14, .semibold, color: .white)
      label.textAlignment = .center
      label.adjustsFontSizeToFitWidth = true
      card.addSubview(label)
      label.snp.makeConstraints {
        $0.leading.trailing.equalToSuperview().inset(5)
        $0.bottom.equalToSuperview().inset(13)
      }
      card.addAction(UIAction { _ in action(item.1) }, for: .touchUpInside)
      row.addArrangedSubview(card)
    }
    return row
  }
}

final class StudioPreview: UIViewController, UIScrollViewDelegate {
  private let file: URL?
  private let image: UIImageView
  private let zoom = UIScrollView()

  init(file: URL) {
    self.file = file
    image = UIImageView(image: UIImage(contentsOfFile: file.path))
    super.init(nibName: nil, bundle: nil)
  }

  init(preview: UIImage) {
    file = nil
    image = UIImageView(image: preview)
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = file == nil ? "聊天预览" : "查看原图"
    if let bitmap = image.image?.cgImage {
      let pixels = UI.label("\(bitmap.width) × \(bitmap.height) px", 13, .medium, color: Ink.onSurfaceVariant)
      pixels.textAlignment = .center
      view.addSubview(pixels)
      pixels.snp.makeConstraints {
        $0.centerX.equalToSuperview()
        $0.bottom.equalTo(view.safeAreaLayoutGuide).inset(8)
      }
    }
    zoom.maximumZoomScale = 5
    zoom.delegate = self
    image.contentMode = .scaleAspectFit
    view.addSubview(zoom)
    zoom.addSubview(image)
    zoom.snp.makeConstraints {
      $0.top.leading.trailing.equalTo(view.safeAreaLayoutGuide)
      $0.bottom.equalTo(view.safeAreaLayoutGuide).inset(32)
    }
    image.snp.makeConstraints {
      $0.edges.equalTo(zoom.contentLayoutGuide)
      $0.size.equalTo(zoom.frameLayoutGuide)
    }
    let toggle = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
    toggle.numberOfTapsRequired = 2
    zoom.addGestureRecognizer(toggle)
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      image: UI.icon("square.and.arrow.up"),
      primaryAction: UIAction { [weak self] _ in
        if let file = self?.file {
          self?.share([file])
        } else if let preview = self?.image.image {
          self?.share([preview])
        }
      })
    navigationItem.rightBarButtonItem?.accessibilityLabel = "分享图片"
  }

  func viewForZooming(in scrollView: UIScrollView) -> UIView? { image }

  @objc private func toggleZoom(_ gesture: UITapGestureRecognizer) {
    if zoom.zoomScale > 1 {
      zoom.setZoomScale(1, animated: true)
      return
    }
    let focus = gesture.location(in: image)
    let size = CGSize(width: zoom.bounds.width / 2.5, height: zoom.bounds.height / 2.5)
    zoom.zoom(
      to: CGRect(
        x: focus.x - size.width / 2, y: focus.y - size.height / 2, width: size.width,
        height: size.height), animated: true)
  }
}
