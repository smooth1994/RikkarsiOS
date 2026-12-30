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
