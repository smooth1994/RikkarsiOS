import Foundation
import ImageIO
import zlib

/// Standard ZIP, stored members. PNG files are already compressed. Write one original at a time.
private nonisolated struct StudioZIPWriter {
  let handle: FileHandle
  private var directory = Data()
  private var count = 0

  init(_ url: URL) throws {
    try Data().write(to: url, options: [.withoutOverwriting, .completeFileProtection])
    handle = try FileHandle(forWritingTo: url)
  }

  mutating func append(_ name: String, _ data: Data) throws {
    let offset = try handle.offset()
    let path = Data(name.utf8)
    guard offset + UInt64(data.count + 30 + path.count) < UInt32.max,
      count < 65534, path.count < 256
    else { throw StudioBackup.Failure.tooLarge }
    let checksum = data.withUnsafeBytes {
      crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(data.count))
    }
    // Common local/central header fields, version 2.0, DOS epoch, CRC and sizes.
    var fields = Data([20, 0, 0, 0, 0, 0, 0, 0, 33, 0])
    fields.put(UInt32(checksum))
    fields.put(UInt32(data.count))
    fields.put(UInt32(data.count))
    fields.put(UInt16(path.count))
    fields.put(UInt16(0))
    try handle.write(contentsOf: Data([0x50, 0x4b, 3, 4]) + fields + path)
    try handle.write(contentsOf: data)
    directory.append(contentsOf: [0x50, 0x4b, 1, 2, 20, 0])
    directory.append(fields)
    directory.append(Data(count: 10))
    directory.put(UInt32(offset))
    directory.append(path)
    count += 1
  }

  func finish() throws {
    let offset = try handle.offset()
    guard offset + UInt64(directory.count + 22) < UInt32.max else {
      throw StudioBackup.Failure.tooLarge
    }
    var end = Data([0x50, 0x4b, 5, 6, 0, 0, 0, 0])
    end.put(UInt16(count))
    end.put(UInt16(count))
    end.put(UInt32(directory.count))
    end.put(UInt32(offset))
    end.put(UInt16(0))
    try handle.write(contentsOf: directory)
    try handle.write(contentsOf: end)
    try handle.close()
  }
}
nonisolated

  extension Data
{
  fileprivate mutating func put<T: FixedWidthInteger>(_ value: T) {
    Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
  }
}

nonisolated enum StudioBackup {
  enum Failure: LocalizedError {
    case invalid, tooLarge, empty, changed, invalidImage
    var errorDescription: String? {
      switch self {
      case .invalid: return "无法读取创作备份。请选择由 RikkaRs 导出的原始 ZIP 文件。"
      case .tooLarge: return "备份超出 ZIP 容量或数量限制。请在相册中分批选择图片导出。"
      case .empty: return "没有可导出的作品。"
      case .changed: return "作品已变更，请刷新后重新选择。"
      case .invalidImage: return "有原图缺失、损坏或尺寸过大，请检查文件后重试。"
      }
    }
  }

  struct Manifest: Codable {
    let format: String
    let entries: [StudioEntry]
  }

  struct Inventory: Sendable {
    let items: [StudioEntry]
    let bytes: Int64
    let trashCount: Int
    let trashBytes: Int64
    var names: Set<String> { Set(items.map(\.filename)) }
  }

  struct Review: Sendable {
    let source: URL
    let entries: [StudioEntry]
    let pending: Set<String>
    let bytes: Int64
    var skipped: Int { entries.count - pending.count }
  }

  static let format = "rikkars-studio-1"
  static let catalog = "RikkaRs.json"
  // Only disposable copies belong here. The Files picker always exports as a copy.
  static let staging = FileManager.default.temporaryDirectory
    .appendingPathComponent("RikkaRs-Studio-Transfers", isDirectory: true)

  static func transferURL(_ name: String) throws -> URL {
    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    return staging.appendingPathComponent(name)
  }

  static func discardInterruptedTransfers() {
    try? FileManager.default.removeItem(at: staging)
  }

  static let maxManifest = 32 * 1024 * 1024
  static let maxImage = 96 * 1024 * 1024
  static func member(_ index: Int) -> String { String(format: "Images/%06d.png", index + 1) }

  // Preserve original filenames for the chat's studioFiles links and legacy Favorites/ records.
  static func validName(_ name: String) -> Bool {
    let base = name.hasPrefix("Favorites/") ? String(name.dropFirst("Favorites/".count)) : name
    return !base.hasPrefix(".") && base.hasSuffix(".png") && base.utf8.count <= 255
      && base.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\:").union(.controlCharacters))
        == nil
  }

  static func checkPNG(_ data: Data) throws {
    guard data.count <= maxImage, data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = props[kCGImagePropertyPixelWidth] as? Int,
      let height = props[kCGImagePropertyPixelHeight] as? Int,
      (1...8192).contains(width), (1...8192).contains(height), width * height <= 20_000_000
    else { throw Failure.invalidImage }
  }

  static func open(_ file: URL) throws -> (BackupZIP, [StudioEntry]) {
    do {
      let bytes = try Data(contentsOf: file, options: .alwaysMapped)
      guard bytes.count < UInt32.max else { throw Failure.tooLarge }
      let zip = try BackupZIP(bytes) { $0 == catalog || $0.hasPrefix("Images/") }
      guard let json = try zip.read(catalog, limit: maxManifest) else { throw Failure.invalid }
      let manifest = try JSONDecoder().decode(Manifest.self, from: json)
      guard manifest.format == format, !manifest.entries.isEmpty, manifest.entries.count < 65534
      else { throw Failure.invalid }
      var names = Set<String>()
      for (i, entry) in manifest.entries.enumerated() {
        guard !entry.deleted, validName(entry.filename),
          names.insert(entry.filename.lowercased()).inserted, zip.contains(member(i)),
          (Date.distantPast...Date.distantFuture).contains(entry.date)
        else { throw Failure.invalid }
      }
      return (zip, manifest.entries)
    } catch let error as Failure { throw error } catch { throw Failure.invalid }
  }

  static func original(_ zip: BackupZIP, index: Int) throws -> Data {
    guard let data = try? zip.read(member(index), limit: maxImage) else { throw Failure.invalid }
    try checkPNG(data)
    return data
  }
}

