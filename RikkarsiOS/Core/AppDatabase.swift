import Foundation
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

    enum CodingKeys: String, CodingTableKey {
        typealias Root = AssistantRecord
        case id, name
        case providerID = "provider_id"
        case systemPrompt = "system_prompt"
        case temperature, topP = "top_p"
        case contextMessageLimit = "context_message_limit"
        case isArchived = "is_archived"
        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct ProviderRecord: TableCodable {
    var id: String
    var name: String
    var baseURL: String
    var model: String
    var createdAt: Double

    enum CodingKeys: String, CodingTableKey {
        typealias Root = ProviderRecord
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

struct ConversationRecord: TableCodable {
    var id: String
    var title: String
    var providerID: String
    var createdAt: Double

    enum CodingKeys: String, CodingTableKey {
        typealias Root = ConversationRecord
        case id
        case title
        case providerID = "provider_id"
        case createdAt = "created_at"

        static let objectRelationalMapping = TableBinding(CodingKeys.self)
    }
}

struct MessageRecord: TableCodable {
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

final class AppDatabase {
    static let shared = AppDatabase()
    static let assistantsTable = "assistants"
    static let providersTable = "providers"
    static let conversationsTable = "conversations"
    static let messagesTable = "messages"
    static let conversationMetadataTable = "conversation_metadata"
    static let providerRequestConfigurationTable = "provider_request_configuration"

    private let database: Database
    private let assistantTable: Table<AssistantRecord>
    private let providerTable: Table<ProviderRecord>
    private let conversationTable: Table<ConversationRecord>
    private let messageTable: Table<MessageRecord>
    private let conversationMetadataTable: Table<ConversationMetadataRecord>
    private let providerRequestConfigurationTable: Table<ProviderRequestConfigurationRecord>

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        database = Database(at: appSupport.appendingPathComponent("rikkars.sqlite").path)
        assistantTable = database.getTable(named: Self.assistantsTable, of: AssistantRecord.self)
        providerTable = database.getTable(named: Self.providersTable, of: ProviderRecord.self)
        conversationTable = database.getTable(named: Self.conversationsTable, of: ConversationRecord.self)
        messageTable = database.getTable(named: Self.messagesTable, of: MessageRecord.self)
        conversationMetadataTable = database.getTable(named: Self.conversationMetadataTable, of: ConversationMetadataRecord.self)
        providerRequestConfigurationTable = database.getTable(named: Self.providerRequestConfigurationTable, of: ProviderRequestConfigurationRecord.self)
        do {
            try database.create(table: Self.assistantsTable, of: AssistantRecord.self)
            try database.create(table: Self.providersTable, of: ProviderRecord.self)
            try database.create(table: Self.conversationsTable, of: ConversationRecord.self)
            try database.create(table: Self.messagesTable, of: MessageRecord.self)
            try database.create(table: Self.conversationMetadataTable, of: ConversationMetadataRecord.self)
            try database.create(table: Self.providerRequestConfigurationTable, of: ProviderRequestConfigurationRecord.self)
        } catch {
            NSLog("Database schema initialization failed: %@", String(describing: error))
        }
    }

    func assistants() throws -> [AssistantRecord] { try assistantTable.getObjects() }

    func save(_ assistant: AssistantRecord) throws {
        try database.run(transaction: { _ in
            try self.assistantTable.delete(where: AssistantRecord.CodingKeys.id == assistant.id)
            try self.assistantTable.insert([assistant])
        })
    }

    func deleteAssistant(id: String) throws {
        try assistantTable.delete(where: AssistantRecord.CodingKeys.id == id)
    }

    func providers() throws -> [ProviderRecord] {
        try providerTable.getObjects()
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
        try conversations().contains { $0.providerID == providerID }
    }

    func save(_ conversation: ConversationRecord) throws {
        try database.run(transaction: { _ in
            try self.conversationTable.delete(where: ConversationRecord.CodingKeys.id == conversation.id)
            try self.conversationTable.insert([conversation])
        })
    }

    func deleteConversation(id: String) throws {
        try database.run(transaction: { _ in
            try self.messageTable.delete(where: MessageRecord.CodingKeys.conversationID == id)
            try self.conversationMetadataTable.delete(where: ConversationMetadataRecord.CodingKeys.conversationID == id)
            try self.conversationTable.delete(where: ConversationRecord.CodingKeys.id == id)
        })
    }

    func conversations() throws -> [ConversationRecord] {
        try conversationTable.getObjects().sorted { $0.createdAt > $1.createdAt }
    }

    func conversationMetadata() throws -> [ConversationMetadataRecord] {
        try conversationMetadataTable.getObjects()
    }

    func setArchived(_ isArchived: Bool, conversationID: String) throws {
        let current = try conversationMetadataTable.getObjects().first { $0.conversationID == conversationID }
        let updated = ConversationMetadataRecord(
            conversationID: conversationID,
            isArchived: isArchived,
            folderName: current?.folderName
        )
        try database.run(transaction: { _ in
            try self.conversationMetadataTable.delete(where: ConversationMetadataRecord.CodingKeys.conversationID == conversationID)
            try self.conversationMetadataTable.insert([updated])
        })
    }

    func append(_ message: MessageRecord) throws {
        try messageTable.insert([message])
    }

    func messages(for conversationID: String) throws -> [MessageRecord] {
        try messageTable.getObjects().filter { $0.conversationID == conversationID }.sorted { $0.createdAt < $1.createdAt }
    }
}
