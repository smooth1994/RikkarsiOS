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
