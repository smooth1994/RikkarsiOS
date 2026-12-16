//
//  RikkarsiOSTests.swift
//  RikkarsiOSTests
//
//  Created by mac on 2026/12/15.
//

import XCTest
@testable import RikkarsiOS

final class RikkarsiOSTests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    func testExample() throws {
        // This is an example of a functional test case.
        // Use XCTAssert and related functions to verify your tests produce the correct results.
        // Any test you write for XCTest can be annotated as throws and async.
        // Mark your test throws to produce an unexpected failure when your test encounters an uncaught error.
        // Mark your test async to allow awaiting for asynchronous code to complete. Check the results with assertions afterwards.
        // XCTest Documentation
        // https://developer.apple.com/documentation/xctest
    }

    func testWCDBPersistsProviderConfigurationWithoutAPIKey() throws {
        let id = UUID().uuidString
        let provider = ProviderRecord(
            id: id,
            name: "Test Provider",
            baseURL: "https://example.invalid/v1",
            model: "test-model",
            createdAt: Date().timeIntervalSince1970
        )

        try AppDatabase.shared.save(provider)

        let stored = try XCTUnwrap(AppDatabase.shared.providers().first { $0.id == id })
        XCTAssertEqual(stored.name, provider.name)
        XCTAssertEqual(stored.baseURL, provider.baseURL)
        XCTAssertEqual(stored.model, provider.model)
    }

    func testStructuredMemoryValidatesPayloadAndUsesRevisionChecks() throws {
        let templateID = UUID().uuidString
        let schema = #"{"type":"object","properties":{"title":{"type":"string"},"tags":{"type":"array","items":{"type":"string"}}},"required":["title"],"additionalProperties":false}"#
        try AppDatabase.shared.save(MemoryTableTemplateRecord(id: templateID, name: "Test table", descriptionText: "", schemaJSON: schema, scope: "global", scopeID: "", updatedAt: 1))
        let documentID = UUID().uuidString
        let first = MemoryTableDocumentRecord(id: documentID, templateID: templateID, title: "Document", payloadJSON: #"{"title":"hello","tags":["a"]}"#, scope: "global", scopeID: "", createdAt: 1, updatedAt: 1, revision: 0, isDeleted: false)
        try AppDatabase.shared.save(first)
        let stored = try XCTUnwrap(AppDatabase.shared.memoryTableDocument(id: documentID))
        XCTAssertEqual(stored.revision, 1)

        var updated = stored
        updated.payloadJSON = #"{"title":"updated","tags":["b"]}"#
        XCTAssertThrowsError(try AppDatabase.shared.save(updated, expectedRevision: 0))
        try AppDatabase.shared.save(updated, expectedRevision: 1)
        XCTAssertEqual(try AppDatabase.shared.memoryTableDocument(id: documentID)?.revision, 2)

        var invalid = updated
        invalid.payloadJSON = #"{"title":4,"unknown":true}"#
        XCTAssertThrowsError(try AppDatabase.shared.save(invalid, expectedRevision: 2))

        try AppDatabase.shared.setMemoryTableDocumentDeleted(true, id: documentID)
        XCTAssertNil(try AppDatabase.shared.memoryTableDocument(id: documentID))
        XCTAssertEqual(try AppDatabase.shared.memoryTableDocument(id: documentID, includeDeleted: true)?.revision, 3)
        try AppDatabase.shared.setMemoryTableDocumentDeleted(false, id: documentID)
        XCTAssertFalse(try XCTUnwrap(AppDatabase.shared.memoryTableDocument(id: documentID)).isDeleted)
        try AppDatabase.shared.deleteMemoryTableTemplate(id: templateID)
    }

    func testConversationSummaryIsStoredAndReplacedByConversationID() throws {
        let id = UUID().uuidString
        try AppDatabase.shared.save(ConversationSummaryRecord(conversationID: id, summary: "first", coveredThrough: 10, updatedAt: 10))
        try AppDatabase.shared.save(ConversationSummaryRecord(conversationID: id, summary: "second", coveredThrough: 20, updatedAt: 20))
        let value = try XCTUnwrap(AppDatabase.shared.conversationSummary(id: id))
        XCTAssertEqual(value.summary, "second")
        XCTAssertEqual(value.coveredThrough, 20)
    }

    func testWCDBCanUpdateProviderByIdentifier() throws {
        let id = UUID().uuidString
        let initial = ProviderRecord(id: id, name: "Before", baseURL: "https://before.example/v1", model: "model-a", createdAt: 1)
        try AppDatabase.shared.save(initial)
        let updated = ProviderRecord(id: id, name: "After", baseURL: "https://after.example/v1", model: "model-b", createdAt: 1)

        try AppDatabase.shared.save(updated)
        try AppDatabase.shared.save(ProviderRequestConfigurationRecord(
            providerID: id,
            headersJSON: "{\"X-Internal\":\"test\"}",
            bodyJSON: "{\"temperature\":0.3}"
        ))

        let matches = try AppDatabase.shared.providers().filter { $0.id == id }
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.name, "After")
        XCTAssertEqual(try AppDatabase.shared.requestConfiguration(providerID: id)?.headersJSON, "{\"X-Internal\":\"test\"}")
        try AppDatabase.shared.deleteProvider(id: id)
        XCTAssertNil(try AppDatabase.shared.requestConfiguration(providerID: id))
    }

    func testDeletingConversationAlsoDeletesItsMessages() throws {
        let conversationID = UUID().uuidString
        let conversation = ConversationRecord(
            id: conversationID,
            title: "Deletion test",
            providerID: "provider-test",
            createdAt: Date().timeIntervalSince1970
        )
        try AppDatabase.shared.save(conversation)
        try AppDatabase.shared.append(MessageRecord(
            id: UUID().uuidString,
            conversationID: conversationID,
            role: "user",
            content: "test message",
            createdAt: Date().timeIntervalSince1970
        ))

        try AppDatabase.shared.deleteConversation(id: conversationID)

        XCTAssertFalse(try AppDatabase.shared.conversations().contains { $0.id == conversationID })
        XCTAssertTrue(try AppDatabase.shared.messages(for: conversationID).isEmpty)
    }

    func testSavingFirstMessageAndConversationIsAtomic() throws {
        let conversationID = UUID().uuidString
        let conversation = ConversationRecord(id: conversationID, title: "Atomic first message", providerID: "provider-test", createdAt: 1)
        let message = MessageRecord(id: UUID().uuidString, conversationID: conversationID, role: "user", content: "hello", createdAt: 2)

        try AppDatabase.shared.save(conversation, appending: message)
        XCTAssertEqual(try AppDatabase.shared.conversations().first { $0.id == conversationID }?.title, "Atomic first message")
        XCTAssertEqual(try AppDatabase.shared.messages(for: conversationID).map(\.content), ["hello"])

        let invalidID = UUID().uuidString
        let mismatched = MessageRecord(id: UUID().uuidString, conversationID: UUID().uuidString, role: "user", content: "must not save", createdAt: 3)
        XCTAssertThrowsError(try AppDatabase.shared.save(
            ConversationRecord(id: invalidID, title: "Should roll back", providerID: "provider-test", createdAt: 3),
            appending: mismatched
        ))
        XCTAssertFalse(try AppDatabase.shared.conversations().contains { $0.id == invalidID })
        try AppDatabase.shared.deleteConversation(id: conversationID)
    }

    func testConversationCanBeArchivedAndRestored() throws {
        let conversationID = UUID().uuidString
        try AppDatabase.shared.save(ConversationRecord(
            id: conversationID,
            title: "Archive test",
            providerID: "provider-test",
            createdAt: Date().timeIntervalSince1970
        ))

        try AppDatabase.shared.setArchived(true, conversationID: conversationID)
        XCTAssertTrue(try AppDatabase.shared.conversationMetadata().first { $0.conversationID == conversationID }?.isArchived == true)

        try AppDatabase.shared.setArchived(false, conversationID: conversationID)
        XCTAssertFalse(try AppDatabase.shared.conversationMetadata().first { $0.conversationID == conversationID }?.isArchived ?? true)

        try AppDatabase.shared.deleteConversation(id: conversationID)
    }

    func testConversationFolderPersistsWithoutOverwritingArchiveState() throws {
        let id = UUID().uuidString
        try AppDatabase.shared.save(ConversationRecord(id: id, title: "Folder test", providerID: "provider-test", createdAt: Date().timeIntervalSince1970))
        try AppDatabase.shared.setArchived(true, conversationID: id)
        try AppDatabase.shared.setFolder("Research", conversationID: id)
        var metadata = try XCTUnwrap(AppDatabase.shared.conversationMetadata().first { $0.conversationID == id })
        XCTAssertTrue(metadata.isArchived)
        XCTAssertEqual(metadata.folderName, "Research")
        try AppDatabase.shared.setArchived(false, conversationID: id)
        metadata = try XCTUnwrap(AppDatabase.shared.conversationMetadata().first { $0.conversationID == id })
        XCTAssertFalse(metadata.isArchived)
        XCTAssertEqual(metadata.folderName, "Research")
        XCTAssertTrue(try AppDatabase.shared.folderNames().contains("Research"))
        try AppDatabase.shared.deleteConversation(id: id)
    }

    func testConversationBranchCopiesOnlyHistoryThroughSelectedUserMessage() throws {
        let sourceID = UUID().uuidString
        try AppDatabase.shared.save(ConversationRecord(id: sourceID, title: "Branch source", providerID: "provider-test", createdAt: 10))
        let first = MessageRecord(id: UUID().uuidString, conversationID: sourceID, role: "user", content: "first", createdAt: 1)
        let reply = MessageRecord(id: UUID().uuidString, conversationID: sourceID, role: "assistant", content: "reply", createdAt: 2)
        let second = MessageRecord(id: UUID().uuidString, conversationID: sourceID, role: "user", content: "second", createdAt: 3)
        try [first, reply, second].forEach { try AppDatabase.shared.append($0) }

        let (branch, _) = try AppDatabase.shared.createConversationBranch(from: sourceID, through: second.id)
        let copied = try AppDatabase.shared.messages(for: branch.id)
        XCTAssertEqual(copied.map(\.content), ["first", "reply", "second"])
        XCTAssertTrue(copied.allSatisfy { $0.conversationID == branch.id })
        XCTAssertTrue(copied.allSatisfy { ![first.id, reply.id, second.id].contains($0.id) })
        XCTAssertEqual(try AppDatabase.shared.messages(for: sourceID).count, 3)
        try AppDatabase.shared.deleteConversation(id: branch.id)
        try AppDatabase.shared.deleteConversation(id: sourceID)
    }

    func testFolderRenameAndDeletePreserveConversationAndArchiveState() throws {
        let id = UUID().uuidString
        try AppDatabase.shared.save(ConversationRecord(id: id, title: "Folder lifecycle", providerID: "provider-test", createdAt: 1))
        try AppDatabase.shared.setArchived(true, conversationID: id)
        try AppDatabase.shared.setFolder("Old", conversationID: id)
        try AppDatabase.shared.renameFolder("Old", to: "New")
        var metadata = try XCTUnwrap(AppDatabase.shared.conversationMetadata().first { $0.conversationID == id })
        XCTAssertEqual(metadata.folderName, "New")
        XCTAssertTrue(metadata.isArchived)
        try AppDatabase.shared.deleteFolder("New")
        metadata = try XCTUnwrap(AppDatabase.shared.conversationMetadata().first { $0.conversationID == id })
        XCTAssertNil(metadata.folderName)
        XCTAssertTrue(metadata.isArchived)
        try AppDatabase.shared.deleteConversation(id: id)
    }

    func testStoredImagePayloadBuildsOpenAICompatibleMultimodalContent() throws {
        let payload = StoredChatPayload(format: "rikkars-chat-v1", text: "Describe this", imageJPEGBase64: ["aGVsbG8="])
        let data = try JSONEncoder().encode(payload)
        let decoded = try XCTUnwrap(StoredChatPayload.decode(String(decoding: data, as: UTF8.self)))
        XCTAssertEqual(decoded.text, "Describe this")
        let parts = try XCTUnwrap(decoded.requestContent as? [[String: Any]])
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0]["type"] as? String, "text")
        XCTAssertEqual((parts[1]["image_url"] as? [String: String])?["url"], "data:image/jpeg;base64,aGVsbG8=")
    }

    func testAssistantSettingsPersistAndConversationRetainsAssistantLink() throws {
        let assistant = AssistantRecord(
            id: UUID().uuidString,
            name: "Writing helper",
            providerID: "provider-test",
            systemPrompt: "Answer clearly.",
            temperature: 0.4,
            topP: 0.9,
            contextMessageLimit: 40,
            isArchived: false
        )
        try AppDatabase.shared.save(assistant)
        let stored = try XCTUnwrap(AppDatabase.shared.assistants().first { $0.id == assistant.id })
        XCTAssertEqual(stored.systemPrompt, assistant.systemPrompt)
        XCTAssertEqual(stored.temperature, assistant.temperature)
        XCTAssertEqual(stored.topP, assistant.topP)
        XCTAssertEqual(stored.contextMessageLimit, 40)

        let conversation = ConversationRecord(id: UUID().uuidString, title: "Assistant link", providerID: assistant.providerID, createdAt: Date().timeIntervalSince1970)
        try AppDatabase.shared.save(conversation, assistantID: assistant.id)
        XCTAssertEqual(try AppDatabase.shared.assistantID(forConversation: conversation.id), assistant.id)
        XCTAssertTrue(try AppDatabase.shared.assistantIsInUse(id: assistant.id))
        try AppDatabase.shared.deleteConversation(id: conversation.id)
        XCTAssertFalse(try AppDatabase.shared.assistantIsInUse(id: assistant.id))
        try AppDatabase.shared.deleteAssistant(id: assistant.id)
    }

    func testMarkdownRendererStylesInlineCodeAndLinks() throws {
        let rendered = MarkdownMessageRenderer.render("**bold** and `code` [link](https://example.com)", baseFont: .preferredFont(forTextStyle: .body), textColor: .label)
        XCTAssertTrue(rendered.string.contains("bold"))
        XCTAssertTrue(rendered.string.contains("code"))
        XCTAssertTrue(rendered.string.contains("link"))
        let linkRange = (rendered.string as NSString).range(of: "link")
        XCTAssertEqual(rendered.attribute(.link, at: linkRange.location, effectiveRange: nil) as? URL, URL(string: "https://example.com"))
    }

    func testPerformanceExample() throws {
        // This is an example of a performance test case.
        self.measure {
            // Put the code you want to measure the time of here.
        }
    }

}
