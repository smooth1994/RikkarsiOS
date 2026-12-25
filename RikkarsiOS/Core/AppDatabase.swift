import Foundation
import CoreFoundation
import WCDBSwift


struct AssistantRecord: TableCodable {
    var id: String
    var name: String
    var providerID: String
    var systemPrompt: String
    var temperature: Double?
    var topP: Double?
    var contextMessageLimit: Int
    var isArchived: Bool
    var preferredModel: String?
    var disabledTools: String?
    var streamOutput: Bool?
    var maxTokens: Int?
    var tagNames: String?
    var webSearch: Bool?
    var messageTemplate: String?
    var autoCompress: Bool?
    var compressionThreshold: Int?
    var compressionKeep: Int?
    var compressionTarget: Int?

    var tags: [String] {
        var seen = Set<String>()
        return (tagNames ?? "").split(whereSeparator: { $0 == "," || $0 == "，" })
            .map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    enum CodingKeys: String, CodingTableKey {
        typealias Root = AssistantRecord
        case id, name
        case providerID = "provider_id"
        case systemPrompt = "system_prompt"
        case temperature, topP = "top_p"
        case contextMessageLimit = "context_message_limit"
        case isArchived = "is_archived"
        case preferredModel = "preferred_model", disabledTools = "disabled_tools"
        case streamOutput = "stream_output", maxTokens = "max_tokens", tagNames = "tag_names"
        case webSearch = "web_search", messageTemplate = "message_template"
        case autoCompress = "auto_compress", compressionThreshold = "compression_threshold"
        case compressionKeep = "compression_keep", compressionTarget = "compression_target"
        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct ProviderRecord: TableCodable {
    var id: String
    var name: String
    var baseURL: String
    var model: String
    var createdAt: Double

    var apiType: String?

    enum CodingKeys: String, CodingTableKey {
        typealias Root = ProviderRecord
        case apiType = "api_type"
        case id
        case name
        case baseURL = "base_url"
        case model
        case createdAt = "created_at"

        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct ProviderRequestConfigurationRecord: TableCodable {
    var providerID: String
    var headersJSON: String
    var bodyJSON: String

    enum CodingKeys: String, CodingTableKey {
        typealias Root = ProviderRequestConfigurationRecord
        case providerID = "provider_id"
        case headersJSON = "headers_json"
        case bodyJSON = "body_json"

        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

nonisolated struct ConversationRecord: TableCodable {
    var id: String
    var title: String
    var providerID: String
    var createdAt: Double

    var selectedModel: String?

    enum CodingKeys: String, CodingTableKey {
        typealias Root = ConversationRecord
        case selectedModel = "selected_model"
        case id
        case title
        case providerID = "provider_id"
        case createdAt = "created_at"

        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}


struct ConversationAssistantRecord: TableCodable {
    var conversationID: String
    var assistantID: String
    enum CodingKeys: String, CodingTableKey {
        typealias Root = ConversationAssistantRecord
        case conversationID = "conversation_id"
        case assistantID = "assistant_id"
        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

nonisolated struct MessageRecord: TableCodable {
    var id: String
    var conversationID: String
    var role: String
    var content: String
    var createdAt: Double

    enum CodingKeys: String, CodingTableKey {
        typealias Root = MessageRecord
        case id
        case conversationID = "conversation_id"
        case role
        case content
        case createdAt = "created_at"

        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

// Keep the original rows and preferences intact until the user explicitly purges them.
struct ConversationTrashRecord: TableCodable {
    let conversationID: String
    let deletedAt: Double

    enum CodingKeys: String, CodingTableKey {
        typealias Root = ConversationTrashRecord
        case conversationID = "conversation_id"
        case deletedAt = "deleted_at"
        static let objectRelationalMapping = TableBinding(CodingKeys.self) {
            BindColumnConstraint(conversationID, isPrimary: true)
        }
    }
}

struct ConversationMetadataRecord: TableCodable {
    var conversationID: String
    var isArchived: Bool
    var folderName: String?

    enum CodingKeys: String, CodingTableKey {
        typealias Root = ConversationMetadataRecord
        case conversationID = "conversation_id"
        case isArchived = "is_archived"
        case folderName = "folder_name"

        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct SkillRecord: TableCodable {
    var id: String
    var name: String
    var descriptionText: String
    var content: String
    var scope: String
    var scopeID: String
    var isEnabled: Bool
    var updatedAt: Double
    enum CodingKeys: String, CodingTableKey {
        typealias Root = SkillRecord
        case id, name, content, scope
        case descriptionText = "description_text"
        case scopeID = "scope_id"
        case isEnabled = "is_enabled"
        case updatedAt = "updated_at"
        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct MemoryRecord: TableCodable {
    var id: String
    var content: String
    var scope: String
    var scopeID: String
    var createdAt: Double
    var updatedAt: Double
    var isArchived: Bool
    enum CodingKeys: String, CodingTableKey {
        typealias Root = MemoryRecord
        case id, content, scope
        case scopeID = "scope_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case isArchived = "is_archived"
        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct WorkspaceRecord: TableCodable {
    var id: String
    var name: String
    var bookmarkBase64: String
    var createdAt: Double
    enum CodingKeys: String, CodingTableKey {
        typealias Root = WorkspaceRecord
        case id, name
        case bookmarkBase64 = "bookmark_base64"
        case createdAt = "created_at"
        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct MCPServerRecord: TableCodable {
    var id: String
    var name: String
    var endpoint: String
    var headersJSON: String
    var enabled: Bool
    var allowsAutomaticTools: Bool
    var createdAt: Double
    enum CodingKeys: String, CodingTableKey {
        typealias Root = MCPServerRecord
        case id, name, endpoint, enabled
        case allowsAutomaticTools = "allows_automatic_tools"
        case headersJSON = "headers_json"
        case createdAt = "created_at"
        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct MemoryTableTemplateRecord: TableCodable {
    var id: String
    var name: String
    var descriptionText: String
    var schemaJSON: String
    var scope: String
    var scopeID: String
    var updatedAt: Double
    enum CodingKeys: String, CodingTableKey {
        typealias Root = MemoryTableTemplateRecord
        case id, name, scope
        case descriptionText = "description_text"
        case schemaJSON = "schema_json"
        case scopeID = "scope_id"
        case updatedAt = "updated_at"
        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct MemoryTableDocumentRecord: TableCodable {
    var id: String
    var templateID: String
    var title: String
    var payloadJSON: String
    var scope: String
    var scopeID: String
    var createdAt: Double
    var updatedAt: Double
    var revision: Int
    var isDeleted: Bool
    enum CodingKeys: String, CodingTableKey {
        typealias Root = MemoryTableDocumentRecord
        case id, title, scope, revision
        case templateID = "template_id"
        case payloadJSON = "payload_json"
        case scopeID = "scope_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case isDeleted = "is_deleted"
        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct ConversationSummaryRecord: TableCodable {
    var conversationID: String
    var summary: String
    var coveredThrough: Double
    var updatedAt: Double
    enum CodingKeys: String, CodingTableKey {
        typealias Root = ConversationSummaryRecord
        case conversationID = "conversation_id", summary
        case coveredThrough = "covered_through"
        case updatedAt = "updated_at"
        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct MessageInfo: Codable {
    var model: String?
    var reportedModel: String?
    var reasoning: String?
    var tokens: Int?
    var favorite = false
    var hidden = false
    var alternatives: [String] = []
    var selectedIndex = 0
    var translation: String?
    struct Version: Codable {
        let model: String?
        let reportedModel: String?
        let reasoning: String?
        let tokens: Int?
        let translation: String?
    }
    var versions: [Int: Version]?

    nonisolated mutating func snapshot() {
        if versions == nil { versions = [:] }
        versions?[selectedIndex] = Version(model: model, reportedModel: reportedModel, reasoning: reasoning, tokens: tokens, translation: translation)
    }

    nonisolated mutating func selectVersion(offset: Int) -> String? {
        guard !alternatives.isEmpty else { return nil }
        snapshot()
        selectedIndex = (selectedIndex + offset + alternatives.count) % alternatives.count
        let previous = versions?[selectedIndex]
        model = previous?.model
        reportedModel = previous?.reportedModel
        reasoning = previous?.reasoning
        tokens = previous?.tokens
        translation = previous?.translation
        return alternatives[selectedIndex]
    }
}

nonisolated struct MessageInfoRow: TableCodable {
    var messageID: String
    var conversationID: String
    var payload: String
    enum CodingKeys: String, CodingTableKey {
        typealias Root = MessageInfoRow
        case messageID, conversationID, payload
        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

final class AppDatabase {
    static let shared = AppDatabase()
    static let assistantsTable = "assistants"
    static let providersTable = "providers"
    static let conversationsTable = "conversations"
    nonisolated static let messagesTable = "messages"
    static let conversationAssistantsTable = "conversation_assistants"
    static let conversationMetadataTable = "conversation_metadata"
    static let providerRequestConfigurationTable = "provider_request_configuration"
    static let skillsTable = "skills"
    static let memoriesTable = "memories"
    static let workspacesTable = "workspaces"
    static let mcpServersTable = "mcp_servers"
    static let memoryTableTemplatesTable = "memory_table_templates"
    static let memoryTableDocumentsTable = "memory_table_documents"
    static let conversationSummariesTable = "conversation_summaries"

    private let database: Database
    private let assistantTable: Table<AssistantRecord>
    private let providerTable: Table<ProviderRecord>
    private let trashTable: Table<ConversationTrashRecord>
    private let conversationTable: Table<ConversationRecord>
    private let conversationAssistantTable: Table<ConversationAssistantRecord>
    private let messageInfoTable: Table<MessageInfoRow>
    private let messageTable: Table<MessageRecord>
    private let conversationMetadataTable: Table<ConversationMetadataRecord>
    private let providerRequestConfigurationTable: Table<ProviderRequestConfigurationRecord>
    private let skillTable: Table<SkillRecord>
    private let memoryTable: Table<MemoryRecord>
    private let workspaceTable: Table<WorkspaceRecord>
    private let mcpServerTable: Table<MCPServerRecord>
    private let memoryTableTemplateTable: Table<MemoryTableTemplateRecord>
    private let memoryTableDocumentTable: Table<MemoryTableDocumentRecord>
    private let revisionTable: Table<MemoryTableDocumentRecord>
    private let conversationSummaryTable: Table<ConversationSummaryRecord>

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        var filename = "rikkars.sqlite"
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-chat") {
            filename = "rikkars-ui-test.sqlite"
        }
#endif
        database = Database(at: appSupport.appendingPathComponent(filename).path)
        assistantTable = database.getTable(named: Self.assistantsTable, of: AssistantRecord.self)
        providerTable = database.getTable(named: Self.providersTable, of: ProviderRecord.self)
        trashTable = database.getTable(named: "conversation_trash", of: ConversationTrashRecord.self)
        conversationTable = database.getTable(named: Self.conversationsTable, of: ConversationRecord.self)
        conversationAssistantTable = database.getTable(named: Self.conversationAssistantsTable, of: ConversationAssistantRecord.self)
        messageInfoTable = database.getTable(named: "message_info", of: MessageInfoRow.self)
        messageTable = database.getTable(named: Self.messagesTable, of: MessageRecord.self)
        conversationMetadataTable = database.getTable(named: Self.conversationMetadataTable, of: ConversationMetadataRecord.self)
        providerRequestConfigurationTable = database.getTable(named: Self.providerRequestConfigurationTable, of: ProviderRequestConfigurationRecord.self)
        skillTable = database.getTable(named: Self.skillsTable, of: SkillRecord.self)
        memoryTable = database.getTable(named: Self.memoriesTable, of: MemoryRecord.self)
        workspaceTable = database.getTable(named: Self.workspacesTable, of: WorkspaceRecord.self)
        mcpServerTable = database.getTable(named: Self.mcpServersTable, of: MCPServerRecord.self)
        memoryTableTemplateTable = database.getTable(named: Self.memoryTableTemplatesTable, of: MemoryTableTemplateRecord.self)
        memoryTableDocumentTable = database.getTable(named: Self.memoryTableDocumentsTable, of: MemoryTableDocumentRecord.self)
        revisionTable = database.getTable(named:"memory_revisions",of:MemoryTableDocumentRecord.self)
        conversationSummaryTable = database.getTable(named: Self.conversationSummariesTable, of: ConversationSummaryRecord.self)
        do {
            try database.create(table: Self.assistantsTable, of: AssistantRecord.self)
            try database.create(table: Self.providersTable, of: ProviderRecord.self)
            try database.create(table: "conversation_trash", of: ConversationTrashRecord.self)
            try database.create(table: Self.conversationsTable, of: ConversationRecord.self)
            try database.create(table: "message_info", of: MessageInfoRow.self)
            try database.create(table: Self.messagesTable, of: MessageRecord.self)
            try database.create(table: Self.conversationAssistantsTable, of: ConversationAssistantRecord.self)
            try database.create(table: Self.conversationMetadataTable, of: ConversationMetadataRecord.self)
            try database.create(table: Self.providerRequestConfigurationTable, of: ProviderRequestConfigurationRecord.self)
            try database.create(table: Self.skillsTable, of: SkillRecord.self)
            try database.create(table: Self.memoriesTable, of: MemoryRecord.self)
            try database.create(table: Self.workspacesTable, of: WorkspaceRecord.self)
            try database.create(table: Self.mcpServersTable, of: MCPServerRecord.self)
            try database.create(table: Self.memoryTableTemplatesTable, of: MemoryTableTemplateRecord.self)
            try database.create(table: Self.memoryTableDocumentsTable, of: MemoryTableDocumentRecord.self)
            try database.create(table:"memory_revisions",of:MemoryTableDocumentRecord.self)
            try database.create(table: Self.conversationSummariesTable, of: ConversationSummaryRecord.self)
        } catch {
            NSLog("Database schema initialization failed: %@", String(describing: error))
        }
    }

#if DEBUG
    func resetAndSeedForChatUITest() throws {
        try deleteAllConversations()
        for assistant in try assistants() { try deleteAssistant(id: assistant.id) }
        for provider in try providers() { try deleteProvider(id: provider.id) }
        if ProcessInfo.processInfo.arguments.contains("--unconfigured") { return }
        UserDefaults.standard.removeObject(forKey:"models.ui-test-provider")
        try save(ProviderRecord(
            id: "ui-test-provider",
            name: "UI Test Provider",
            baseURL: "https://example.invalid/v1",
            model: "ui-test-model",
            createdAt: Date().timeIntervalSince1970
        ))
        if ProcessInfo.processInfo.arguments.contains("--sample-thread") {
            var provider = try providers()[0]
            provider.model = "deepseek-v4.1-flash-1214"
            provider.name = "基元律动"
            try save(provider)
            let now = Date().timeIntervalSince1970 - 60
            let thread = ConversationRecord(id:"sample-thread",title:"东京的春天",providerID:provider.id,createdAt:now + 1)
            try save(thread)
            try append(MessageRecord(id:"sample-user",conversationID:thread.id,role:"user",content:"用一句话描写东京的春天。",createdAt:now + 2))
            let message = MessageRecord(id:"sample-reply",conversationID:thread.id,role:"assistant",content:"电车驶过目黑川时，窗外的樱花正一片片落在水面上。",createdAt:now + 3)
            try storeMessage(message,info:MessageInfo(model:provider.model,tokens:54))
            if ProcessInfo.processInfo.arguments.contains("--library") {
                let second = ConversationRecord(id: "sample-second", title: "京都旅行", providerID: provider.id, createdAt: now)
                try save(second)
                try storeMessage(MessageRecord(id: "second-reply", conversationID: second.id, role: "assistant",
                                              content: "东京到京都的新干线", createdAt: now), info: MessageInfo(favorite: true))
            }
            if ProcessInfo.processInfo.arguments.contains("--rich-reply") {
                let fence = String(repeating:"\u{60}",count:3)
                let content = """
                **勾股定理**

                直角三角形两条直角边的长度分别为 $a$ 和 $b$，斜边的长度为

                $$c = \\sqrt{a^2 + b^2}$$

                \(fence)mermaid
                graph LR
                    A[输入边长] --> B[平方求和] --> C[开方]
                \(fence)
                """
                try storeMessage(MessageRecord(id:"sample-rich",conversationID:thread.id,role:"assistant",content:content,createdAt:now + 4), info:MessageInfo(model:provider.model))
            }
        }
    }
#endif

    func assistants() throws -> [AssistantRecord] { try assistantTable.getObjects() }

    func save(_ assistant: AssistantRecord) throws {
        try database.run(transaction: { _ in
            try self.assistantTable.delete(where: AssistantRecord.CodingKeys.id == assistant.id)
            try self.assistantTable.insert([assistant])
        })
    }

    func deleteAssistant(id: String) throws {
        let configs = try providerRequestConfigurationTable.getObjects().filter { $0.providerID.hasPrefix("assistant." + id + ".") }
        try database.run(transaction: { _ in
            for config in configs {
                try self.providerRequestConfigurationTable.delete(where:ProviderRequestConfigurationRecord.CodingKeys.providerID == config.providerID)
            }
            try self.assistantTable.delete(where: AssistantRecord.CodingKeys.id == id)
        })
    }

    func assistantIsInUse(id: String) throws -> Bool {
        try conversationAssistantTable.getObjects().contains { $0.assistantID == id }
    }

    func assistantID(forConversation id: String) throws -> String? {
        try conversationAssistantTable.getObjects().first { $0.conversationID == id }?.assistantID
    }

    func link(_ conversationID: String, toAssistant assistantID: String) throws {
        try database.run(transaction: { _ in
            try self.conversationAssistantTable.delete(where: ConversationAssistantRecord.CodingKeys.conversationID == conversationID)
            try self.conversationAssistantTable.insert([ConversationAssistantRecord(conversationID: conversationID, assistantID: assistantID)])
        })
    }

    func providers() throws -> [ProviderRecord] {
        try providerTable.getObjects()
    }

    func provider(id: String) throws -> ProviderRecord? {
        try providerTable.getObject(where: ProviderRecord.CodingKeys.id == id)
    }

    func save(_ provider: ProviderRecord) throws {
        try database.run(transaction: { _ in
            try self.providerTable.delete(where: ProviderRecord.CodingKeys.id == provider.id)
            try self.providerTable.insert([provider])
        })
    }

    func deleteProvider(id: String) throws {
        try database.run(transaction: { _ in
            try self.providerRequestConfigurationTable.delete(where: ProviderRequestConfigurationRecord.CodingKeys.providerID == id)
            try self.providerTable.delete(where: ProviderRecord.CodingKeys.id == id)
        })
    }

    func requestConfiguration(providerID: String) throws -> ProviderRequestConfigurationRecord? {
        try providerRequestConfigurationTable.getObjects().first { $0.providerID == providerID }
    }

    func save(_ configuration: ProviderRequestConfigurationRecord) throws {
        try database.run(transaction: { _ in
            try self.providerRequestConfigurationTable.delete(
                where: ProviderRequestConfigurationRecord.CodingKeys.providerID == configuration.providerID
            )
            try self.providerRequestConfigurationTable.insert([configuration])
        })
    }

    func hasConversations(using providerID: String) throws -> Bool {
        try conversationTable.getObject(where: ConversationRecord.CodingKeys.providerID == providerID) != nil
    }

    func save(_ conversation: ConversationRecord, assistantID: String? = nil) throws {
        try database.run(transaction: { _ in
            try self.conversationTable.delete(where: ConversationRecord.CodingKeys.id == conversation.id)
            try self.conversationTable.insert([conversation])
            if let assistantID {
                try self.conversationAssistantTable.delete(where: ConversationAssistantRecord.CodingKeys.conversationID == conversation.id)
                try self.conversationAssistantTable.insert([ConversationAssistantRecord(conversationID: conversation.id, assistantID: assistantID)])
            }
        })
    }

    /// Saves the conversation metadata and its first message as one unit. This is
    /// used by chat so a failed database write cannot leave a titled, empty thread.
    func save(_ conversation: ConversationRecord, appending message: MessageRecord, assistantID: String? = nil) throws {
        guard message.conversationID == conversation.id else { throw DatabaseError.messageConversationMismatch }
        try database.run(transaction: { _ in
            try self.conversationTable.delete(where: ConversationRecord.CodingKeys.id == conversation.id)
            try self.conversationTable.insert([conversation])
            if let assistantID {
                try self.conversationAssistantTable.delete(where: ConversationAssistantRecord.CodingKeys.conversationID == conversation.id)
                try self.conversationAssistantTable.insert([ConversationAssistantRecord(conversationID: conversation.id, assistantID: assistantID)])
            }
            try self.messageTable.insert([message])
        })
    }

    func deleteAllConversations() throws {
        let ids = try conversationTable.getObjects().map(\.id)
        try database.run(transaction: { _ in
            try self.trashTable.delete()
            try self.messageInfoTable.delete()
            try self.messageTable.delete()
            try self.conversationMetadataTable.delete()
            try self.conversationSummaryTable.delete()
            try self.conversationAssistantTable.delete()
            try self.conversationTable.delete()
        })
        ids.forEach { ChatPreferences.removeConversationSettings($0) }
    }

    func deleteConversation(id: String) throws {
        try database.run(transaction: { _ in try self.eraseRows([id]) })
        ChatPreferences.removeConversationSettings(id)
    }

    private func eraseRows(_ ids: [String]) throws {
        try messageInfoTable.delete(where: MessageInfoRow.CodingKeys.conversationID.in(ids))
        try messageTable.delete(where: MessageRecord.CodingKeys.conversationID.in(ids))
        try conversationMetadataTable.delete(where: ConversationMetadataRecord.CodingKeys.conversationID.in(ids))
        try conversationSummaryTable.delete(where: ConversationSummaryRecord.CodingKeys.conversationID.in(ids))
        try conversationAssistantTable.delete(where: ConversationAssistantRecord.CodingKeys.conversationID.in(ids))
        try conversationTable.delete(where: ConversationRecord.CodingKeys.id.in(ids))
        try trashTable.delete(where: ConversationTrashRecord.CodingKeys.conversationID.in(ids))
    }

    enum ConversationChange {
        case archive(Bool), folder(String?), trash, restore, purge
    }

    /// Validate the whole selection inside the transaction. A stale selection must
    /// never silently purge a restored conversation or apply only part of a batch.
    func changeConversations(_ selection: Set<String>, _ change: ConversationChange) throws {
        guard !selection.isEmpty else { return }
        let ids = Array(selection)
        try database.run(transaction: { _ in
            let existing = try self.conversationTable.getObjects(where: ConversationRecord.CodingKeys.id.in(ids))
            guard Set(existing.map(\.id)) == selection else { throw DatabaseError.staleSelection }
            let inTrash = try self.trashTable.getObjects(where: ConversationTrashRecord.CodingKeys.conversationID.in(ids))
            switch change {
            case .restore, .purge:
                guard Set(inTrash.map(\.conversationID)) == selection else { throw DatabaseError.staleSelection }
                if case .purge = change {
                    try self.eraseRows(ids)
                } else {
                    try self.trashTable.delete(where: ConversationTrashRecord.CodingKeys.conversationID.in(ids))
                }
            case .trash:
                guard inTrash.isEmpty else { throw DatabaseError.staleSelection }
                let now = Date().timeIntervalSince1970
                try self.trashTable.insert(ids.map { ConversationTrashRecord(conversationID: $0, deletedAt: now) })
            case .archive, .folder:
                guard inTrash.isEmpty else { throw DatabaseError.staleSelection }
                let key = ConversationMetadataRecord.CodingKeys.conversationID
                let current = try self.conversationMetadataTable.getObjects(where: key.in(ids))
                let lookup = Dictionary(current.map { ($0.conversationID, $0) }, uniquingKeysWith: { _, last in last })
                let updated = try ids.map { id in
                    var row = lookup[id] ?? ConversationMetadataRecord(conversationID: id, isArchived: false)
                    if case .archive(let archived) = change { row.isArchived = archived }
                    if case .folder(let name) = change {
                        row.folderName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
                        if row.folderName == "" { throw DatabaseError.invalidFolderName }
                    }
                    return row
                }
                try self.conversationMetadataTable.delete(where: key.in(ids))
                try self.conversationMetadataTable.insert(updated)
            }
        })
        if case .purge = change { ids.forEach { ChatPreferences.removeConversationSettings($0) } }
    }

    func createConversationBranch(from conversationID: String, through messageID: String) throws -> (ConversationRecord, String?) {
        guard let source = try conversationTable.getObjects().first(where: { $0.id == conversationID }) else {
            throw DatabaseError.conversationNotFound
        }
        let sourceMessages = try messages(for: conversationID)
        guard let endIndex = sourceMessages.firstIndex(where: { $0.id == messageID && $0.role == "user" }) else {
            throw DatabaseError.branchPointNotFound
        }
        let branchID = UUID().uuidString
        let branch = ConversationRecord(id: branchID, title: "\(source.title)（分支）", providerID: source.providerID, createdAt: Date().timeIntervalSince1970, selectedModel: source.selectedModel)
        let prefix = sourceMessages[...endIndex].map { message in
            MessageRecord(id: UUID().uuidString, conversationID: branchID, role: message.role, content: message.content, createdAt: message.createdAt)
        }
        let info = try messageInfo(for: conversationID)
        let copied = try zip(sourceMessages, prefix).compactMap { original, copy -> MessageInfoRow? in
            guard let metadata = info[original.id] else { return nil }
            return MessageInfoRow(messageID: copy.id, conversationID: branchID, payload: String(decoding: try JSONEncoder().encode(metadata), as: UTF8.self))
        }
        let assistantID = try assistantID(forConversation: conversationID)
        let sourceMetadata = try conversationMetadataTable.getObjects().first { $0.conversationID == conversationID }
        let branchMetadata = ConversationMetadataRecord(conversationID: branchID, isArchived: false, folderName: sourceMetadata?.folderName)
        try database.run(transaction: { _ in
            try self.conversationTable.insert([branch])
            try self.messageTable.insert(prefix)
            if !copied.isEmpty { try self.messageInfoTable.insert(copied) }
            if let assistantID {
                try self.conversationAssistantTable.insert([ConversationAssistantRecord(conversationID: branchID, assistantID: assistantID)])
            }
            if sourceMetadata != nil { try self.conversationMetadataTable.insert([branchMetadata]) }
        })
        ChatPreferences.copyConversationSettings(from: conversationID, to: branchID)
        return (branch, assistantID)
    }

    func searchRecords() async throws -> [SearchRecord] {
        let threads = try conversations()
        let links = try conversationAssistantTable.getObjects()
        let assistants = Dictionary(links.map { ($0.conversationID, $0.assistantID) }, uniquingKeysWith: { _, last in last })
        return try await Self.readSearchRecords(path: database.path, threads: threads, assistants: assistants)
    }

    // A single cursor per table avoids N scans for N threads. Only retain the
    // searchable text, never the original attachment payloads, in the index.
    @concurrent private static func readSearchRecords(
        path: String, threads: [ConversationRecord], assistants: [String: String]
    ) async throws -> [SearchRecord] {
        struct Flags: Decodable { let favorite: Bool? }
        let db = Database(at: path)
        let visible = Dictionary(threads.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var records = threads.map {
            SearchRecord(thread: $0, assistantID: assistants[$0.id], messageID: nil,
                         text: $0.title, time: $0.createdAt, role: .title)
        }
        guard !threads.isEmpty else { return records }
        var favorites = Set<String>()
        let decoder = JSONDecoder()
        let info = try db.prepareSelect(of: MessageInfoRow.self, fromTable: "message_info")
        while let row = try info.nextObject(of: MessageInfoRow.self) {
            try Task.checkCancellation()
            if visible[row.conversationID] != nil,
               (try? decoder.decode(Flags.self, from: Data(row.payload.utf8)))?.favorite == true {
                favorites.insert(row.messageID)
            }
        }
        let messages = try db.prepareSelect(of: MessageRecord.self, fromTable: messagesTable)
        while let message = try messages.nextObject(of: MessageRecord.self) {
            try Task.checkCancellation()
            guard let thread = visible[message.conversationID] else { continue }
            records.append(SearchRecord(thread: thread, assistantID: assistants[thread.id], messageID: message.id,
                text: SearchRecord.body(message.content), time: message.createdAt,
                role: .init(message.role), favorite: favorites.contains(message.id)))
        }
        return records
    }

    func trashDates() throws -> [String: Double] {
        Dictionary(uniqueKeysWithValues: try trashTable.getObjects().map { ($0.conversationID, $0.deletedAt) })
    }

    func conversations(inTrash: Bool = false) throws -> [ConversationRecord] {
        let dates = try trashDates()
        return try conversationTable.getObjects().filter { (dates[$0.id] != nil) == inTrash }.sorted {
            let a = dates[$0.id] ?? $0.createdAt
            let b = dates[$1.id] ?? $1.createdAt
            return a == b ? $0.createdAt > $1.createdAt : a > b
        }
    }

    func conversationMetadata() throws -> [ConversationMetadataRecord] {
        try conversationMetadataTable.getObjects()
    }

    func setArchived(_ isArchived: Bool, conversationID: String) throws {
        try changeConversations([conversationID], .archive(isArchived))
    }

    func setFolder(_ folderName: String?, conversationID: String) throws {
        try changeConversations([conversationID], .folder(folderName))
    }

    func folderNames() throws -> [String] {
        Array(Set(try conversationMetadataTable.getObjects().compactMap(\.folderName))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func renameFolder(_ oldName: String, to newName: String) throws {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw DatabaseError.invalidFolderName }
        let records = try conversationMetadataTable.getObjects().filter { $0.folderName == oldName }
        try database.run(transaction: { _ in
            for record in records {
                try self.conversationMetadataTable.delete(where: ConversationMetadataRecord.CodingKeys.conversationID == record.conversationID)
                try self.conversationMetadataTable.insert([ConversationMetadataRecord(conversationID: record.conversationID, isArchived: record.isArchived, folderName: name)])
            }
        })
    }

    func deleteFolder(_ name: String) throws {
        let records = try conversationMetadataTable.getObjects().filter { $0.folderName == name }
        try database.run(transaction: { _ in
            for record in records {
                try self.conversationMetadataTable.delete(where: ConversationMetadataRecord.CodingKeys.conversationID == record.conversationID)
                try self.conversationMetadataTable.insert([ConversationMetadataRecord(conversationID: record.conversationID, isArchived: record.isArchived, folderName: nil)])
            }
        })
    }

    func append(_ message: MessageRecord) throws {
        try messageTable.insert([message])
    }

    func messages(for conversationID: String) throws -> [MessageRecord] {
        try messageTable.getObjects(where: MessageRecord.CodingKeys.conversationID == conversationID).sorted { $0.createdAt < $1.createdAt }
    }

    func messageInfo(for conversationID: String) throws -> [String: MessageInfo] {
        let rows: [MessageInfoRow] = try messageInfoTable.getObjects(where: MessageInfoRow.CodingKeys.conversationID == conversationID)
        return try rows.reduce(into: [:]) { result, row in
            result[row.messageID] = try JSONDecoder().decode(MessageInfo.self, from: Data(row.payload.utf8))
        }
    }

    func storeMessage(_ message: MessageRecord, info: MessageInfo, replace: Bool = false) throws {
        let payload = String(decoding: try JSONEncoder().encode(info), as: UTF8.self)
        let row = MessageInfoRow(messageID: message.id, conversationID: message.conversationID, payload: payload)
        try database.run(transaction: { _ in
            if replace {
                guard let old: MessageRecord = try self.messageTable.getObject(where: MessageRecord.CodingKeys.id == message.id),
                      old.conversationID == message.conversationID else { throw DatabaseError.messageConversationMismatch }
                let existing: MessageInfoRow? = try self.messageInfoTable.getObject(where: MessageInfoRow.CodingKeys.messageID == message.id)
                let previous = try existing.map { try JSONDecoder().decode(MessageInfo.self, from: Data($0.payload.utf8)) }
                if old.content != message.content || old.role != message.role || (previous?.hidden ?? false) != info.hidden {
                    try self.messageTable.delete(where: MessageRecord.CodingKeys.id == message.id)
                    try self.messageTable.insert([message])
                    if let summary = try self.conversationSummary(id: message.conversationID), old.createdAt <= summary.coveredThrough {
                        try self.conversationSummaryTable.delete(where: ConversationSummaryRecord.CodingKeys.conversationID == message.conversationID)
                    }
                }
                try self.messageInfoTable.delete(where: MessageInfoRow.CodingKeys.messageID == message.id)
            } else {
                try self.messageTable.insert([message])
            }
            try self.messageInfoTable.insert([row])
        })
    }

    func removeMessages(_ messages: [MessageRecord], in conversationID: String) throws {
        guard messages.allSatisfy({ $0.conversationID == conversationID }) else { throw DatabaseError.messageConversationMismatch }
        try database.run(transaction: { _ in
            for message in messages {
                try self.messageTable.delete(where: MessageRecord.CodingKeys.id == message.id)
                try self.messageInfoTable.delete(where: MessageInfoRow.CodingKeys.messageID == message.id)
            }
            try self.conversationSummaryTable.delete(where: ConversationSummaryRecord.CodingKeys.conversationID == conversationID)
        })
    }

    func skills(scope: String? = nil, scopeID: String? = nil) throws -> [SkillRecord] {
        try skillTable.getObjects().filter { (scope == nil || $0.scope == scope) && (scopeID == nil || $0.scopeID == scopeID) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func save(_ skill: SkillRecord) throws {
        try database.run(transaction: { _ in
            try self.skillTable.delete(where: SkillRecord.CodingKeys.id == skill.id)
            try self.skillTable.insert([skill])
        })
    }

    func deleteSkill(id: String) throws { try skillTable.delete(where: SkillRecord.CodingKeys.id == id) }

    func memories(scope: String? = nil, scopeID: String? = nil, includeArchived: Bool = false) throws -> [MemoryRecord] {
        try memoryTable.getObjects().filter {
            (scope == nil || $0.scope == scope) && (scopeID == nil || $0.scopeID == scopeID) && (includeArchived || !$0.isArchived)
        }.sorted { $0.updatedAt > $1.updatedAt }
    }

    func save(_ memory: MemoryRecord) throws {
        try database.run(transaction: { _ in
            try self.memoryTable.delete(where: MemoryRecord.CodingKeys.id == memory.id)
            try self.memoryTable.insert([memory])
        })
    }

    func deleteMemory(id: String) throws { try memoryTable.delete(where: MemoryRecord.CodingKeys.id == id) }

    func memoryTableTemplates(includeAssistant: String? = nil) throws -> [MemoryTableTemplateRecord] {
        try memoryTableTemplateTable.getObjects().filter { $0.scope == "global" || ($0.scope == "assistant" && $0.scopeID == (includeAssistant ?? "")) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func save(_ template: MemoryTableTemplateRecord) throws {
        guard let schema = try? JSONSerialization.jsonObject(with: Data(template.schemaJSON.utf8)) as? [String: Any],
              schema["type"] as? String == "object",
              Self.isValidSchemaNode(schema) else { throw DatabaseError.invalidMemoryTableSchema }
        try database.run(transaction: { _ in
            try self.memoryTableTemplateTable.delete(where: MemoryTableTemplateRecord.CodingKeys.id == template.id)
            try self.memoryTableTemplateTable.insert([template])
        })
    }

    func deleteMemoryTableTemplate(id: String) throws {
        try database.run(transaction: { _ in
            try self.revisionTable.delete(where: MemoryTableDocumentRecord.CodingKeys.templateID == id)
            try self.memoryTableDocumentTable.delete(where: MemoryTableDocumentRecord.CodingKeys.templateID == id)
            try self.memoryTableTemplateTable.delete(where: MemoryTableTemplateRecord.CodingKeys.id == id)
        })
    }

    func memoryTableDocuments(templateID: String? = nil, includeDeleted: Bool = false) throws -> [MemoryTableDocumentRecord] {
        try memoryTableDocumentTable.getObjects().filter { (templateID == nil || $0.templateID == templateID) && (includeDeleted || !$0.isDeleted) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func memoryTableDocument(id: String, includeDeleted: Bool = false) throws -> MemoryTableDocumentRecord? {
        try memoryTableDocumentTable.getObjects().first { $0.id == id && (includeDeleted || !$0.isDeleted) }
    }

    func save(_ document: MemoryTableDocumentRecord, expectedRevision: Int? = nil) throws {
        guard let template = try memoryTableTemplateTable.getObjects().first(where: { $0.id == document.templateID }) else { throw DatabaseError.memoryTableTemplateNotFound }
        guard let payload = try? JSONSerialization.jsonObject(with: Data(document.payloadJSON.utf8)) as? [String: Any],
              let schema = try? JSONSerialization.jsonObject(with: Data(template.schemaJSON.utf8)) as? [String: Any],
              Self.memoryTablePayload(payload, conformsTo: schema, depth: 0) else { throw DatabaseError.invalidMemoryTablePayload }
        let previous = try memoryTableDocument(id: document.id, includeDeleted: true)
        if let expectedRevision {
            guard let previous, previous.revision == expectedRevision else { throw DatabaseError.memoryTableRevisionConflict }
        }
        var saved = document
        saved.revision = (previous?.revision ?? 0) + 1
        saved.createdAt = previous?.createdAt ?? document.createdAt
        try database.run(transaction: { _ in
            if let previous {
                guard previous.templateID == document.templateID else { throw DatabaseError.memoryTableRevisionConflict }
                try self.revisionTable.insert([previous])
            }
            try self.memoryTableDocumentTable.delete(where: MemoryTableDocumentRecord.CodingKeys.id == document.id)
            try self.memoryTableDocumentTable.insert([saved])
        })
    }

    func memoryRevisions(_ id: String) throws -> [MemoryTableDocumentRecord] {
        let past: [MemoryTableDocumentRecord] = try revisionTable.getObjects(where: MemoryTableDocumentRecord.CodingKeys.id == id)
        let current = try memoryTableDocument(id:id,includeDeleted:true)
        return ([current].compactMap { $0 } + past).sorted { $0.revision > $1.revision }
    }

    func setMemoryTableDocumentDeleted(_ deleted: Bool, id: String) throws {
        guard var item = try memoryTableDocument(id: id, includeDeleted: true) else { throw DatabaseError.memoryTableDocumentNotFound }
        item.isDeleted = deleted
        item.updatedAt = Date().timeIntervalSince1970
        try save(item, expectedRevision: item.revision)
    }

    func conversationSummary(id: String) throws -> ConversationSummaryRecord? {
        try conversationSummaryTable.getObjects().first { $0.conversationID == id }
    }

    func save(_ summary: ConversationSummaryRecord) throws {
        try database.run(transaction: { _ in
            try self.conversationSummaryTable.delete(where: ConversationSummaryRecord.CodingKeys.conversationID == summary.conversationID)
            try self.conversationSummaryTable.insert([summary])
        })
    }

    private static func isValidSchemaNode(_ schema: [String: Any]) -> Bool {
        guard let type = schema["type"] as? String,
              ["object", "array", "string", "number", "integer", "boolean"].contains(type) else { return false }
        if let properties = schema["properties"] as? [String: Any] {
            for value in properties.values {
                guard let property = value as? [String: Any],
                      isValidSchemaNode(property) else { return false }
            }
        }
        if type == "array", let items = schema["items"] as? [String: Any], !isValidSchemaNode(items) { return false }
        if let required = schema["required"] as? [Any], !required.allSatisfy({ $0 is String }) { return false }
        if schema["required"] != nil && !(schema["required"] is [Any]) { return false }
        if schema["properties"] != nil && !(schema["properties"] is [String: Any]) { return false }
        if schema["additionalProperties"] != nil && !(schema["additionalProperties"] is Bool) { return false }
        return true
    }

    private static func memoryTablePayload(_ payload: Any, conformsTo schema: [String: Any], depth: Int) -> Bool {
        guard depth < 16 else { return false }
        if let allowed = schema["enum"] as? [Any], !allowed.contains(where: { String(describing: $0) == String(describing: payload) }) { return false }
        guard let type = schema["type"] as? String else { return false }
        switch type {
        case "object":
            guard let object = payload as? [String: Any] else { return false }
            let required = schema["required"] as? [String] ?? []
            guard required.allSatisfy({ object[$0] != nil }) else { return false }
            let properties = schema["properties"] as? [String: Any] ?? [:]
            if schema["additionalProperties"] as? Bool == false,
               object.keys.contains(where: { properties[$0] == nil }) { return false }
            for (key, value) in object {
                guard let propertySchema = properties[key] as? [String: Any] else { continue }
                if !memoryTableValue(value, conformsTo: propertySchema, depth: depth + 1) { return false }
            }
            return true
        case "array":
            guard let values = payload as? [Any] else { return false }
            guard let itemSchema = schema["items"] as? [String: Any] else { return true }
            return values.allSatisfy { memoryTableValue($0, conformsTo: itemSchema, depth: depth + 1) }
        case "string": return payload is String
        case "number":
            guard let number = payload as? NSNumber else { return false }
            return CFGetTypeID(number) != CFBooleanGetTypeID()
        case "integer":
            guard let number = payload as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
            return number.doubleValue.rounded(.towardZero) == number.doubleValue
        case "boolean":
            guard let number = payload as? NSNumber else { return false }
            return CFGetTypeID(number) == CFBooleanGetTypeID()
        default: return false
        }
    }

    private static func memoryTableValue(_ value: Any, conformsTo schema: [String: Any], depth: Int) -> Bool {
        memoryTablePayload(value, conformsTo: schema, depth: depth)
    }

    func workspaces() throws -> [WorkspaceRecord] { try workspaceTable.getObjects().sorted { $0.createdAt < $1.createdAt } }

    func save(_ workspace: WorkspaceRecord) throws {
        try database.run(transaction: { _ in
            try self.workspaceTable.delete(where: WorkspaceRecord.CodingKeys.id == workspace.id)
            try self.workspaceTable.insert([workspace])
        })
    }

    func deleteWorkspace(id: String) throws { try workspaceTable.delete(where: WorkspaceRecord.CodingKeys.id == id) }

    func mcpServers() throws -> [MCPServerRecord] { try mcpServerTable.getObjects().sorted { $0.createdAt < $1.createdAt } }

    func save(_ server: MCPServerRecord) throws {
        try database.run(transaction: { _ in
            try self.mcpServerTable.delete(where: MCPServerRecord.CodingKeys.id == server.id)
            try self.mcpServerTable.insert([server])
        })
    }

    func deleteMCPServer(id: String) throws { try mcpServerTable.delete(where: MCPServerRecord.CodingKeys.id == id) }
}

enum DatabaseError: LocalizedError {
    case staleSelection
    case conversationNotFound
    case branchPointNotFound
    case invalidFolderName
    case messageConversationMismatch
    case invalidMemoryTableSchema
    case invalidMemoryTablePayload
    case memoryTableRevisionConflict
    case memoryTableTemplateNotFound
    case memoryTableDocumentNotFound
    var errorDescription: String? {
        switch self {
        case .staleSelection: return "所选会话已发生变化，请重新选择。"
        case .conversationNotFound: return "找不到要分支的会话。"
        case .branchPointNotFound: return "找不到可用的用户消息作为分支起点。"
        case .invalidFolderName: return "文件夹名称不能为空。"
        case .messageConversationMismatch: return "消息与会话标识不匹配。"
        case .invalidMemoryTableSchema: return "结构化记忆模板必须是有效的 JSON 对象。"
        case .invalidMemoryTablePayload: return "结构化记忆内容必须是有效的 JSON 对象。"
        case .memoryTableRevisionConflict: return "结构化记忆已在其他位置更新，请重新读取后再修改。"
        case .memoryTableTemplateNotFound: return "找不到结构化记忆模板。"
        case .memoryTableDocumentNotFound: return "找不到结构化记忆文档。"
        }
    }
}

extension AppDatabase {
    func backupTables() throws -> (templates:[MemoryTableTemplateRecord],documents:[MemoryTableDocumentRecord],revisions:[MemoryTableDocumentRecord]) {
        try (memoryTableTemplateTable.getObjects(), memoryTableDocumentTable.getObjects(), revisionTable.getObjects())
    }

    func restore(_ backup: ChatBackup) throws -> Int {
        guard backup.format == "rikkars-ios-1" else { throw CocoaError(.fileReadCorruptFile) }
        var threadIDs = Set(try conversationTable.getObjects().map(\.id))
        var assistantIDs = Set(try assistants().map(\.id))
        let localProviders = try providers()
        var providerMapping = [String:String]()
        var importedIDs = UserDefaults.standard.dictionary(forKey:"backup.providers") as? [String:String] ?? [:]
        var skillIDs = Set(try skills().map(\.id))
        var memoryIDs = Set(try memories(includeArchived:true).map(\.id))
        var templates = Dictionary(try memoryTableTemplateTable.getObjects().map { ($0.id,$0) },uniquingKeysWith:{ first,_ in first })
        var documents = Set(try memoryTableDocumentTable.getObjects().map(\.id))
        var restored: [String:MemoryTableDocumentRecord] = [:]
        var added: [ChatBackup.Thread] = []
        try database.run(transaction: { _ in
            for original in backup.providers {
                var provider = original.shareable
                guard !original.id.isEmpty, providerMapping[original.id] == nil,
                      (try? provider.api.endpoint(provider.baseURL)) != nil else { throw CocoaError(.fileReadCorruptFile) }
                // A foreign backup must not attach a new endpoint to a local Keychain account.
                if let match = localProviders.first(where: {
                    ($0.id == original.id || $0.id == importedIDs[original.id]) &&
                    $0.api == provider.api && $0.shareable.baseURL == provider.baseURL
                }) {
                    providerMapping[original.id] = match.id
                    continue
                }
                provider.id = UUID().uuidString
                provider.name = provider.name.trimmingCharacters(in:.whitespacesAndNewlines)
                providerMapping[original.id] = provider.id
                importedIDs[original.id] = provider.id
                try self.providerTable.insert([provider])
            }
            for var assistant in backup.assistants where assistantIDs.insert(assistant.id).inserted {
                assistant.providerID = providerMapping[assistant.providerID] ?? ""
                try self.assistantTable.insert([assistant])
            }
            for thread in backup.threads where threadIDs.insert(thread.conversation.id).inserted {
                let id = thread.conversation.id
                guard !id.isEmpty, !id.contains("/"), thread.messages.allSatisfy({ $0.conversationID == id }) else { throw DatabaseError.messageConversationMismatch }
                var threadRecord = thread.conversation
                threadRecord.providerID = providerMapping[threadRecord.providerID] ?? ""
                try self.conversationTable.insert([threadRecord])
                if let aid = thread.assistantID, assistantIDs.contains(aid) {
                    try self.conversationAssistantTable.insert([ConversationAssistantRecord(conversationID:id,assistantID:aid)])
                }
                if let metadata = thread.metadata, metadata.conversationID == id { try self.conversationMetadataTable.insert([metadata]) }
                for item in thread.messages {
                    let existing: MessageRecord? = try self.messageTable.getObject(where: MessageRecord.CodingKeys.id == item.id)
                    guard existing == nil, !item.id.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                    try self.messageTable.insert([item])
                    if let info = thread.info[item.id] {
                        guard info.alternatives.isEmpty || info.alternatives.indices.contains(info.selectedIndex) else { throw CocoaError(.fileReadCorruptFile) }
                        let payload = String(decoding:try JSONEncoder().encode(info),as:UTF8.self)
                        try self.messageInfoTable.insert([MessageInfoRow(messageID:item.id,conversationID:id,payload:payload)])
                    }
                }
                if let summary = thread.summary, summary.conversationID == id { try self.conversationSummaryTable.insert([summary]) }
                added.append(thread)
            }
            for template in backup.templates ?? [] where templates[template.id] == nil {
                guard let schema = try? JSONSerialization.jsonObject(with: Data(template.schemaJSON.utf8)) as? JSONObject,
                      schema["type"] as? String == "object", Self.isValidSchemaNode(schema) else { throw DatabaseError.invalidMemoryTableSchema }
                try self.memoryTableTemplateTable.insert([template])
                templates[template.id] = template
            }
            for document in backup.documents ?? [] where documents.insert(document.id).inserted {
                guard let template = templates[document.templateID],
                      let schema = try JSONSerialization.jsonObject(with:Data(template.schemaJSON.utf8)) as? JSONObject,
                      let payload = try JSONSerialization.jsonObject(with:Data(document.payloadJSON.utf8)) as? JSONObject,
                      Self.memoryTablePayload(payload,conformsTo:schema,depth:0), document.revision > 0 else { throw DatabaseError.invalidMemoryTablePayload }
                try self.memoryTableDocumentTable.insert([document])
                restored[document.id] = document
            }
            for revision in backup.revisions ?? [] {
                guard let current = restored[revision.id] else { continue }
                guard current.templateID == revision.templateID, revision.revision < current.revision, revision.revision > 0 else { throw DatabaseError.memoryTableRevisionConflict }
                try self.revisionTable.insert([revision])
            }
            for skill in backup.skills where skillIDs.insert(skill.id).inserted { try self.skillTable.insert([skill]) }
            for memory in backup.memories where memoryIDs.insert(memory.id).inserted { try self.memoryTable.insert([memory]) }
        })
        UserDefaults.standard.set(importedIDs,forKey:"backup.providers")
        for (original,options) in backup.providerOptions ?? [:] {
            guard let id = providerMapping[original], !localProviders.contains(where:{ $0.id == id }) else { continue }
            UserDefaults.standard.set(options.models,forKey:"models." + id)
            UserDefaults.standard.set(options.tags,forKey:"providerTags." + id)
            UserDefaults.standard.set(options.favorites,forKey:"favoriteModels." + id)
            if !options.enabled { ChatPreferences.toggle("providers.disabled",id) }
        }
        var names = Set(ChatPreferences.strings("chat.tags"))
        for thread in added {
            let id = thread.conversation.id
            names.formUnion(thread.tags)
            if thread.pinned == true, !ChatPreferences.strings("chat.pinned").contains(id) { ChatPreferences.toggle("chat.pinned",id) }
            UserDefaults.standard.set(thread.tags,forKey:"tags." + id)
            UserDefaults.standard.set(thread.prompt,forKey:"chat.prompt." + id)
        }
        UserDefaults.standard.set(names.sorted(),forKey:"chat.tags")
        return added.count
    }
}