extension StudioStore {
  func inventory(selection: Set<String>? = nil) throws -> StudioBackup.Inventory {
    let library = try load()
    var items: [StudioEntry] = []
    var bytes: Int64 = 0
    var trashBytes: Int64 = 0
    var trashCount = 0
    for item in library.entries {
      try Task.checkCancellation()
      if let selection, !selection.contains(item.filename) { continue }
      let size = Int64(try library.url(item).resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
      if item.deleted {
        trashBytes += size
        trashCount += 1
      } else {
        items.append(item)
        bytes += size
      }
    }
    return .init(items: items, bytes: bytes, trashCount: trashCount, trashBytes: trashBytes)
  }

  func exportBackup(names: Set<String>, to file: URL) throws {
    let library = try load()
    let items = library.entries.filter { !$0.deleted && names.contains($0.filename) }
    guard !items.isEmpty else { throw StudioBackup.Failure.empty }
    guard items.count == names.count else { throw StudioBackup.Failure.changed }
    let manifest = StudioBackup.Manifest(format: StudioBackup.format, entries: items)
    let json = try JSONEncoder().encode(manifest)
    guard json.count <= StudioBackup.maxManifest else { throw StudioBackup.Failure.tooLarge }
    var writer = try StudioZIPWriter(file)
    do {
      try writer.append(StudioBackup.catalog, json)
      for (index, item) in items.enumerated() {
        try Task.checkCancellation()
        try autoreleasepool {
          let url = library.url(item)
          guard StudioBackup.validName(item.filename),
            try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
          else { throw StudioBackup.Failure.invalidImage }
          let data = try Data(contentsOf: url, options: .alwaysMapped)
          try StudioBackup.checkPNG(data)
          try writer.append(StudioBackup.member(index), data)
        }
      }
      try writer.finish()
    } catch {
      try? writer.handle.close()
      try? FileManager.default.removeItem(at: file)
      throw error
    }
  }

  func reviewBackup(_ file: URL) throws -> StudioBackup.Review {
    let (zip, entries) = try StudioBackup.open(file)
    let existing = Set(try load().entries.map { $0.filename.lowercased() })
    var pending = Set<String>()
    var bytes: Int64 = 0
    for (index, item) in entries.enumerated() {
      try Task.checkCancellation()
      if existing.contains(item.filename.lowercased()) { continue }
      let size = try autoreleasepool { try StudioBackup.original(zip, index: index).count }
      bytes += Int64(size)
      guard bytes < UInt32.max else { throw StudioBackup.Failure.tooLarge }
      pending.insert(item.filename)
    }
    return .init(source: file, entries: entries, pending: pending, bytes: bytes)
  }

  func restoreBackup(_ review: StudioBackup.Review) throws -> Int {
    var library = try load()
    let (zip, entries) = try StudioBackup.open(review.source)
    guard entries == review.entries else { throw StudioBackup.Failure.changed }
    let existing = Set(library.entries.map { $0.filename.lowercased() })
    var added: [StudioEntry] = []
    let fm = FileManager.default
    do {
      for (index, item) in entries.enumerated()
      where review.pending.contains(item.filename)
        && !existing.contains(item.filename.lowercased())
      {
        try Task.checkCancellation()
        let url = library.url(item)
        try autoreleasepool {
          let data = try StudioBackup.original(zip, index: index)
          let folder = url.deletingLastPathComponent()
          try fm.createDirectory(at: folder, withIntermediateDirectories: true)
          guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true
          else { throw StudioBackup.Failure.invalid }
          try data.write(to: url, options: [.withoutOverwriting, .completeFileProtection])
        }
        added.append(item)
      }
      try Task.checkCancellation()
      if !added.isEmpty { try library.mergeRestored(added) }
      return added.count
    } catch {
      for item in added { try? fm.removeItem(at: library.url(item)) }
      throw error
    }
  }
}
