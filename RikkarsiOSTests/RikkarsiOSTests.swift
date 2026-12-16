//
//  RikkarsiOSTests.swift
//  RikkarsiOSTests
//
//  Created by mac on 2026/12/15.
//

import XCTest
import UIKit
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

    @MainActor
    func testProviderCellSeparatesModelAddressAndTags() throws {
        let provider = ProviderRecord(id: UUID().uuidString, name: "Layout test", baseURL: "https://example.invalid/v1", model: "deepseek-v4.1-flash-1214", createdAt: 1)
        try AppDatabase.shared.save(provider)
        let tagsKey = "providerTags.\(provider.id)"
        UserDefaults.standard.set(["内部测试"], forKey: tagsKey)
        defer {
            UserDefaults.standard.removeObject(forKey: tagsKey)
            try? AppDatabase.shared.deleteProvider(id: provider.id)
        }

        let controller = ProviderSettingsViewController()
        controller.loadViewIfNeeded()
        let table = try XCTUnwrap(descendants(of: controller.view).compactMap { $0 as? UITableView }.first)
        let rows = controller.tableView(table, numberOfRowsInSection: 0)
        let configuration = try XCTUnwrap((0..<rows).compactMap { index -> UIListContentConfiguration? in
            let cell = controller.tableView(table, cellForRowAt: IndexPath(row: index, section: 0))
            let content = cell.contentConfiguration as? UIListContentConfiguration
            return content?.text == provider.name ? content : nil
        }.first)

        XCTAssertEqual(configuration.secondaryText, "deepseek-v4.1-flash-1214\nhttps://example.invalid/v1\n🏷 内部测试")
        XCTAssertEqual(configuration.secondaryTextProperties.numberOfLines, 0)
        XCTAssertEqual(configuration.secondaryTextProperties.lineBreakMode, .byCharWrapping)
    }

    @MainActor
    func testChatRequestUsesLatestProviderAndSelectedModelOverCustomBody() throws {
        let initial = ProviderRecord(id: UUID().uuidString, name: "Request test", baseURL: "https://before.example.invalid/v1", model: "old-model", createdAt: 1)
        var latest = initial
        latest.baseURL = "https://after.example.invalid/v1"
        latest.model = "deepseek-v4.1-flash-1214"
        try AppDatabase.shared.save(latest)
        try AppDatabase.shared.save(ProviderRequestConfigurationRecord(providerID: initial.id, headersJSON: #"{"X-Test":"local"}"#, bodyJSON: #"{"model":"unexpected-model","stream":false,"max_tokens":123}"#))
        defer { try? AppDatabase.shared.deleteProvider(id: initial.id) }

        let request = try OpenAICompatibleClient().makeRequest(provider: initial, turns: [ChatTurn(role: "user", content: "hello")])
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(request.url?.absoluteString, "https://after.example.invalid/v1/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Test"), "local")
        XCTAssertEqual(body["model"] as? String, latest.model)
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual(body["max_tokens"] as? Int, 123)
        XCTAssertEqual((body["messages"] as? [[String: Any]])?.first?["content"] as? String, "hello")
    }

    @MainActor
    func testChatSuccessRemovesThinkingAndDoesNotDuplicateReply() async throws {
        try await verifyChatCompletion(mode: "success", expectedRole: "assistant", expectedContent: "本地测试回复")
    }

    @MainActor
    func testChatFinishWorkRemovesThinking() async throws {
        try await verifyChatCompletion(mode: "finish", expectedRole: "tool", expectedContent: "Task completed.")
    }

    @MainActor
    func testChatCancellationRemovesThinking() async throws {
        try await verifyChatCompletion(mode: "waiting", cancel: true)
    }

    @MainActor
    func testChatCancellationKeepsPartialReplyAndRemovesThinking() async throws {
        try await verifyChatCompletion(mode: "partial", cancel: true, expectedRole: "assistant", expectedContent: "部分回复\n\n（已停止生成）")
    }

    @MainActor
    private func verifyChatCompletion(mode: String, cancel: Bool = false, expectedRole: String? = nil, expectedContent: String? = nil) async throws {
        let provider = ProviderRecord(id: UUID().uuidString, name: "Local mock", baseURL: "https://chat-test.invalid/\(mode)/v1", model: "mock-model", createdAt: 1)
        let conversation = ConversationRecord(id: UUID().uuidString, title: "Local chat test", providerID: provider.id, createdAt: 1)
        try AppDatabase.shared.save(provider)
        try AppDatabase.shared.save(conversation)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ChatStubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer {
            session.invalidateAndCancel()
            try? AppDatabase.shared.deleteConversation(id: conversation.id)
            try? AppDatabase.shared.deleteProvider(id: provider.id)
        }
        let controller = ChatViewController(conversation: conversation, provider: provider, client: OpenAICompatibleClient(session: session))
        controller.loadViewIfNeeded()
        let composer = try XCTUnwrap(descendants(of: controller.view).compactMap { $0 as? UITextView }.first { $0.accessibilityIdentifier == "chat.composer" })
        let send = try XCTUnwrap(descendants(of: controller.view).compactMap { $0 as? UIButton }.first { $0.accessibilityIdentifier == "chat.send" })
        composer.text = "本地测试"
        controller.textViewDidChange(composer)
        send.sendActions(for: .touchUpInside)
        XCTAssertEqual(send.accessibilityLabel, "停止生成")
        XCTAssertTrue(descendants(of: controller.view).contains { $0.accessibilityLabel == "正在思考" })

        if cancel {
            // Allow the mock stream to open before exercising the stop action.
            if mode == "partial" {
                try await waitUntil { descendants(of: controller.view).compactMap { $0 as? UITextView }.contains { $0.text.contains("部分回复") } }
            } else {
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            send.sendActions(for: .touchUpInside)
        }
        try await waitUntil { send.accessibilityLabel == "发送" }
        XCTAssertFalse(descendants(of: controller.view).contains { $0.accessibilityLabel == "正在思考" })
        let saved = try AppDatabase.shared.messages(for: conversation.id)
        XCTAssertEqual(saved.filter { $0.role == "user" }.count, 1)
        if let expectedRole, let expectedContent {
            let replies = saved.filter { $0.role == expectedRole }
            XCTAssertEqual(replies.count, 1)
            let reply = try XCTUnwrap(replies.first)
            XCTAssertEqual(StoredToolResultPayload.decode(reply.content)?.result ?? reply.content, expectedContent)
        } else {
            XCTAssertEqual(saved.count, 1)
        }
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("Timed out waiting for local chat state")
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    @MainActor
    private func descendants(of view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap { descendants(of: $0) }
    }

    func testPerformanceExample() throws {
        // This is an example of a performance test case.
        self.measure {
            // Put the code you want to measure the time of here.
        }
    }

}

/// Intercepts only these tests' reserved host. No API credentials or network calls are used.
private final class ChatStubURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "chat-test.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if url.path.contains("/waiting/") { return }
        let delta: [String: Any]
        if url.path.contains("/finish/") {
            delta = ["tool_calls": [["index": 0, "id": "test-finish", "type": "function", "function": ["name": "finish_work", "arguments": "{}"]]]]
        } else {
            delta = ["content": url.path.contains("/partial/") ? "部分回复" : "本地测试回复"]
        }
        let payload = try! JSONSerialization.data(withJSONObject: ["choices": [["delta": delta]]])
        client?.urlProtocol(self, didLoad: Data("data: \(String(decoding: payload, as: UTF8.self))\n\n".utf8))
        if url.path.contains("/partial/") { return }
        client?.urlProtocol(self, didLoad: Data("data: [DONE]\n\n".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
