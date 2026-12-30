import Foundation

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
  static var defaultRoot: URL {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-testing-chat") {
        return FileManager.default.temporaryDirectory.appendingPathComponent("TestImages")
      }
    #endif
    return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("GeneratedImages")
  }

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
        at: path, includingPropertiesForKeys: [.creationDateKey]) where file.pathExtension == "png"
      {
        let name = (folder.isEmpty ? "" : folder + "/") + file.lastPathComponent
        let date =
          (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        entries.append(
          byName[name]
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
    // The studio and the chat can both finish a job while either screen is open.
    // Refresh before a mutation so neither can overwrite the other's catalog.
    let latest = try StudioLibrary(root: root)
    try data.write(to: url(item), options: [.atomic, .completeFileProtection])
    do { try save([item] + latest.entries) } catch {
      try? FileManager.default.removeItem(at: url(item))
      throw error
    }
    return name
  }
  mutating func update(_ item: StudioEntry, change: (inout StudioEntry) -> Void) throws {
    var copy = try StudioLibrary(root: root).entries
    guard let index = copy.firstIndex(where: { $0.filename == item.filename }) else { return }
    change(&copy[index])
    try save(copy)
  }
  mutating func clearTrash() throws {
    entries = try StudioLibrary(root: root).entries
    for item in entries where item.deleted { try FileManager.default.removeItem(at: url(item)) }
    try save(entries.filter { !$0.deleted })
  }
  private mutating func save(_ values: [StudioEntry]) throws {
    try JSONEncoder().encode(values).write(
      to: catalog, options: [.atomic, .completeFileProtection])
    entries = values
  }
}
