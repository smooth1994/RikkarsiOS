import Foundation

/// Only the fields shown in the studio. Provider URLs, keys, custom bodies and input images
/// never belong in an artwork's metadata.
nonisolated struct StudioRecipe: Codable, Equatable, Sendable {
  enum Source: String, Codable, Sendable { case chat, studio }
  let source: Source
  let serviceID: String
  let serviceName: String
  let route: String
  let options: ImageOptions
  let references: Int

  @MainActor init(source: Source, provider: ProviderRecord, options: ImageOptions, references: Int) {
    self.source = source
    serviceID = provider.id
    serviceName = provider.name
    route = provider.imageAPI.rawValue
    self.options = options
    self.references = references
  }

  // Only reuse known local services and models. Never create a service or change its route.
  @MainActor func resolve(model: String, in services: [ProviderRecord]) -> ProviderRecord? {
    guard var service = services.first(where: { $0.id == serviceID }),
      service.api != .claude, !model.isEmpty, ChatPreferences.models(service).contains(model)
    else { return nil }
    service.model = model
    guard service.imageAPI.rawValue == route,
      ImageOptions.ratios(service).contains(options.ratio),
      (1...service.maxImages).contains(options.count), (0...service.maxReferences).contains(references),
      options.customSize.isEmpty || (service.imageAPI == .images && ImageOptions.isValidSize(options.customSize)),
      ![options.quality, options.style].contains(where: { $0.contains(where: \.isNewline) })
    else { return nil }
    return service
  }

  var draft: ImageOptions {
    var value = options
    value.count = 1
    return value
  }
}

nonisolated struct StudioEntry: Codable, Equatable, Sendable {
  let filename: String
  let prompt: String
  let model: String
  let date: Date
  var favorite: Bool
  var deleted: Bool
  var recipe: StudioRecipe?
}

