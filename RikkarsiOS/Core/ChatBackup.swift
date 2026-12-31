import Foundation
import UIKit
import UniformTypeIdentifiers

struct ChatBackup: Codable {
  struct Thread: Codable {
    let conversation: ConversationRecord
    let assistantID: String?
    let metadata: ConversationMetadataRecord?
    var messages: [MessageRecord]
    var info: [String: MessageInfo]
    let tags: [String]
    let prompt: String?
    var pinned: Bool?
    var summary: ConversationSummaryRecord?
  }
  struct ModelList: Codable {
    let models: [String]
    let tags: [String]
    let enabled: Bool
    var favorites: [String]?
  }
  let format: String
  let providers: [ProviderRecord]
  let assistants: [AssistantRecord]
  let threads: [Thread]
  let skills: [SkillRecord]
  let memories: [MemoryRecord]
  var templates: [MemoryTableTemplateRecord]?
  var documents: [MemoryTableDocumentRecord]?
  var revisions: [MemoryTableDocumentRecord]?
  var providerOptions: [String: ModelList]?

  @MainActor
  static func export() throws -> ChatBackup {
    let db = AppDatabase.shared
    let metadata = try db.conversationMetadata()
    let threads = try db.conversations().map { item in
      Thread(
        conversation: item, assistantID: try db.assistantID(forConversation: item.id),
        metadata: metadata.first { $0.conversationID == item.id },
        messages: try db.messages(for: item.id),
        info: try db.messageInfo(for: item.id), tags: ChatPreferences.strings("tags." + item.id),
        prompt: UserDefaults.standard.string(forKey: "chat.prompt." + item.id),
        pinned: ChatPreferences.strings("chat.pinned").contains(item.id),
        summary: try db.conversationSummary(id: item.id))
    }
    let tables = try db.backupTables()
    var options = [String: ModelList]()
    for p in try db.providers() {
      options[p.id] = ModelList(
        models: ChatPreferences.models(p), tags: ChatPreferences.strings("providerTags." + p.id),
        enabled: !ChatPreferences.strings("providers.disabled").contains(p.id),
        favorites: ChatPreferences.strings("favoriteModels." + p.id))
    }
    return try ChatBackup(
      format: "rikkars-ios-1", providers: db.providers().map(\.shareable),
      assistants: db.assistants(), threads: threads, skills: db.skills(),
      memories: db.memories(includeArchived: true), templates: tables.templates,
      documents: tables.documents, revisions: tables.revisions, providerOptions: options)
  }
}

@MainActor
final class BackupPage: MaterialPage, UIDocumentPickerDelegate {
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "数据备份"
    section("创作相册")
    add(UI.row("photo.stack", "创作备份", detail: "导出原图和创作记录，或从 ZIP 恢复",
               tint: .systemTeal, id: "backup.studio") { [weak self] in
      self?.push(StudioBackupPage())
    })
    section("聊天与助手")
    add(
      UI.tile("square.and.arrow.up", "导出本地备份", "会话与内嵌附件、助手、提供商、技能、记忆与修订记录") { [weak self] in
        self?.confirm("导出明文备份？", detail: "备份包含聊天内容与个人记忆，请妥善保存。", button: "导出") { self?.export() }
      })
    add(
      UI.tile("square.and.arrow.down", "从文件恢复", "仅添加本地不存在的记录，保留现有数据") { [weak self] in
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
        picker.delegate = self
        self?.present(picker, animated: true)
      })
    add(
      UI.tile(
        "arrow.down.doc", "从 Android 导入", "选择 RikkaRs 备份 ZIP，迁移会话、助手、模型与普通记忆", id: "backup.android"
      ) { [weak self] in
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.zip], asCopy: true)
        picker.delegate = self
        self?.present(picker, animated: true)
      })
    add(
      UI.label(
        "本地导出采用 iOS JSON 格式。回收站内的会话不参与导出，恢复备份时也不会覆盖它们。Android ZIP 需包含数据库才能迁移会话。Android 媒体和工具记录仅保留文字标记。API 密钥、自定义请求头和请求体、授权目录、MCP、会话背景、头像与偏好设置不在聊天备份范围内。聊天中的生图结果只保留预览图，原图请使用上方的「创作备份」。",
        13,
        color: Ink.onSurfaceVariant, lines: 0))
  }
  private func export() {
    do {
      let backup = try ChatBackup.export()
      let file = FileManager.default.temporaryDirectory.appendingPathComponent(
        "RikkaRs-\(Int(Date().timeIntervalSince1970)).json")
      try JSONEncoder().encode(backup).write(to: file, options: [.atomic, .completeFileProtection])
      let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: false)
      picker.delegate = self
      exportedFile = file
      present(picker, animated: true)
    } catch { notice("导出失败", error.localizedDescription) }
  }
  private var exportedFile: URL?
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if let exportedFile {
      try? FileManager.default.removeItem(at: exportedFile)
      self.exportedFile = nil
    }
  }
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL])
  {
    if exportedFile != nil {
      documentPickerWasCancelled(controller)
      return
    }
    guard let url = urls.first else { return }
    if url.pathExtension.lowercased() == "zip" {
      let spinner = UIActivityIndicatorView(style: .large)
      spinner.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
      view.addSubview(spinner)
      spinner.startAnimating()
      column.isUserInteractionEnabled = false
      Task { [weak self] in
        defer {
          spinner.removeFromSuperview()
          self?.column.isUserInteractionEnabled = true
        }
        do {
          let backup = try await Task.detached(priority: .userInitiated) {
            try AndroidImport.decode(Data(contentsOf: url, options: .mappedIfSafe))
          }.value
          guard let self, self.viewIfLoaded?.window != nil else { return }
          self.review(backup, android: true)
        } catch { self?.notice("读取失败", error.localizedDescription) }
      }
      return
    }
    do {
      let backup = try JSONDecoder().decode(ChatBackup.self, from: Data(contentsOf: url))
      guard backup.format == "rikkars-ios-1" else {
        notice("备份版本不兼容")
        return
      }
      review(backup, android: false)
    } catch { notice("读取失败", error.localizedDescription) }
  }

  private func review(_ backup: ChatBackup, android: Bool) {
    let info =
      "包含 \(backup.threads.count) 段会话、\(backup.assistants.count) 个助手、\(backup.providers.count) 个提供商和 \(backup.memories.count) 条普通记忆。已有记录将保留。请只导入可信文件，导入后单独设置 API Key。"
    let note = android ? "\n\nAndroid 附件和工具调用仅保留标记。当前不导入结构化记忆与技能。" : ""
    confirm(
      android ? "导入 Android 备份？" : "恢复本地备份？", detail: info + note, button: android ? "导入" : "恢复"
    ) { [weak self] in
      do {
        let count = try AppDatabase.shared.restore(backup)
        self?.notice("恢复完成", "新增 \(count) 段会话")
      } catch { self?.notice("恢复失败", error.localizedDescription) }
    }
  }
}
