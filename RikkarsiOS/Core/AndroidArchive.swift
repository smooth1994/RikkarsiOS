import Foundation
import zlib

nonisolated enum AndroidImportError: LocalizedError {
  case archive, schema, tooLarge, empty
  var errorDescription: String? {
    switch self {
    case .archive: return "无法读取 Android 备份。请选择未加密的原始 ZIP 文件。"
    case .schema: return "会话数据库格式不兼容或数据损坏。请使用包含数据库的新版 Android 备份。"
    case .tooLarge: return "配置文件超过 16 MB 或数据库超过 256 MB。请缩小备份后重试。"
    case .empty: return "备份中没有可以导入的记录。"
    }
  }
}

// Read only the two named files produced by BackupArchive.kt. Uploaded files,
// paths and links from the archive are never materialized in the file system.
nonisolated struct AndroidArchive {
  private let zip: BackupZIP
  init(_ bytes: Data) throws {
    do {
      zip = try BackupZIP(bytes, including: { $0 == "settings.json" || $0 == "rikka_hub.db" })
      guard zip.contains("settings.json") else { throw AndroidImportError.archive }
    } catch { throw AndroidImportError.archive }
  }

  func read(_ name: String) throws -> Data? {
    do {
      return try zip.read(name, limit: (name == "settings.json" ? 16 : 256) * 1024 * 1024)
    } catch BackupZIP.Failure.tooLarge { throw AndroidImportError.tooLarge }
    catch { throw AndroidImportError.archive }
  }
}

/// Index ZIP32 records in memory, reading only explicitly requested members. No extraction to paths.
nonisolated struct BackupZIP {
  enum Failure: Error { case archive, tooLarge }
  func contains(_ name: String) -> Bool { entries[name] != nil }

  private let bytes: Data
  private let entries: [String: Int]
  private let directory: Int

  init(_ bytes: Data, including: (String) -> Bool) throws {
    self.bytes = bytes
    guard bytes.count >= 22, bytes.startIndex == 0 else { throw Failure.archive }
    let floor = max(0, bytes.count - 65557)
    guard
      let end = stride(from: bytes.count - 22, through: floor, by: -1).first(where: {
        bytes.u32($0) == 0x0605_4b50 && $0 + 22 + bytes.u16($0 + 20) == bytes.count
      }), bytes.u32(end + 4) == 0, bytes.u16(end + 8) == bytes.u16(end + 10)
    else { throw Failure.archive }
    let start = bytes.u32(end + 16)
    guard start + bytes.u32(end + 12) == end else { throw Failure.archive }
    directory = start
    var offset = start
    var found: [String: Int] = [:]
    for _ in 0..<bytes.u16(end + 10) {
      guard offset + 46 <= end, bytes.u32(offset) == 0x0201_4b50 else {
        throw Failure.archive
      }
      let nameEnd = offset + 46 + bytes.u16(offset + 28)
      let next = nameEnd + bytes.u16(offset + 30) + bytes.u16(offset + 32)
      guard next <= end else { throw Failure.archive }
      let name = String(decoding: bytes[offset + 46..<nameEnd], as: UTF8.self)
      if including(name) {
        guard found[name] == nil else { throw Failure.archive }
        found[name] = offset
      }
      offset = next
    }
    guard offset == end else { throw Failure.archive }
    entries = found
  }

  func read(_ name: String, limit: Int) throws -> Data? {
    guard let entry = entries[name] else { return nil }
    let method = bytes.u16(entry + 10)
    let local = bytes.u32(entry + 42)
    guard bytes.u16(entry + 8) & 1 == 0, local + 30 <= directory, bytes.u16(local + 6) & 1 == 0,
      bytes.u32(local) == 0x0403_4b50, bytes.u16(local + 8) == method
    else { throw Failure.archive }
    let nameEnd = local + 30 + bytes.u16(local + 26)
    let start = nameEnd + bytes.u16(local + 28)
    let length = bytes.u32(entry + 20)
    let size = bytes.u32(entry + 24)
    guard start + length <= directory,
      String(decoding: bytes[local + 30..<nameEnd], as: UTF8.self) == name,
      size > 0, length > 0
    else { throw Failure.archive }
    guard size <= limit else {
      throw Failure.tooLarge
    }
    var data: Data
    switch method {
    case 0 where length == size: data = bytes.subdata(in: start..<start + length)
    case 8:
      data = Data(count: size)
      var stream = z_stream()
      guard
        inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
      else { throw Failure.archive }
      defer { inflateEnd(&stream) }
      let status = bytes.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
        data.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) in
          stream.next_in = UnsafeMutablePointer(
            mutating: src.bindMemory(to: Bytef.self).baseAddress!.advanced(by: start))
          stream.avail_in = uInt(length)
          stream.next_out = dst.bindMemory(to: Bytef.self).baseAddress
          stream.avail_out = uInt(size)
          return inflate(&stream, Z_FINISH)
        }
      }
      guard status == Z_STREAM_END, stream.total_out == size, stream.total_in == length else {
        throw Failure.archive
      }
    default: throw Failure.archive
    }
    let crc = data.withUnsafeBytes {
      crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(size))
    }
    guard crc == bytes.u32(entry + 16) else { throw Failure.archive }
    return data
  }
}

nonisolated extension Data {
  fileprivate func u16(_ i: Int) -> Int { Int(self[i]) | (Int(self[i + 1]) << 8) }
  fileprivate func u32(_ i: Int) -> Int { u16(i) | (u16(i + 2) << 16) }
}