nonisolated struct StudioAlbum: Sendable {
  enum Section: Int, Sendable {
    case creation, album, favorites, trash
  }

  let section: Section
  let grouped: Bool
  let items: [StudioEntry]
  let groups: [[StudioEntry]]
  let filtered: Bool
  let searching: Bool

  init(
    _ entries: [StudioEntry], section: Section, recent: Set<String> = [],
    query: String? = nil, grouped: Bool = false
  ) {
    self.section = section
    self.grouped = grouped
    searching = query != nil
    let terms = (query ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
    filtered = !terms.isEmpty
    items = entries.filter { entry in
      guard entry.deleted == (section == .trash) else { return false }
      if section == .creation && !recent.contains(entry.filename) { return false }
      if section == .favorites && !entry.favorite { return false }
      return terms.allSatisfy {
        guard !Task.isCancelled else { return false }
        return entry.model.localizedCaseInsensitiveContains($0)
          || entry.prompt.localizedCaseInsensitiveContains($0)
          || entry.recipe?.serviceName.localizedCaseInsensitiveContains($0) == true
      }
    }
    guard grouped else {
      groups = items.isEmpty ? [] : [items]
      return
    }
    // Keep the newest prompt first even when its images span multiple sessions.
    var indices = [String: Int]()
    var ordered = [[StudioEntry]]()
    for item in items {
      if let index = indices[item.prompt] {
        ordered[index].append(item)
      } else {
        indices[item.prompt] = ordered.count
        ordered.append([item])
      }
    }
    groups = ordered
  }

  @concurrent static func search(
    _ entries: [StudioEntry], section: Section, query: String,
    grouped: Bool
  ) async -> Self {
    Self(entries, section: section, query: query, grouped: grouped)
  }
}

nonisolated struct StudioLibrary: Sendable {
  let root: URL
  private(set) var entries: [StudioEntry] = []
  var catalog: URL { root.appendingPathComponent("catalog.json") }
  #if DEBUG
    static let sampleRoot = FileManager.default.temporaryDirectory.appendingPathComponent("TestAlbumSamples")
  #endif
  static var defaultRoot: URL {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-testing-chat") {
        if ProcessInfo.processInfo.arguments.contains("--album-samples") { return sampleRoot }
        return FileManager.default.temporaryDirectory.appendingPathComponent("TestImages")
      }
    #endif
    return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("GeneratedImages")
  }

  fileprivate init(destination: URL) { root = destination }

  init(root: URL = StudioLibrary.defaultRoot) throws {
    self.root = root
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let previous: [StudioEntry] =
      FileManager.default.fileExists(atPath: catalog.path)
      ? try JSONDecoder().decode([StudioEntry].self, from: Data(contentsOf: catalog)) : []
    let byName = Dictionary(
      previous.map { ($0.filename, $0) }, uniquingKeysWith: { first, _ in first })
    for folder in ["", "Favorites"] {
      let path = folder.isEmpty ? root : root.appendingPathComponent(folder)
      guard FileManager.default.fileExists(atPath: path.path) else { continue }
      for file in try FileManager.default.contentsOfDirectory(
        at: path, includingPropertiesForKeys: []) where file.pathExtension == "png"
      {
        let name = (folder.isEmpty ? "" : folder + "/") + file.lastPathComponent
        if let known = byName[name] {
          entries.append(known)
          continue
        }
        let date =
          (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        entries.append(
          StudioEntry(
            filename: name, prompt: "", model: "", date: date, favorite: !folder.isEmpty,
            deleted: false))
      }
    }
    entries.sort { $0.date == $1.date ? $0.filename < $1.filename : $0.date > $1.date }
  }

  func url(_ entry: StudioEntry) -> URL { root.appendingPathComponent(entry.filename) }

  mutating func add(_ data: Data, prompt: String, model: String) throws -> String {
    try add([data], prompt: prompt, model: model)[0]
  }

  mutating func add(_ images: [Data], prompt: String, model: String, recipe: StudioRecipe? = nil) throws -> [String] {
    // The studio and chat can finish jobs while either screen is open.
    let latest = try StudioLibrary(root: root)
    var added = [StudioEntry]()
    do {
      for data in images {
        let item = StudioEntry(
          filename: UUID().uuidString + ".png", prompt: prompt,
          model: model, date: Date(), favorite: false, deleted: false, recipe: recipe)
        try data.write(to: url(item), options: [.atomic, .completeFileProtection])
        added.append(item)
      }
      try save(added.reversed() + latest.entries)
    } catch {
      for item in added { try? FileManager.default.removeItem(at: url(item)) }
      throw error
    }
    // Chat previews use the original response order, independent of album sorting.
    return added.map(\.filename)
  }

  mutating func update(_ item: StudioEntry, change: (inout StudioEntry) -> Void) throws {
    try update([item.filename], change: change)
  }

  mutating func update(_ filenames: Set<String>, change: (inout StudioEntry) -> Void) throws {
    var copy = try StudioLibrary(root: root).entries
    for index in copy.indices where filenames.contains(copy[index].filename) {
      change(&copy[index])
    }
    try save(copy)
  }

  mutating func clearTrash() throws {
    try purge(Set(entries.filter(\.deleted).map(\.filename)))
  }

  mutating func purge(_ filenames: Set<String>) throws {
    // Only delete items that were confirmed AND are still in the trash.
    entries = try StudioLibrary(root: root).entries
    let targets = entries.filter { $0.deleted && filenames.contains($0.filename) }
    for item in targets { try FileManager.default.removeItem(at: url(item)) }
    try save(entries.filter { !$0.deleted || !filenames.contains($0.filename) })
  }

  mutating func mergeRestored(_ items: [StudioEntry]) throws {
    try save((entries + items).sorted { $0.date == $1.date ? $0.filename < $1.filename : $0.date > $1.date })
  }

  private mutating func save(_ values: [StudioEntry]) throws {
    try JSONEncoder().encode(values).write(
      to: catalog, options: [.atomic, .completeFileProtection])
    entries = values
  }
}

nonisolated extension StudioLibrary {
  enum Change: Sendable {
    case favorite(Bool)
    case trash, restore, purge
  }

  mutating func apply(_ change: Change, to filenames: Set<String>) throws {
    switch change {
    case .favorite(let value):
      try update(filenames) { if !$0.deleted { $0.favorite = value } }
    case .trash:
      try update(filenames) { $0.deleted = true }
    case .restore:
      try update(filenames) { $0.deleted = false }
    case .purge:
      try purge(filenames)
    }
  }
}

/// Serialize catalog reads and writes from both screens without blocking the UI.
actor StudioStore {
  static let shared = StudioStore()
  private let root: URL

  init(root: URL = StudioLibrary.defaultRoot) { self.root = root }

  func load() throws -> StudioLibrary { try StudioLibrary(root: root) }

  func originals(for filenames: [String]) -> [String: URL] {
    guard !filenames.isEmpty, let library = try? load() else { return [:] }
    let requested = Set(filenames)
    var results = [String: URL]()
    for item in library.entries where !item.deleted && requested.contains(item.filename) {
      results[item.filename] = library.url(item)
    }
    return results
  }

  func add(_ images: [Data], prompt: String, model: String, recipe: StudioRecipe? = nil) throws -> (
    library: StudioLibrary, files: [String]
  ) {
    try Task.checkCancellation()
    var library = StudioLibrary(destination: root)
    let files = try library.add(images, prompt: prompt, model: model, recipe: recipe)
    return (library, files)
  }

  func apply(_ change: StudioLibrary.Change, to filenames: Set<String>) throws -> StudioLibrary {
    var library = StudioLibrary(destination: root)
    try library.apply(change, to: filenames)
    return library
  }
}
