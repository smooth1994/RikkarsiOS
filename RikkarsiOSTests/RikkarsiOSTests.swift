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
    @MainActor func testProviderEditorKeepsCollapsedConfiguration() throws {
        let provider = ProviderRecord(id: UUID().uuidString, name: "原配置", baseURL: "https://example.com/v1", model: "demo", createdAt: 1, apiType: "openAI")
        let config = ProviderRequestConfigurationRecord(providerID: provider.id, headersJSON: #"{"X-Project":"sample"}"#, bodyJSON: #"{"extra":{"enabled":true}}"#)
        let editor = ProviderEditorViewController(provider: provider, apiKey: "", requestConfiguration: config)
        editor.loadViewIfNeeded()
        editor.view.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
        editor.view.layoutIfNeeded()
        func lookup(_ view: UIView, _ id: String) -> UIView? {
            if view.accessibilityIdentifier == id { return view }
            for child in view.subviews { if let match = lookup(child, id) { return match } }
            return nil
        }
        let advanced = try XCTUnwrap(lookup(editor.view, "provider.advanced") as? UIButton)
        let group = try XCTUnwrap(lookup(editor.view, "provider.body")?.superview)
        XCTAssertTrue(group.isHidden)
        advanced.sendActions(for: .touchUpInside)
        XCTAssertFalse(group.isHidden)
        advanced.sendActions(for: .touchUpInside)
        var saved = false
        editor.onSave = { record, _, headers, body, _ in
            XCTAssertEqual(record.id, provider.id)
            XCTAssertEqual(record.baseURL, provider.baseURL)
            XCTAssertEqual(try? JSONDecoder().decode([String:String].self, from: Data(headers.utf8)), ["X-Project":"sample"])
            XCTAssertEqual(body, config.bodyJSON)
            saved = true
        }
        let button = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
        _ = editor.perform(try XCTUnwrap(button.action), with: button)
        XCTAssertTrue(saved)
    }

    @MainActor func testMovieInput() throws {
        let turn = ChatTurn(role: "user", content: [["text":"分析视频"], ["inlineData":["data":"unused"]]] as [JSONObject])
        let body = OpenAICompatibleClient.movieBody(model:"gpt-6.3-astra", turns:[turn, turn], fileID:"file-test")
        let input = try XCTUnwrap(body["input"] as? [JSONObject])
        XCTAssertEqual(input.first?["content"] as? String, "分析视频")
        let parts = try XCTUnwrap(input.last?["content"] as? [JSONObject])
        XCTAssertEqual(parts.first?["file_id"] as? String, "file-test")
        XCTAssertEqual(parts.first?["type"] as? String, "input_video_reference")
        XCTAssertEqual((body["tools"] as? [JSONObject])?.first?["type"] as? String, "video_read")
        XCTAssertTrue(JSONSerialization.isValidJSONObject(body))
    }

    @MainActor func testVideoLinks() {
        let urls = ChatViewController.videoLinks("https://example.org/video.MP4?t=1 https://example.org/page http://example.org/movie.mov")
        XCTAssertEqual(urls.map(\.absoluteString), ["https://example.org/video.MP4?t=1"])
    }

    @MainActor func testPresetRequests() throws {
        XCTAssertEqual(Set(ProviderPreset.options.map(\.root)).count, 12)
        for preset in ProviderPreset.options {
            let request = try ProviderCheck.request(api: preset.api, root: preset.root, key: "", headers: ["X-Project": "demo"], model: "example", extra: ["custom": 7])
            XCTAssertEqual(request.url?.scheme, "https")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Project"), "demo")
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? JSONObject)
            XCTAssertEqual(body["custom"] as? Int, 7)
            if preset.api == .google { XCTAssertTrue(request.url!.path.hasSuffix(":generateContent")) }
            else { XCTAssertEqual(body["stream"] as? Bool, false); XCTAssertEqual(body["model"] as? String, "example") }
        }
    }

    @MainActor func testExtraHeaders() throws {
        XCTAssertEqual(try ProviderCheck.headers([("", ""), (" X-Project ", "abc")]), ["X-Project": "abc"])
        XCTAssertThrowsError(try ProviderCheck.headers([("X-ID", "1"), ("x-id", "2")]))
        XCTAssertThrowsError(try ProviderCheck.headers([("X-ID", "a\nb")]))
    }

    @MainActor func testConnectionResponseChecks() throws {
        for (api, json) in [(ProviderProtocol.openAI, #"{"choices":[{"message":{"content":"OK"}}]}"#), (.claude, #"{"content":[{"type":"text","text":"OK"}]}"#), (.google, #"{"candidates":[{"content":{"parts":[{"text":"OK"}]}}]}"#)] {
            XCTAssertNoThrow(try ProviderCheck.validate(Data(json.utf8), status: 200, api: api, catalog: false))
            XCTAssertThrowsError(try ProviderCheck.validate(Data(json.utf8), status: 401, api: api, catalog: false))
            XCTAssertThrowsError(try ProviderCheck.validate(Data("{}".utf8), status: 200, api: api, catalog: false))
        }
    }


    @MainActor
    func testPromptTokensPreserveLiteralValuesAndUnicode() {
        let template = "𠮷{{ role }}{{message}} {{ unknown }} {{ message }}"
        let output = PromptPattern.field.replacingTokens(in: template, group: 1) {
            $0 == "role" ? "用户" : #"$1\{role}"#
        }
        XCTAssertEqual(output, #"𠮷用户$1\{role} {{ unknown }} $1\{role}"#)
        XCTAssertEqual(PromptPattern.variable.replacingTokens(in: "{user}{{USER}}") { _ in "甲" }, "甲甲")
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
        let history = try AppDatabase.shared.memoryRevisions(documentID)
        XCTAssertEqual(history.map(\.revision),[4,3,2,1])
        XCTAssertEqual(history.last?.payloadJSON,first.payloadJSON)
        try AppDatabase.shared.deleteMemoryTableTemplate(id: templateID)
        XCTAssertTrue(try AppDatabase.shared.memoryRevisions(documentID).isEmpty)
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

    @MainActor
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
        let list = MarkdownMessageRenderer.render("# Title\n\nOne\n\n- two\n- three",baseFont:.systemFont(ofSize:16),textColor:.label)
        XCTAssertEqual(list.string,"Title\nOne\n• two\n• three")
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

    @MainActor
    func testCompressionPolicyThresholdAndFailureCooldown() {
        var assistant = AssistantRecord(id:"s",name:"a",providerID:"p",systemPrompt:"",temperature:nil,topP:nil,contextMessageLimit:0,isArchived:false,autoCompress:true,compressionThreshold:8000,compressionKeep:2)
        var policy = CompressionPolicy()
        XCTAssertFalse(policy.shouldRun(assistant,estimate:7999,count:20,fingerprint:"old"))
        XCTAssertTrue(policy.shouldRun(assistant,estimate:8000,count:21,fingerprint:"one"))
        XCTAssertFalse(policy.shouldRun(assistant,estimate:8000,count:21,fingerprint:"one"))
        policy.failed(count:21)
        XCTAssertFalse(policy.shouldRun(assistant,estimate:8000,count:24,fingerprint:"two"))
        XCTAssertTrue(policy.shouldRun(assistant,estimate:8000,count:25,fingerprint:"three"))
        XCTAssertFalse(policy.shouldRun(assistant,estimate:6000,count:30,fingerprint:"four"))
        XCTAssertTrue(policy.armed)
        assistant.autoCompress = false
        XCTAssertFalse(policy.shouldRun(assistant,estimate:12000,count:31,fingerprint:"five"))
    }

    @MainActor
    func testCompressionKeepsUserPromptAndUsesSummary() async throws {
        let db = AppDatabase.shared
        let p = ProviderRecord(id:UUID().uuidString,name:"local",baseURL:"https://chat-test.invalid/success/v1",model:"demo",createdAt:1)
        let a = AssistantRecord(id:UUID().uuidString,name:"demo",providerID:p.id,systemPrompt:"",temperature:nil,topP:nil,contextMessageLimit:0,isArchived:false,autoCompress:true,compressionThreshold:100,compressionKeep:1,compressionTarget:40)
        let thread = ConversationRecord(id:UUID().uuidString,title:"demo",providerID:p.id,createdAt:1)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ChatStubURLProtocol.self]
        let session = URLSession(configuration:config)
        let override = ModelPurpose.compression.provider
        defer {
            session.invalidateAndCancel()
            ModelPurpose.compression.provider = override
            try? db.deleteConversation(id:thread.id)
            try? db.deleteProvider(id:p.id)
        }
        try db.save(p)
        try db.save(thread)
        ModelPurpose.compression.provider = p
        let chat = ChatViewController(conversation:thread,provider:p,assistant:a,client:OpenAICompatibleClient(session:session))
        chat.loadViewIfNeeded()
        chat.cachedMessages = [
            MessageRecord(id:"x",conversationID:thread.id,role:"user",content:String(repeating:"第一条消息",count:50),createdAt:2),
            MessageRecord(id:"y",conversationID:thread.id,role:"assistant",content:"回答",createdAt:3),
            MessageRecord(id:"z",conversationID:thread.id,role:"user",content:"接下来的问题",createdAt:4)
        ]
        let summary = try await chat.compressAutomatically(previous:nil,context:"")
        XCTAssertEqual(summary?.coveredThrough,3)
        XCTAssertEqual(summary?.summary,"本地测试回复")
        XCTAssertEqual(chat.visibleTurns(chat.cachedMessages,summary:summary).compactMap { $0.content as? String },["接下来的问题"])
        XCTAssertFalse(chat.isCompressingContext)
    }

    @MainActor
    func testMessageTemplateKeepsToolAndSystemMessagesUntouched() throws {
        let p = ProviderRecord(id:"p",name:"test",baseURL:"https://mock.invalid/v1",model:"selected",createdAt:1)
        let a = AssistantRecord(id:"a",name:"writer",providerID:p.id,systemPrompt:"",temperature:nil,topP:nil,contextMessageLimit:0,isArchived:false,messageTemplate:"[{{ role }}] {{ message }} {{model_id}}")
        let vars = PromptVariables(provider:p,assistant:a)
        let user = MessageRecord(id:"x",conversationID:"c",role:"user",content:"hello",createdAt:2)
        XCTAssertEqual(vars.apply(to:OpenAICompatibleClient.storedTurn(user)).content as? String,"[user] hello selected")
        XCTAssertEqual(vars.apply(to:ChatTurn(role:"system",content:"rule")).content as? String,"rule")
        XCTAssertEqual(vars.apply(to:ChatTurn(role:"tool",content:"result",sentAt:2)).content as? String,"result")
    }

    @MainActor
    func testAndroidZipImportFromRoomSnapshot() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource:"AndroidSample",withExtension:"zip"))
        let backup = try AndroidImport.decode(Data(contentsOf:url))
        XCTAssertEqual(backup.providers.count,1)
        XCTAssertEqual(backup.providers.first?.baseURL,"https://demo.invalid/v1")
        XCTAssertFalse(String(decoding:try JSONEncoder().encode(backup),as:UTF8.self).contains("omitted"))
        let a = try XCTUnwrap(backup.assistants.first)
        XCTAssertEqual(a.streamOutput,false)
        XCTAssertEqual(a.preferredModel,"demo-chat")
        XCTAssertEqual(backup.memories.first?.scopeID,a.id)
        let thread = try XCTUnwrap(backup.threads.first)
        XCTAssertEqual(thread.assistantID,a.id)
        XCTAssertEqual(thread.metadata?.folderName,"收藏夹")
        XCTAssertEqual(thread.tags,["测试"])
        XCTAssertEqual(thread.pinned,true)
        XCTAssertEqual(thread.messages.map(\.content),["请改写","第二版"])
        let last = try XCTUnwrap(thread.messages.last)
        var info = try XCTUnwrap(thread.info[last.id])
        XCTAssertTrue(info.favorite)
        XCTAssertEqual(info.reasoning,"推理")
        XCTAssertEqual(info.tokens,41)
        XCTAssertEqual(info.translation,"second")
        XCTAssertEqual(info.selectVersion(offset:-1),"第一版")
        XCTAssertNil(info.tokens)
    }

    @MainActor
    func testAndroidZipRejectsTruncatedAndDamagedEntries() throws {
        let url = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"AndroidSample",withExtension:"zip"))
        var data = try Data(contentsOf:url)
        for count in [0,12,24,data.count-10] {
            XCTAssertThrowsError(try AndroidImport.decode(Data(data.prefix(count))))
        }
        let central = try XCTUnwrap(data.range(of:Data([0x50,0x4b,0x01,0x02])))
        data[central.lowerBound+16] ^= 1
        XCTAssertThrowsError(try AndroidImport.decode(data))
    }

    @MainActor
    func testAndroidProviderCodeExchange() throws {
        let provider = ProviderRecord(id:UUID().uuidString,name:"local",baseURL:"https://mock.invalid/v1?extra=test",model:"primary",createdAt:0,apiType:"claude")
        var transfer = ProviderTransferItem(provider)
        transfer.tags = ["内部"]
        transfer.models = ["primary","alternate"]
        let code = try transfer.androidCode()
        XCTAssertTrue(code.hasPrefix("ai-provider:v1:"))
        let imported = try XCTUnwrap(ProviderTransferDocument.decode(Data(code.utf8)).providers.first)
        XCTAssertEqual(imported.provider.api,.claude)
        XCTAssertEqual(imported.provider.baseURL,"https://mock.invalid/v1")
        XCTAssertEqual(imported.tags,["内部"])
        XCTAssertEqual(imported.models,["primary","alternate"])
        XCTAssertNotEqual(imported.provider.id,provider.id)
    }

    @MainActor
    func testGalleryMetadataFavoriteAndTrash() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        var library = try StudioLibrary(root:root)
        let data = try XCTUnwrap(UIImage(systemName:"photo")?.pngData())
        _ = try library.add(data,prompt:"春天",model:"image")
        let item = try XCTUnwrap(library.entries.first)
        try library.update(item) { $0.favorite = true; $0.deleted = true }
        var loaded = try StudioLibrary(root:root)
        XCTAssertEqual(loaded.entries.first?.prompt,"春天")
        XCTAssertTrue(loaded.entries.first?.favorite == true)
        XCTAssertTrue(loaded.entries.first?.deleted == true)
        try loaded.update(item) { $0.deleted = false }
        try loaded.clearTrash()
        XCTAssertEqual(loaded.entries.count,1)
        try loaded.update(item) { $0.deleted = true }
        try loaded.clearTrash()
        XCTAssertTrue(try StudioLibrary(root:root).entries.isEmpty)
    }

    @MainActor
    func testInlineMediaOnlyReachesGoogle() throws {
        let item = InlineMedia(name:"sample.mp4",mime:"video/mp4",data:Data([1,2,3]))
        let stored = StoredChatPayload(format:"rikkars-chat-v1",text:"test",imageJPEGBase64:[],media:[item])
        let copy = try JSONDecoder().decode(StoredChatPayload.self,from:JSONEncoder().encode(stored))
        XCTAssertTrue(copy.displayText.contains("sample.mp4"))
        let turns = [ChatTurn(role:"user",content:copy.requestContent)]
        var record = ProviderRecord(id:"test",name:"test",baseURL:"https://sample.invalid/v1",model:"mock",createdAt:0)
        for api in ProviderProtocol.allCases {
            record.apiType = api.rawValue
            let body = try OpenAICompatibleClient().requestBody(provider:record,turns:turns)
            let json = try JSONSerialization.data(withJSONObject:body)
            XCTAssertEqual(String(decoding:json,as:UTF8.self).contains("inlineData"),api == .google)
        }
    }

    @MainActor
    func testAssistantScopeAndCustomParameters() async throws {
        let db = AppDatabase.shared
        let p = ProviderRecord(id:UUID().uuidString,name:"test",baseURL:"https://mock.invalid/v1",model:"base",createdAt:1)
        let assistant = AssistantRecord(id:UUID().uuidString,name:"example",providerID:p.id,systemPrompt:"",temperature:nil,topP:nil,contextMessageLimit:0,isArchived:false,disabledTools:"skills,agents,calendar,memory,mcp,files")
        try db.save(p)
        try db.save(assistant)
        defer { try? db.deleteAssistant(id:assistant.id); try? db.deleteProvider(id:p.id) }
        try db.save(ProviderRequestConfigurationRecord(providerID:assistant.requestKey,headersJSON:#"{"X-Test":"assistant"}"#,bodyJSON:#"{"model":"ignored","max_tokens":432}"#))
        let request = try OpenAICompatibleClient().makeRequest(provider:p,turns:[],assistant:assistant)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with:XCTUnwrap(request.httpBody)) as? JSONObject)
        XCTAssertEqual(payload["model"] as? String,"base")
        XCTAssertEqual(payload["max_tokens"] as? Int,432)
        XCTAssertEqual(request.value(forHTTPHeaderField:"X-Test"),"assistant")
        let tools = await AgentRuntime.buildToolset(assistantID:assistant.id)
        XCTAssertTrue(tools.context.isEmpty)
        XCTAssertEqual(tools.tools.map(\.name),["get_time_info","finish_work"])
    }

    @MainActor
    func testLocalFormulaAndDiagramRender() async throws {
        let fence = String(repeating:"\u{60}",count:3)
        let source = "$$x^2$$\n\n\(fence)mermaid\ngraph LR\n A --> B\n\(fence)"
        let fallback = UITextView()
        fallback.text = source
        let reply = RichReply(source, fontSize:16, fallback:fallback)
        reply.frame = CGRect(x:0,y:0,width:340,height:420)
        reply.layoutIfNeeded()
        try await waitUntil { reply.renderedCount != nil }
        XCTAssertEqual(reply.renderedCount,2)
    }

    @MainActor
    func testSelectedModelsAndAPITypeSurviveStorage() throws {
        let db = AppDatabase.shared
        let p = ProviderRecord(id:UUID().uuidString,name:"test",baseURL:"https://mock.invalid/v1",model:"base",createdAt:1,apiType:"google")
        let record = ConversationRecord(id:UUID().uuidString,title:"标题",providerID:p.id,createdAt:1,selectedModel:"thread-only")
        let assistant = AssistantRecord(id:UUID().uuidString,name:"a",providerID:p.id,systemPrompt:"test",temperature:nil,topP:nil,contextMessageLimit:0,isArchived:false,preferredModel:"assistant",disabledTools:"files,calendar")
        defer { try? db.deleteConversation(id:record.id); try? db.deleteProvider(id:p.id); try? db.deleteAssistant(id:assistant.id) }
        try db.save(p)
        try db.save(assistant)
        try db.save(record,assistantID:assistant.id)
        let saved = try XCTUnwrap(db.conversations().first { $0.id == record.id })
        let chat = ChatViewController(conversation:saved,provider:p,assistant:assistant)
        XCTAssertEqual(chat.provider.model,"thread-only")
        XCTAssertEqual(try db.provider(id:p.id)?.model,"base")
        XCTAssertEqual(try db.provider(id:p.id)?.api,.google)
        XCTAssertEqual(try db.assistants().first { $0.id == assistant.id }?.blocked,Set(["files","calendar"]))
        XCTAssertEqual(ChatPreferences.currentProvider(for:assistant)?.model,"assistant")
    }

    @MainActor
    func testMessageMetadataAndSummaryInvalidation() throws {
        let db = AppDatabase.shared
        let id = UUID().uuidString
        defer { try? db.deleteConversation(id:id) }
        let message = MessageRecord(id:UUID().uuidString,conversationID:id,role:"user",content:"hello",createdAt:2)
        let thread = ConversationRecord(id:id,title:"test",providerID:"p",createdAt:1,selectedModel:"model")
        try db.save(thread,appending:message)
        try db.save(ConversationSummaryRecord(conversationID:id,summary:"summary",coveredThrough:2,updatedAt:3))
        var info = MessageInfo(model:"A",tokens:42,favorite:true,translation:"译文")
        try db.storeMessage(message,info:info,replace:true)
        XCTAssertEqual(try db.conversationSummary(id:id)?.summary,"summary")
        info.hidden = true
        try db.storeMessage(message,info:info,replace:true)
        XCTAssertNil(try db.conversationSummary(id:id))
        UserDefaults.standard.set("prompt",forKey:"chat.prompt." + id)
        UserDefaults.standard.set(["标签"],forKey:"tags." + id)
        let (branch,_) = try db.createConversationBranch(from:id,through:message.id)
        let copy = try XCTUnwrap(db.messages(for:branch.id).first)
        XCTAssertEqual(try db.messageInfo(for:branch.id)[copy.id]?.hidden,true)
        XCTAssertEqual(branch.selectedModel,"model")
        XCTAssertEqual(ChatPreferences.strings("tags." + branch.id),["标签"])
        XCTAssertEqual(UserDefaults.standard.string(forKey:"chat.prompt." + branch.id),"prompt")
        try db.deleteConversation(id:branch.id)
        XCTAssertNil(UserDefaults.standard.object(forKey:"chat.prompt." + branch.id))
        XCTAssertTrue(try db.messageInfo(for:branch.id).isEmpty)
    }

    @MainActor
    func testVersionChangeRestoresMetadata() throws {
        var info = MessageInfo(model:"first",reasoning:"one",tokens:2,alternatives:["A","B"],translation:"甲")
        info.snapshot()
        info.selectedIndex = 1
        info.model = "second"
        info.reasoning = "two"
        info.tokens = 9
        info.translation = nil
        var saved = try JSONDecoder().decode(MessageInfo.self,from:JSONEncoder().encode(info))
        XCTAssertEqual(saved.selectVersion(offset:-1),"A")
        XCTAssertEqual(saved.model,"first")
        XCTAssertEqual(saved.translation,"甲")
        XCTAssertEqual(saved.tokens,2)
        XCTAssertEqual(saved.selectVersion(offset:1),"B")
        XCTAssertEqual(saved.reasoning,"two")
        XCTAssertNil(saved.translation)
    }

    @MainActor
    func testCorruptBackupRollsBackAndExistingDataIsPreserved() throws {
        let db = AppDatabase.shared
        let id = UUID().uuidString
        let p = ProviderRecord(id:UUID().uuidString,name:"name",baseURL:"https://mock.invalid/v1",model:"model",createdAt:1)
        let thread = ConversationRecord(id:id,title:"title",providerID:p.id,createdAt:2)
        defer { try? db.deleteConversation(id:id); try? db.deleteProvider(id:p.id) }
        func make(_ threadID:String) -> ChatBackup {
            let message = MessageRecord(id:UUID().uuidString,conversationID:threadID,role:"user",content:"test",createdAt:3)
            return ChatBackup(format:"rikkars-ios-1",providers:[p],assistants:[],threads:[ChatBackup.Thread(conversation:thread,assistantID:nil,metadata:nil,messages:[message],info:[:],tags:[],prompt:nil)],skills:[],memories:[])
        }
        XCTAssertThrowsError(try db.restore(make("unrelated")))
        XCTAssertNil(try db.provider(id:p.id))
        var original = p
        original.name = "keep"
        try db.save(original)
        XCTAssertEqual(try db.restore(make(id)),1)
        XCTAssertEqual(try db.restore(make(id)),0)
        XCTAssertEqual(try db.messages(for:id).count,1)
        XCTAssertEqual(try db.provider(id:p.id)?.name,"keep")
    }

    @MainActor
    func testClaudeAndGoogleMultimodalRequests() throws {
        let base = "https://mock.invalid/v1"
        let image = StoredChatPayload(format:"rikkars-chat-v1",text:"describe",imageJPEGBase64:["YWJj"])
        let call = OpenAIToolCall(id:"abc",function:.init(name:"lookup",arguments:"{}"),thoughtSignature:"signature")
        let turns = [ChatTurn(role:"system",content:"rule"), ChatTurn(role:"user",content:image.requestContent),
                     ChatTurn(role:"assistant",content:"",toolCalls:[call]),ChatTurn(role:"tool",content:"ok",name:"lookup",toolCallID:"abc")]
        for api in [ProviderProtocol.claude,.google] {
            let endpoint = try api.endpoint(base,model:"sample")
            let google = api == .google
            XCTAssertEqual(endpoint.absoluteString,base + (google ? "/models/sample:streamGenerateContent?alt=sse":"/messages"))
            let body = try api.body(model:"sample",turns:turns,assistant:nil,tools:[],reasoning:nil,search:false,custom:["model":"ignored"])
            XCTAssertTrue(JSONSerialization.isValidJSONObject(body))
            let list = try XCTUnwrap(body[google ? "contents":"messages"] as? [JSONObject])
            XCTAssertEqual(list.count,3)
            let key = google ? "parts":"content"
            let parts = try XCTUnwrap(list[0][key] as? [JSONObject])
            XCTAssertEqual(parts.count,2)
            XCTAssertEqual((parts[1][google ? "inlineData":"source"] as? JSONObject)?["data"] as? String,"YWJj")
            let tool = try XCTUnwrap((list[1][key] as? [JSONObject])?.first)
            if google {
                XCTAssertEqual(tool["thoughtSignature"] as? String,"signature")
                XCTAssertNil(body["model"])
            } else {
                XCTAssertEqual(tool["type"] as? String,"tool_use")
                XCTAssertEqual(body["system"] as? String,"rule")
                XCTAssertEqual(body["model"] as? String,"sample")
            }
        }
        XCTAssertEqual(ProviderProtocol.google.models(["models":[["name":"models/abc"]]]),["abc"])
    }

    @MainActor
    func testNativeProviderStreamsAndToolFragments() throws {
        var claude = CompletionStream(.claude)
        let events: [JSONObject] = [
            ["type":"message_start","message":["model":"model-a","usage":["input_tokens":10]]],
            ["type":"content_block_delta","delta":["thinking":"reason"]],
            ["type":"content_block_delta","delta":["text":"hello"]],
            ["type":"content_block_start","index":1,"content_block":["type":"tool_use","id":"x","name":"lookup"]],
            ["type":"content_block_delta","index":1,"delta":["partial_json":"{\"x\":"]],
            ["type":"content_block_delta","index":1,"delta":["partial_json":"1}"]],
            ["type":"message_delta","usage":["output_tokens":4]]
        ]
        var text = ""
        var thought = ""
        for event in events { try claude.receive(event,onReasoning:{thought += $0}) {text += $0} }
        let result = try claude.finish()
        XCTAssertEqual(result.text,text)
        XCTAssertEqual(thought,"reason")
        XCTAssertEqual(result.toolCalls.first?.function.arguments,"{\"x\":1}")
        XCTAssertEqual(result.tokens,14)
        XCTAssertEqual(result.model,"model-a")
        var google = CompletionStream(.google)
        let parts: [JSONObject] = [["thought":true,"text":"think"],["text":"答复"],["functionCall":["name":"lookup","args":["id":3]],"thoughtSignature":"sig"]]
        try google.receive(["modelVersion":"model-b","usageMetadata":["totalTokenCount":20],"candidates":[["content":["parts":parts]]]],onReasoning:nil) { _ in }
        let gemini = try google.finish()
        XCTAssertEqual(gemini.text,"答复")
        XCTAssertEqual(gemini.reasoning,"think")
        XCTAssertEqual(gemini.tokens,20)
        XCTAssertEqual(gemini.toolCalls.first?.thoughtSignature,"sig")
        var open = CompletionStream(.openAI)
        try open.receive(["choices":[["delta":["reasoning_content":"过程","content":"回答"]]],"model":"m"],onReasoning:nil) { _ in }
        try open.receive(["usage":["total_tokens":7]],onReasoning:nil) { _ in }
        let output = try open.finish()
        XCTAssertEqual(output.model,"m")
        XCTAssertEqual(output.reasoning,"过程")
        XCTAssertEqual(output.text,"回答")
        XCTAssertEqual(output.tokens,7)
    }

    @MainActor
    func testQueuedTurnsDoNotReplaceDraft() async throws {
        let db = AppDatabase.shared
        let p = ProviderRecord(id:UUID().uuidString,name:"mock",baseURL:"https://chat-test.invalid/success/v1",model:"mock",createdAt:1)
        let thread = ConversationRecord(id:UUID().uuidString,title:"test",providerID:p.id,createdAt:2)
        try db.save(p)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ChatStubURLProtocol.self]
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel();try? db.deleteConversation(id:thread.id);try? db.deleteProvider(id:p.id) }
        let chat = ChatViewController(conversation:thread,provider:p,client:OpenAICompatibleClient(session:session))
        chat.loadViewIfNeeded()
        chat.inputViewBox.text = "first"
        chat.send()
        chat.inputViewBox.text = "second"
        chat.enqueue()
        chat.inputViewBox.text = "third"
        chat.enqueue()
        chat.inputViewBox.text = "draft"
        try await waitUntil { chat.queue.isEmpty && !chat.busy }
        let saved = try db.messages(for:thread.id)
        XCTAssertEqual(saved.filter { $0.role == "user" }.map(\.content),["first","second","third"])
        XCTAssertEqual(saved.filter { $0.role == "assistant" }.count,3)
        XCTAssertEqual(chat.inputViewBox.text,"draft")
    }

    @MainActor
    func testHiddenMessagesExcludedAndContextLimitKeepsToolPair() throws {
        let p = ProviderRecord(id:"p",name:"test",baseURL:"https://mock.invalid/v1",model:"m",createdAt:1)
        let thread = ConversationRecord(id:UUID().uuidString,title:"test",providerID:p.id,createdAt:1)
        let chat = ChatViewController(conversation:thread,provider:p)
        chat.infoByID["private"] = MessageInfo(hidden:true)
        let messages = ["first","private","last"].enumerated().map { i,content in MessageRecord(id:content,conversationID:thread.id,role:"user",content:content,createdAt:Double(i)) }
        XCTAssertEqual(chat.visibleTurns(messages,summary:nil).compactMap { $0.content as? String },["first","last"])
        let assistant = AssistantRecord(id:"a",name:"a",providerID:p.id,systemPrompt:"rule",temperature:nil,topP:nil,contextMessageLimit:1,isArchived:false)
        let call = OpenAIToolCall(id:"call",function:.init(name:"lookup",arguments:"{}"))
        let body = try chat.client.requestBody(provider:p,turns:[ChatTurn(role:"user",content:"older"),ChatTurn(role:"assistant",content:"",toolCalls:[call]),ChatTurn(role:"tool",content:"result",toolCallID:"call")],assistant:assistant)
        XCTAssertEqual((body["messages"] as? [JSONObject])?.compactMap { $0["role"] as? String },["system","assistant","tool"])
    }

    @MainActor
    func testAssistantTagAndStreamSettingsPersist() throws {
        let db = AppDatabase.shared
        let a = AssistantRecord(id:UUID().uuidString,name:"writer",providerID:"",systemPrompt:"",temperature:nil,topP:nil,contextMessageLimit:0,isArchived:false,streamOutput:false,maxTokens:732,tagNames:"写作, 工作，写作")
        defer { try? db.deleteAssistant(id:a.id) }
        try db.save(a)
        let stored = try XCTUnwrap(db.assistants().first { $0.id == a.id })
        XCTAssertEqual(stored.tags,["写作","工作"])
        XCTAssertEqual(stored.streamOutput,false)
        XCTAssertEqual(stored.maxTokens,732)
    }

    @MainActor
    func testNonStreamingRepliesAndPromptVariables() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ChatStubURLProtocol.self]
        let session = URLSession(configuration:configuration)
        defer { session.invalidateAndCancel() }
        let client = OpenAICompatibleClient(session:session)
        for api in ProviderProtocol.allCases {
            let p = ProviderRecord(id:UUID().uuidString,name:"stub",baseURL:"https://chat-test.invalid/json/v1",model:"default",createdAt:1,apiType:api.rawValue)
            let assistant = AssistantRecord(id:UUID().uuidString,name:"助手",providerID:p.id,systemPrompt:"{{char}} {MODEL_ID}",temperature:nil,topP:nil,contextMessageLimit:0,isArchived:false,streamOutput:false,maxTokens:300)
            let turns = [ChatTurn(role:"user",content:"{{model_name}} {other}")]
            let req = try client.makeRequest(provider:p,turns:turns,assistant:assistant,selectedModel:"chosen")
            XCTAssertEqual(req.value(forHTTPHeaderField:"Accept"),"application/json")
            let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(req.httpBody)) as? JSONObject)
            let raw = String(decoding:try XCTUnwrap(req.httpBody),as:UTF8.self)
            XCTAssertTrue(raw.contains("助手 chosen"))
            XCTAssertTrue(raw.contains("chosen {other}"))
            if api == .google {
                XCTAssertEqual(req.url?.path,"/json/v1/models/chosen:generateContent")
                XCTAssertNil(req.url?.query)
                XCTAssertEqual((body["generationConfig"] as? JSONObject)?["maxOutputTokens"] as? Int,300)
            } else {
                XCTAssertEqual(body["stream"] as? Bool,false)
                XCTAssertEqual(body["max_tokens"] as? Int,300)
            }
            var text = ""
            let reply = try await client.stream(provider:p,turns:turns,assistant:assistant,selectedModel:"chosen") { text += $0 }
            XCTAssertEqual(text,"答复")
            XCTAssertEqual(reply.text,text)
            XCTAssertEqual(reply.tokens,15)
        }
    }

    @MainActor
    func testSignedClaudeThinkingSurvivesToolCallStorage() throws {
        var parser = CompletionStream(.claude)
        let events:[JSONObject] = [
            ["type":"content_block_start","index":0,"content_block":["type":"thinking","thinking":""]],
            ["type":"content_block_delta","index":0,"delta":["thinking":"分析"]],
            ["type":"content_block_delta","index":0,"delta":["signature":"abc"]],
            ["type":"content_block_start","index":1,"content_block":["type":"tool_use","name":"test","id":"tool-1"]]
        ]
        for event in events { try parser.receive(event,onReasoning:nil) { _ in } }
        let result = try parser.finish()
        let payload = StoredAgentToolCallsPayload(format:"rikkars-tool-calls-v1",text:result.text,toolCalls:result.toolCalls,signedThinking:result.signedThinking)
        let message = MessageRecord(id:"m",conversationID:"c",role:"assistant",content:String(decoding:try JSONEncoder().encode(payload),as:UTF8.self),createdAt:1)
        let body = try ProviderProtocol.claude.body(model:"m",turns:[OpenAICompatibleClient.storedTurn(message)],assistant:nil,tools:[],reasoning:"high",search:false,custom:[:])
        let messages = try XCTUnwrap(body["messages"] as? [JSONObject])
        let blocks = try XCTUnwrap(messages.first?["content"] as? [JSONObject])
        XCTAssertEqual(blocks.first?["signature"] as? String,"abc")
        XCTAssertEqual(blocks.first?["thinking"] as? String,"分析")
        XCTAssertEqual(blocks.last?["type"] as? String,"tool_use")
    }

    @MainActor
    func testRestoredProviderGetsNewIdentityAndKeepsThreadLink() throws {
        let db = AppDatabase.shared
        let p = ProviderRecord(id:UUID().uuidString,name:"sample",baseURL:"https://example.invalid/v1?param=discard",model:"m",createdAt:3)
        let a = AssistantRecord(id:UUID().uuidString,name:"assistant",providerID:p.id,systemPrompt:"",temperature:nil,topP:nil,contextMessageLimit:0,isArchived:false)
        let thread = ConversationRecord(id:UUID().uuidString,title:"test",providerID:p.id,createdAt:1)
        let backup = ChatBackup(format:"rikkars-ios-1",providers:[p],assistants:[a],threads:[ChatBackup.Thread(conversation:thread,assistantID:a.id,metadata:nil,messages:[],info:[:],tags:[],prompt:nil)],skills:[],memories:[])
        let before = try db.providers().count
        let original = UserDefaults.standard.dictionary(forKey:"backup.providers")
        defer {
            let id = try? db.assistants().first { $0.id == a.id }?.providerID
            try? db.deleteConversation(id:thread.id)
            try? db.deleteAssistant(id:a.id)
            if let id { try? db.deleteProvider(id:id) }
            UserDefaults.standard.set(original,forKey:"backup.providers")
        }
        XCTAssertEqual(try db.restore(backup),1)
        XCTAssertEqual(try db.restore(backup),0)
        XCTAssertEqual(try db.providers().count,before+1)
        let imported = try XCTUnwrap(db.conversations().first { $0.id == thread.id })
        XCTAssertNotEqual(imported.providerID,p.id)
        XCTAssertEqual(try db.assistants().first { $0.id == a.id }?.providerID,imported.providerID)
        XCTAssertEqual(try db.provider(id:imported.providerID)?.baseURL,"https://example.invalid/v1")
    }

}

/// Intercepts only these tests' reserved host. No API credentials or network calls are used.
private final class ChatStubURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "chat-test.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        if url.path.contains("/json/") {
            let content: JSONObject
            if url.path.hasSuffix("/messages") {
                content = ["type":"message","content":[["type":"text","text":"答复"]],"usage":["input_tokens":10,"output_tokens":5]]
            } else if url.path.hasSuffix(":generateContent") {
                content = ["candidates":[["content":["parts":[["text":"答复"]]]]],"usageMetadata":["totalTokenCount":15]]
            } else { content = ["choices":[["message":["content":"答复"]]],"usage":["total_tokens":15]] }
            let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:["Content-Type":"application/json"])!
            client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
            client?.urlProtocol(self,didLoad:try! JSONSerialization.data(withJSONObject:content,options:.prettyPrinted))
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"]) else { return }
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

extension RikkarsiOSTests {
    @MainActor func testTrashIsExcludedFromSearchAndBackupsButRestoresOriginalData() async throws {
        let db = AppDatabase.shared
        let id = UUID().uuidString
        let thread = ConversationRecord(id: id, title: "测试会话", providerID: id, createdAt: 1, selectedModel: "original")
        let message = MessageRecord(id: UUID().uuidString, conversationID: id, role: "assistant", content: "原文", createdAt: 2)
        defer { try? db.deleteConversation(id: id) }
        try db.save(thread, assistantID: id)
        try db.storeMessage(message, info: MessageInfo(favorite: true, alternatives: ["原文", "另一版"]))
        try db.save(ConversationSummaryRecord(conversationID: id, summary: "摘要", coveredThrough: 2, updatedAt: 3))
        try db.setFolder("测试", conversationID: id)
        try db.setArchived(true, conversationID: id)
        ChatPreferences.toggle("chat.pinned", id)
        UserDefaults.standard.set("草稿", forKey: "draft." + id)
        let exported = try XCTUnwrap(ChatBackup.export().threads.first { $0.conversation.id == id })
        let backup = ChatBackup(format: "rikkars-ios-1", providers: [], assistants: [], threads: [exported], skills: [], memories: [])
        try db.changeConversations([id], .trash)
        XCTAssertTrue(try db.hasConversations(using: id))
        XCTAssertTrue(try db.assistantIsInUse(id: id))
        XCTAssertTrue(try db.conversations(inTrash: true).contains { $0.id == id })
        XCTAssertFalse(try db.conversations().contains { $0.id == id })
        XCTAssertFalse(try ChatBackup.export().threads.contains { $0.conversation.id == id })
        let hidden = try await db.searchRecords()
        XCTAssertFalse(hidden.contains { $0.thread.id == id })
        XCTAssertEqual(try db.restore(backup), 0)
        XCTAssertFalse(try db.conversations().contains { $0.id == id })
        try db.changeConversations([id], .restore)
        let restored = try XCTUnwrap(ChatBackup.export().threads.first { $0.conversation.id == id })
        XCTAssertEqual(restored.pinned, true)
        XCTAssertEqual(restored.metadata?.isArchived, true)
        XCTAssertEqual(restored.metadata?.folderName, "测试")
        XCTAssertEqual(restored.conversation.selectedModel, "original")
        XCTAssertEqual(restored.summary?.summary, "摘要")
        XCTAssertEqual(restored.assistantID, id)
        XCTAssertEqual(restored.info[message.id]?.alternatives, ["原文", "另一版"])
        XCTAssertEqual(UserDefaults.standard.string(forKey: "draft." + id), "草稿")
        let records = try await db.searchRecords()
        XCTAssertTrue(records.contains { $0.messageID == message.id && $0.favorite && $0.role == .assistant })
        try db.changeConversations([id], .trash)
        try db.changeConversations([id], .purge)
        XCTAssertNil(try db.trashDates()[id])
        XCTAssertTrue(try db.messages(for: id).isEmpty)
        XCTAssertTrue(try db.messageInfo(for: id).isEmpty)
        XCTAssertNil(try db.conversationSummary(id: id))
        XCTAssertFalse(try db.conversationMetadata().contains { $0.conversationID == id })
        XCTAssertFalse(try db.hasConversations(using: id))
        XCTAssertFalse(try db.assistantIsInUse(id: id))
        XCTAssertFalse(ChatPreferences.strings("chat.pinned").contains(id))
        XCTAssertNil(UserDefaults.standard.string(forKey: "draft." + id))
    }

    @MainActor func testBatchChangesRespectSelectionAndRejectStalePurge() throws {
        let db = AppDatabase.shared
        let ids = (0..<3).map { _ in UUID().uuidString }
        defer { for id in ids { try? db.deleteConversation(id: id) } }
        for id in ids { try db.save(ConversationRecord(id: id, title: id, providerID: "", createdAt: 1)) }
        let pair = Set(ids.prefix(2))
        try db.changeConversations(pair, .folder("  旅行  "))
        try db.changeConversations(pair, .archive(true))
        XCTAssertThrowsError(try db.changeConversations(pair, .folder(" ")))
        let rows = try db.conversationMetadata().filter { ids.contains($0.conversationID) }
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.allSatisfy { $0.isArchived && $0.folderName == "旅行" })
        XCTAssertThrowsError(try db.changeConversations(pair.union(["missing-" + ids[0]]), .trash))
        XCTAssertTrue(try db.conversations().filter { pair.contains($0.id) }.count == 2)
        try db.changeConversations(pair, .trash)
        try db.changeConversations([ids[0]], .restore)
        XCTAssertThrowsError(try db.changeConversations(pair, .purge))
        XCTAssertThrowsError(try db.changeConversations(pair, .archive(false)))
        XCTAssertTrue(try db.conversations(inTrash: true).contains { $0.id == ids[1] })
        XCTAssertEqual(try db.conversations().filter { ids.contains($0.id) }.count, 2)
        try db.changeConversations([ids[1]], .restore)
        try db.changeConversations(pair, .folder(nil))
        XCTAssertTrue(try db.conversationMetadata().filter { pair.contains($0.conversationID) }
            .allSatisfy { $0.folderName == nil && $0.isArchived })
    }

    func testSearchRankingUnicodeScopeAndFavorites() async throws {
        let thread = ConversationRecord(id: "thread", title: "Café 旅行", providerID: "p", createdAt: 1)
        let other = ConversationRecord(id: "other", title: "其他", providerID: "p", createdAt: 2)
        let records = [
            SearchRecord(thread: thread, assistantID: nil, messageID: nil, text: thread.title, time: 1, role: .title),
            SearchRecord(thread: thread, assistantID: "default-assistant", messageID: "a", text: "CAFE", time: 2, role: .user),
            SearchRecord(thread: other, assistantID: "a", messageID: "b",
                         text: String(repeating: "🌸", count: 90) + "café", time: 3, role: .assistant, favorite: true)
        ]
        var query = MessageQuery(text: " cafe ")
        var hits = try await query.results(in: records)
        XCTAssertEqual(hits.map(\.item.messageID), ["a", nil, "b"])
        XCTAssertTrue(hits.last?.excerpt.hasPrefix("…") == true)
        query.order = .latest
        hits = try await query.results(in: records)
        XCTAssertEqual(hits.first?.item.messageID, "b")
        query.scope = .assistant(nil)
        hits = try await query.results(in: records)
        XCTAssertEqual(hits.count, 2)
        query.scope = .conversation("thread")
        query.favoritesOnly = true
        hits = try await query.results(in: records)
        XCTAssertTrue(hits.isEmpty)
        query.scope = .all
        query.role = .assistant
        hits = try await query.results(in: records)
        XCTAssertEqual(hits.map(\.item.messageID), ["b"])
        query.text = "  "
        hits = try await query.results(in: records)
        XCTAssertTrue(hits.isEmpty)
    }

    func testSearchUsesDisplayTextWithoutEncodedMedia() throws {
        let payload = StoredChatPayload(format: "rikkars-chat-v1", text: "查看附件", imageJPEGBase64: ["opaque"],
                                       media: [InlineMedia(name: "文档.pdf", mime: "application/pdf", data: Data([1, 2]))])
        let raw = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
        XCTAssertEqual(SearchRecord.body(raw), "查看附件\n▸ 文档.pdf")
        XCTAssertEqual(SearchRecord.body("{普通消息}"), "{普通消息}")
    }
}

extension RikkarsiOSTests {
    @MainActor func testComparisonValidationAndFailureIsolation() async throws {
        let a = ProviderRecord(id: "one", name: "A", baseURL: "https://example.invalid", model: "model", createdAt: 0)
        let b = ProviderRecord(id: "two", name: "B", baseURL: "https://example.invalid", model: "model", createdAt: 1)
        var calls: [String] = []
        let session = ComparisonSession { provider, prompt, delta in
            calls.append(provider.id)
            XCTAssertEqual(prompt, "测试")
            if provider.id == "one" {
                try await Task.sleep(nanoseconds: 80_000_000)
                XCTAssertEqual(calls.count, 2)
                delta("本地")
                return ChatCompletionResult(text: "本地回答", toolCalls: [])
            }
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertThrowsError(try session.start("  ", models: [a,b]))
        XCTAssertThrowsError(try session.start("测试", models: [a]))
        XCTAssertThrowsError(try session.start("测试", models: [a,b,b,a]))
        XCTAssertThrowsError(try session.start("测试", models: [a,a]))
        XCTAssertTrue(calls.isEmpty)
        try session.start(" 测试 ", models: [a,b])
        try await waitUntil { !session.running }
        XCTAssertEqual(session.answers[0].text, "本地回答")
        XCTAssertNotNil(session.answers[0].completion)
        XCTAssertNil(session.answers[1].completion)
        XCTAssertNotNil(session.answers[1].failure)
    }

    @MainActor func testComparisonCancellationRejectsLateDeltas() async throws {
        let a = ProviderRecord(id: "p", name: "A", baseURL: "", model: "model-a", createdAt: 0)
        var b = a
        b.model = "model-b"
        let session = ComparisonSession { _, prompt, delta in
            if prompt == "first" {
                delta("partial")
                try? await Task.sleep(nanoseconds: 500_000_000)
                delta("stale")
            }
            return ChatCompletionResult(text: prompt, toolCalls: [])
        }
        try session.start("first", models: [a,b])
        try await waitUntil { session.answers.allSatisfy { $0.text == "partial" } }
        session.stop()
        XCTAssertFalse(session.running)
        XCTAssertTrue(session.answers.allSatisfy { $0.failure == "已停止" && $0.completion == nil })
        try session.start("next", models: [b,a])
        try await waitUntil { !session.running }
        XCTAssertEqual(session.answers.map(\.text), ["next", "next"])
        XCTAssertEqual(session.answers.map(\.model.model), ["model-b", "model-a"])
    }

    @MainActor func testComparisonContinuationStoresOnlySelectedAnswer() throws {
        let model = ProviderRecord(id: UUID().uuidString, name: "local", baseURL: "https://example.invalid",
                                   model: "selected", createdAt: 0)
        let db = AppDatabase.shared
        let answer = ChatCompletionResult(reasoning: "details", model: "reported", tokens: 33, text: "chosen", toolCalls: [])
        let thread = try db.saveComparison(question: "question\nsecond line", provider: model, answer: answer)
        defer { try? db.deleteConversation(id: thread.id) }
        XCTAssertEqual(thread.title, "question")
        let messages = try db.messages(for: thread.id)
        XCTAssertEqual(messages.map(\.content), ["question\nsecond line", "chosen"])
        XCTAssertEqual(messages.map(\.role), ["user", "assistant"])
        let reply = try XCTUnwrap(messages.last)
        let metadata = try XCTUnwrap(db.messageInfo(for: thread.id)[reply.id])
        XCTAssertEqual(metadata.reportedModel, "reported")
        XCTAssertEqual(metadata.model, "selected")
        XCTAssertEqual(metadata.tokens, 33)
        XCTAssertEqual(metadata.reasoning, "details")
        XCTAssertEqual(try db.conversations().first(where: { $0.id == thread.id })?.selectedModel, "selected")
    }

    @MainActor func testAssistantDraftIsolationAndCommit() throws {
        final class View: ComposerView {
            var value = ""
            func displayDraft(_ text: String) { value = text }
        }
        let key = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let store = DraftStore(defaults: defaults)
        let view = View()
        let presenter = ComposerPresenter(view: view, scope: .newChat(assistantID: nil), store: store)
        presenter.changed("default")
        presenter.switchAssistant("other")
        XCTAssertEqual(view.value, "")
        presenter.changed("another")
        presenter.switchAssistant(nil)
        XCTAssertEqual(view.value, "default")
        presenter.didPersist(threadID: "saved")
        XCTAssertEqual(store.read(.newChat(assistantID: nil)), "")
        XCTAssertEqual(store.read(.newChat(assistantID: "other")), "another")
        presenter.changed("follow up")
        XCTAssertEqual(store.read(.conversation("saved")), "follow up")
        presenter.changed("  ")
        XCTAssertNil(defaults.string(forKey: "draft.saved"))
    }

    @MainActor func testActivityOrderArchiveDraftAndFolderFilters() {
        let rows = ["a", "b", "c", "d"].enumerated().map { i, id in
            ConversationRecord(id: id, title: id, providerID: "", createdAt: Double(i))
        }
        let index = ConversationIndex(threads: rows, archived: ["d"], folders: ["a":"travel","b":"travel"],
                                      pinned: ["b"], drafts: ["a", "c", "d"], activity: ["a":100])
        XCTAssertEqual(index.visible().map(\.id), ["b", "a", "c"])
        XCTAssertEqual(index.visible(prioritizePins: false).map(\.id), ["a","c","b"])
        XCTAssertEqual(index.visible(folder: "travel", draftsOnly: true).map(\.id), ["a"])
        XCTAssertEqual(index.visible(archived: true, draftsOnly: true).map(\.id), ["d"])
    }
}

extension RikkarsiOSTests {
    @MainActor func testShenwenImageRoutes() throws {
        for base in ["https://api.shenwenai.com", "https://api.shenwenai.com/v1/", "https://api.shenwenai.com/v1/images/generations"] {
            for id in ["grok-imagine-image", "grok-imagine-image-quality"] {
                let p = ProviderRecord(id: "images", name: "Grok 生图", baseURL: base, model: id, createdAt: 0)
                XCTAssertTrue(p.isImageModel)
                let request = try ImageService.request(provider: p, prompt: "lake", options: ImageOptions(ratio: "9:16"),
                    key: "fixture", headers: ["X-Project": "demo"], extra: ["n": 12, "stream": true, "messages": ["private"], "tools": ["a"]], requestID: "test-retry")
                XCTAssertEqual(request.url?.absoluteString, "https://api.shenwenai.com/v1/images/generations")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "test-retry")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
                XCTAssertEqual(request.value(forHTTPHeaderField: "X-Project"), "demo")
                let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? JSONObject)
                XCTAssertEqual(json["model"] as? String, id)
                XCTAssertEqual(json["n"] as? Int, 1)
                XCTAssertEqual(json["aspect_ratio"] as? String, "9:16")
                XCTAssertEqual(json["response_format"] as? String, "b64_json")
                XCTAssertEqual(json["prompt"] as? String, "lake")
                XCTAssertNil(json["messages"])
                XCTAssertNil(json["tools"])
                XCTAssertNil(json["stream"])
                XCTAssertNil(json["size"])
            }
        }
        XCTAssertEqual(try ProviderProtocol.openAI.endpoint("https://api.shenwenai.com").path, "/v1/models")
        XCTAssertEqual(try ProviderProtocol.openAI.endpoint("https://other.invalid").path, "/models")
    }

    @MainActor func testImageModelsAndEdits() throws {
        var p = ProviderRecord(id: "images", name: "Test", baseURL: "https://example.invalid/v1", model: "gpt-image-2", createdAt: 0)
        let edits = try ImageService.request(provider: p, prompt: "blue", options: ImageOptions(ratio: "3:2", count: 2),
            references: [Data([1]), Data([2])], key: nil)
        XCTAssertEqual(edits.url?.path, "/v1/images/edits")
        XCTAssertTrue(edits.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data") == true)
        let multipart = String(decoding: try XCTUnwrap(edits.httpBody), as: UTF8.self)
        XCTAssertEqual(multipart.components(separatedBy: "name=\"image[]\"").count, 3)
        XCTAssertTrue(multipart.contains("1536x1024"))
        XCTAssertThrowsError(try ImageService.request(provider: p, prompt: "", options: .init(), key: nil))
        XCTAssertThrowsError(try ImageService.request(provider: p, prompt: "test", options: .init(count: 5), key: nil))
        for model in ["gpt-4o","grok-4.7","grok-imagine-video","gemini-2.5-flash","image-description"] {
            p.model = model
            XCTAssertFalse(p.isImageModel)
        }
        p.apiType = "google"
        p.model = "gemini-2.5-flash-image"
        XCTAssertTrue(p.isImageModel)
        let gemini = try ImageService.request(provider: p, prompt: "green", options: .init(ratio: "9:16"), references: [Data([1])], key: "fixture")
        XCTAssertTrue(gemini.url!.path.hasSuffix("models/gemini-2.5-flash-image:generateContent"))
        XCTAssertEqual(gemini.value(forHTTPHeaderField: "x-goog-api-key"), "fixture")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(gemini.httpBody)) as? JSONObject)
        let config = try XCTUnwrap(body["generationConfig"] as? JSONObject)
        XCTAssertEqual(config["responseModalities"] as? [String], ["TEXT", "IMAGE"])
        XCTAssertEqual((config["imageConfig"] as? JSONObject)?["aspectRatio"] as? String, "9:16")
        p.apiType = "openAI"
        p.baseURL = "https://openrouter.ai/api/v1"
        p.model = "google/gemini-2.5-flash-image"
        let router = try ImageService.request(provider: p, prompt: "sky", options: .init(), key: nil)
        XCTAssertEqual(router.url?.path, "/api/v1/chat/completions")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(router.httpBody)) as? JSONObject)
        XCTAssertEqual(json["modalities"] as? [String], ["image","text"])
        XCTAssertEqual(json["stream"] as? Bool, false)
    }

    func testImageResponseFormatsAndDenial() throws {
        let json = #"{"data":[{"b64_json":"a"},{"url":"https://example.invalid/test.png"}],"candidates":[{"content":{"parts":[{"inlineData":{"data":"ignore"},"thought":true},{"inline_data":{"data":"b"}}]}}],"choices":[{"message":{"images":[{"image_url":{"url":"data:image/png;base64,abc"}}]}}]}"#
        XCTAssertEqual(try ImageService.sources(Data(json.utf8), status: 200), ["a", "https://example.invalid/test.png", "b", "data:image/png;base64,abc"])
        XCTAssertThrowsError(try ImageService.sources(Data("{}".utf8), status: 200))
        let denied = #"{"error":{"code":"API_KEY_CAPABILITY_NOT_ENABLED","message":"private detail"}}"#
        XCTAssertThrowsError(try ImageService.sources(Data(denied.utf8), status: 403)) { error in
            XCTAssertTrue(error.localizedDescription.contains("生图专用 Key"))
            XCTAssertFalse(error.localizedDescription.contains("private detail"))
        }
    }

    @MainActor func testDrawerRecentsUseActivityAndExcludeArchive() {
        let now = Date(timeIntervalSince1970: 1798617600)
        let calendar = Calendar(identifier: .gregorian)
        let dates = [0,1,4,12,15,20]
        let items = dates.map { ConversationRecord(id: String($0), title: "test", providerID: "", createdAt: now.timeIntervalSince1970 - Double($0 * 86400)) }
        var index = ConversationIndex(threads: items)
        index.pinned = ["15"]
        index.archived = ["20"]
        index.drafts = ["1","20"]
        index.folders = ["4":"work","1":"work"]
        XCTAssertEqual(index.recents(now: now, calendar: calendar).map(\.title), ["置顶","今天","昨天","最近 7 天","更早"])
        XCTAssertEqual(index.recents(folder: "work", draftsOnly: true).flatMap(\.rows).map(\.id), ["1"])
        index.activity["4"] = now.timeIntervalSince1970 + 1
        XCTAssertEqual(index.recents(now: now, calendar: calendar)[1].rows.map(\.id), ["4","0"])
    }
}

extension RikkarsiOSTests {
    @MainActor func testStudioPreservesChatImagesAcrossOpenScreens() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var studio = try StudioLibrary(root: root)
        var chat = try StudioLibrary(root: root)
        _ = try studio.add(Data([1]), prompt: "studio", model: "A")
        _ = try chat.add(Data([2]), prompt: "chat", model: "B")
        try studio.update(try XCTUnwrap(studio.entries.first)) { $0.favorite = true }
        let saved = try StudioLibrary(root: root)
        XCTAssertEqual(Set(saved.entries.map(\.prompt)), Set(["studio", "chat"]))
        XCTAssertEqual(saved.entries.first { $0.favorite }?.prompt, "studio")
    }
}

extension RikkarsiOSTests {
    @MainActor func testImageChannelCatalogIsScopedToTheKey() throws {
        var p = ProviderRecord(id: UUID().uuidString, name: "神稳 AI", baseURL:"https://api.shenwenai.com", model:"grok-imagine-image", createdAt:0)
        let catalog = ["gpt-image-2", "gpt-image-2.5-flare", "gpt-image-2.5-sunburst", "gpt-image-2.6-flare", "gpt-image-2.6-sunburst"]
        let mismatch = try XCTUnwrap(ImageChannelIssue.mismatch(p, catalog: catalog + ["gpt-4.1"]))
        XCTAssertEqual(mismatch.choices, catalog)
        XCTAssertTrue(mismatch.detail.contains(p.model))
        XCTAssertTrue(try XCTUnwrap(ImageChannelIssue.mismatch(p, catalog: ["deepseek-chat"])).choices.isEmpty)
        p.model = catalog[0]
        XCTAssertNil(ImageChannelIssue.mismatch(p, catalog: catalog))
        let request = try ImageService.request(provider: p, prompt: "red sail", options: .init(ratio:"9:16", count:3),
            key: "fixture", extra: ["messages": ["old"], "max_tokens": 300, "tools": [1], "temperature": 0.5], requestID:"one")
        XCTAssertEqual(request.url?.absoluteString, "https://api.shenwenai.com/v1/images/generations")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? JSONObject)
        XCTAssertEqual(body["n"] as? Int, 3)
        XCTAssertEqual(body["size"] as? String, "1152x2048")
        XCTAssertEqual(Set(body.keys), ["n", "size", "model", "prompt"])
        XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "one")
    }

    @MainActor func testImageWireFormatsAndLimits() throws {
        let examples: [(String, String, ImageAPI, String, String, String)] = [
          ("api.x.ai/v1","grok-imagine-image",.grok,"/v1/images/generations","aspect_ratio","9:16"),
          ("api.siliconflow.cn/v1","black-forest-labs/FLUX.1-schnell",.silicon,"/v1/images/generations","image_size","720x1280"),
          ("ark.cn-beijing.volces.com/api/v3","doubao-seedream-4-5-251128",.seedream,"/api/v3/images/generations","size","1440x2560"),
          ("open.bigmodel.cn/api/paas/v4","cogview-4-250304",.cogview,"/api/paas/v4/images/generations","size","768x1344"),
          ("api.openai.com/v1","dall-e-3",.images,"/v1/images/generations","size","1024x1792"),
          ("dashscope.aliyuncs.com/compatible-mode/v1","qwen-image-plus",.dashscope,"/api/v1/services/aigc/multimodal-generation/generation","size","928*1664"),
          ("generativelanguage.googleapis.com/v1beta","imagen-4.0-generate-001",.imagen,"/v1beta/models/imagen-4.0-generate-001:predict","aspectRatio","9:16")
        ]
        for (host, model, route, path, field, value) in examples {
            let p = ProviderRecord(id:UUID().uuidString, name:"Sample", baseURL:"https://" + host, model:model, createdAt:0, apiType:route == .imagen ? "google" : "openAI")
            XCTAssertTrue(p.isImageModel, model)
            XCTAssertEqual(p.imageAPI, route, model)
            let r = try ImageService.request(provider:p, prompt:"sea", options:.init(ratio:"9:16"), key:"fixture")
            XCTAssertEqual(r.url?.path, path, model)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(r.httpBody)) as? JSONObject)
            let params = body["parameters"] as? JSONObject ?? body
            XCTAssertEqual(params[field] as? String, value, model)
            if route == .imagen { XCTAssertEqual(r.value(forHTTPHeaderField:"x-goog-api-key"), "fixture") }
            if p.maxImages == 1 {
                XCTAssertThrowsError(try ImageService.request(provider:p, prompt:"sea", options:.init(count:2), key:nil))
            }
            if p.maxReferences == 0 {
                XCTAssertThrowsError(try ImageService.request(provider:p, prompt:"sea", options:.init(), references:[Data([1])], key:nil))
            }
        }
    }

    @MainActor func testGatewayOverrideIsPerProviderAndModel() throws {
        var p = ProviderRecord(id:UUID().uuidString, name:"Gateway", baseURL:"https://example.invalid/proxy/v1/chat/completions?version=2", model:"art-alias", createdAt:0)
        let original = p
        defer { original.setImageRoute(nil) }
        XCTAssertFalse(p.isImageModel)
        p.setImageRoute(.chat)
        XCTAssertTrue(p.isImageModel)
        let chat = try ImageService.request(provider:p, prompt:"sea", options:.init(), key:nil)
        XCTAssertEqual(chat.url?.absoluteString, p.baseURL)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(chat.httpBody)) as? JSONObject)
        XCTAssertEqual((body["messages"] as? [JSONObject])?.first?["content"] as? String, "sea")
        XCTAssertNil(body["modalities"])
        p.setImageRoute(.responses)
        let r = try ImageService.request(provider:p, prompt:"sea", options:.init(), references:[Data([1])], key:nil)
        XCTAssertEqual(r.url?.path, "/proxy/v1/responses")
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(r.httpBody)) as? JSONObject)
        XCTAssertEqual((payload["tools"] as? [JSONObject])?.first?["type"] as? String, "image_generation")
        XCTAssertEqual(payload["store"] as? Bool, false)
        p.model = "other"
        XCTAssertFalse(p.isImageModel)
        p = original
        p.id = UUID().uuidString
        XCTAssertFalse(p.isImageModel)
        original.setImageRoute(nil)
        XCTAssertFalse(original.isImageModel)
    }

    func testImageGatewayEnvelopes() throws {
        let formats = [
            #"{"images":[{"url":"https://example.invalid/1.png"}]}"#,
            #"{"predictions":[{"bytesBase64Encoded":"encoded"}]}"#,
            #"{"output":[{"type":"image_generation_call","result":"encoded"}]}"#,
            #"{"output":{"choices":[{"message":{"content":[{"image":"https://example.invalid/1.png"}]}}]}}"#,
            #"{"choices":[{"message":{"content":"![art](https://example.invalid/1.png)"}}]}"#,
            #"{"choices":[{"message":{"content":[{"image_url":{"url":"https://example.invalid/1.png"}}]}}]}"#
        ]
        for json in formats {
            let result = try ImageService.sources(Data(json.utf8), status:200)
            XCTAssertEqual(result, [json.contains("encoded") ? "encoded" : "https://example.invalid/1.png"])
        }
        XCTAssertThrowsError(try ImageService.sources(Data(#"{"choices":[{"message":{"content":"see https://example.invalid/"}}]}"#.utf8), status:200))
    }

    @MainActor func testCompleteImageBeforeInterruptedMetadata() throws {
        let bytes = try XCTUnwrap(UIImage(systemName:"photo")?.pngData())
        let encoded = bytes.base64EncodedString()
        let fragment = Data(#"{"data":[{"b64_json":"\#(encoded)","encrypted_edit_state":"incomplete"#.utf8)
        XCTAssertEqual(ImageService.completedImages(fragment, expected:1), [encoded])
        XCTAssertNil(ImageService.completedImages(fragment, expected:2))
        XCTAssertNil(ImageService.completedImages(fragment.prefix(fragment.count / 2), expected:1))
        XCTAssertNil(ImageService.completedImages(Data(#"{"data":[{"b64_json":"YWJj"}]}"#.utf8), expected:1))
        XCTAssertNil(ImageService.completedImages(Data(#"{"error":{},"data":[{"b64_json":"\#(encoded)"}]}"#.utf8), expected:1))
    }
}

extension RikkarsiOSTests {
    @MainActor func testImageCorrectionKeepsCompositionWithoutOverwritingPresets() throws {
        let p = ProviderRecord(id: UUID().uuidString, name: "Test", baseURL: "https://api.shenwenai.com", model: "grok-imagine-image", createdAt: 0)
        var other = p
        other.model = "gpt-image-2"
        defer {
            for item in [p, other] {
                UserDefaults.standard.removeObject(forKey: "images.options." + item.id + "." + item.model)
            }
        }
        ImageOptions(ratio: "9:16", count: 3, quality: "hd").save(for: p)
        ImageOptions.carrySelection(from: p, to: other)
        XCTAssertEqual(ImageOptions.current(other), .init(ratio: "9:16", count: 3))
        ImageOptions(ratio: "3:2").save(for: other)
        ImageOptions.carrySelection(from: p, to: other)
        XCTAssertEqual(ImageOptions.current(other), .init(ratio: "3:2"))
        XCTAssertThrowsError(try ImageService.request(provider: other, prompt: "lake", options: .init(customSize: "8000x1000"), key: nil))
        XCTAssertNoThrow(try ImageService.request(provider: other, prompt: "lake", options: .init(customSize: "3840x2160"), key: nil))
    }
}

extension RikkarsiOSTests {
    @MainActor func testStudioAlbumGroupsMatchingPromptsAcrossSessionsAndFiltersByScope() {
        func entry(_ name: String, _ prompt: String, model: String = "Grok", favorite: Bool = false,
                   deleted: Bool = false) -> StudioEntry {
            StudioEntry(filename: name, prompt: prompt, model: model, date: Date(),
                        favorite: favorite, deleted: deleted)
        }
        let items = [
            entry("a", "山湖 夕阳", favorite: true),
            entry("b", "星空", model: "GPT Image"),
            entry("c", "山湖 夕阳"),
            entry("d", "山湖", favorite: true, deleted: true),
            entry("e", "")
        ]
        let album = StudioAlbum(items, section: .album, grouped: true)
        XCTAssertEqual(album.groups.map { $0.map(\.filename) }, [["a", "c"], ["b"], ["e"]])
        let matches = StudioAlbum(items, section: .album, query: "  夕阳  groK\n")
        XCTAssertEqual(matches.items.map(\.filename), ["a", "c"])
        XCTAssertTrue(matches.filtered)
        XCTAssertEqual(StudioAlbum(items, section: .favorites).items.map(\.filename), ["a"])
        XCTAssertEqual(StudioAlbum(items, section: .creation, recent: ["c", "d"]).items.map(\.filename), ["c"])
        XCTAssertEqual(StudioAlbum(items, section: .trash, query: "山湖").items.map(\.filename), ["d"])
        XCTAssertFalse(StudioAlbum(items, section: .album, query: " \n ").filtered)
        XCTAssertTrue(StudioAlbum(items, section: .album, query: "Grok 星空").groups.isEmpty)
    }

    func testCancelledGenerationKeepsExistingStudioImagesVisible() async {
        let image = StudioEntry(filename: "a.png", prompt: "山湖", model: "Grok", date: Date(),
                                favorite: false, deleted: false)
        let reload = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return StudioAlbum([image], section: .creation, recent: ["a.png"])
        }
        let visible = await reload.value
        XCTAssertEqual(visible.items.map(\.filename), ["a.png"])
    }

    func testConcurrentStudioWritesAndScopedTrashChanges() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = StudioStore(root: root)
        let images = [Data([1]), Data([2])]
        async let studio = store.add(images, prompt: "山湖", model: "A")
        async let chat = store.add([Data([3])], prompt: "车站", model: "B")
        let (first, second) = try await (studio, chat)
        XCTAssertEqual(try first.files.map { try Data(contentsOf: root.appendingPathComponent($0)) }, images)
        let batch = Set(first.files)
        let saved = try await store.apply(.favorite(true), to: batch)
        XCTAssertEqual(saved.entries.count, 3)
        XCTAssertEqual(Set(saved.entries.filter(\.favorite).map(\.filename)), batch)
        _ = try await store.apply(.trash, to: batch)
        let restored = first.files[0]
        _ = try await store.apply(.restore, to: [restored])
        _ = try await store.apply(.trash, to: Set(second.files))
        // Confirmation was based on the old selection. Preserve the restored item and newer trash.
        _ = try await store.apply(.purge, to: batch)
        let result = try StudioLibrary(root: root)
        XCTAssertEqual(result.entries.filter(\.deleted).map(\.filename), second.files)
        XCTAssertEqual(result.entries.filter(\.favorite).map(\.filename), [restored])
        let originals = await store.originals(for: first.files + second.files)
        XCTAssertEqual(Set(originals.keys), [restored])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(first.files[1]).path))
    }

    @MainActor func testLargeStudioAlbumReusesCellsAndDiscardsStaleSearches() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let gallery = StudioGallery(root: root)
        gallery.frame = CGRect(x: 0, y: 0, width: 350, height: 590)
        let items = (0..<2000).map { i in
            StudioEntry(filename: "\(i).png", prompt: "山湖与帆船 \(i)", model: "Grok",
                        date: Date(), favorite: i == 1, deleted: false)
        }
        gallery.show(items, section: .album, query: nil, grouped: false)
        gallery.layoutIfNeeded()
        let grid = try XCTUnwrap(gallery.subviews.first?.subviews.compactMap { $0 as? UICollectionView }.first)
        grid.layoutIfNeeded()
        XCTAssertEqual(grid.numberOfItems(inSection: 0), 2000)
        XCTAssertTrue((1...16).contains(grid.visibleCells.count))
        gallery.show(items, section: .album, query: "山湖", grouped: false)
        gallery.show(items, section: .album, query: "Grok 1999", grouped: false)
        for _ in 0..<100 where grid.numberOfItems(inSection: 0) != 1 {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        grid.layoutIfNeeded()
        XCTAssertEqual(grid.numberOfItems(inSection: 0), 1)
        let button = grid.visibleCells.first?.contentView.subviews.first as? UIButton
        XCTAssertEqual(button?.accessibilityIdentifier, "studio.result.1999.png")
        gallery.show(items, section: .album, query: "山湖", grouped: true)
        gallery.show(items, section: .favorites, query: nil, grouped: false)
        await Task.yield()
        XCTAssertEqual(grid.numberOfItems(inSection: 0), 1)
    }

    func testStudioThumbnailIsDownsampledAndReusable() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: file) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 1440, height: 720)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        try renderer.pngData { $0.fill(CGRect(origin: .zero, size: size)) }.write(to: file)
        let thumbnails = StudioThumbnails()
        let first = await thumbnails.image(at: file)
        XCTAssertEqual(first?.cgImage?.width, 540)
        XCTAssertEqual(first?.cgImage?.height, 270)
        let second = await thumbnails.image(at: file)
        XCTAssertTrue(first === second)
    }
}

extension RikkarsiOSTests {
    @MainActor func testStudioRecipeOmitsSensitiveConfigurationAndReusesOneImage() throws {
        let id = UUID().uuidString
        let provider = ProviderRecord(id: id, name: "画室", baseURL: "https://example.invalid/v1?customer=private",
                                      model: "grok-imagine-image", createdAt: 0)
        let options = ImageOptions(ratio: "9:16", count: 3)
        let recipe = StudioRecipe(source: .chat, provider: provider, options: options, references: 1)
        let encoded = try JSONEncoder().encode(recipe)
        let text = String(decoding: encoded, as: UTF8.self)
        XCTAssertFalse(text.contains("example.invalid"))
        XCTAssertFalse(text.contains("private"))
        XCTAssertEqual(recipe.draft.count, 1)
        XCTAssertEqual(recipe.draft.ratio, "9:16")
        XCTAssertNil(recipe.resolve(model: provider.model, in: []))
        XCTAssertEqual(recipe.resolve(model: provider.model, in: [provider])?.id, id)
        XCTAssertNil(recipe.resolve(model: "unknown", in: [provider]))
        provider.setImageRoute(.images)
        defer { provider.setImageRoute(nil) }
        XCTAssertNil(recipe.resolve(model: provider.model, in: [provider]))
        XCTAssertEqual(ImageOptions.current(provider), ImageOptions())
    }

    func testInterruptedStudioTransferCleanupPreservesSavedCopy() throws {
        let name = UUID().uuidString + ".zip"
        let transfer = try StudioBackup.transferURL(name)
        let saved = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { try? FileManager.default.removeItem(at: saved) }
        let data = Data("studio".utf8)
        try data.write(to: transfer)
        try FileManager.default.copyItem(at: transfer, to: saved)
        StudioBackup.discardInterruptedTransfers()
        XCTAssertFalse(FileManager.default.fileExists(atPath: transfer.path))
        XCTAssertEqual(try Data(contentsOf: saved), data)
    }

    @MainActor func testStudioArchiveRoundTripRetainsOriginalsSkipsTrashAndDoesNotOverwrite() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = StudioStore(root: root.appendingPathComponent("source"))
        let target = StudioStore(root: root.appendingPathComponent("target"))
        let png = try XCTUnwrap(UIImage(systemName: "moon.fill")?.pngData())
        let p = ProviderRecord(id: "studio", name: "摄影", baseURL: "https://secret.invalid", model: "gpt-image-1", createdAt: 0)
        let recipe = StudioRecipe(source: .studio, provider: p, options: ImageOptions(ratio: "3:2", count: 2), references: 0)
        let files = try await source.add([png, png, png], prompt: "暮色", model: p.model, recipe: recipe).files
        _ = try await source.apply(.favorite(true), to: [files[0]])
        _ = try await source.apply(.trash, to: [files[2]])
        let inventory = try await source.inventory()
        XCTAssertEqual(inventory.bytes, Int64(png.count * 2))
        XCTAssertEqual(inventory.trashCount, 1)
        XCTAssertEqual(inventory.trashBytes, Int64(png.count))
        let zip = root.appendingPathComponent("works.zip")
        try await source.exportBackup(names: inventory.names, to: zip)
        let review = try await target.reviewBackup(zip)
        XCTAssertEqual(review.pending, Set(files.prefix(2)))
        XCTAssertEqual(review.skipped, 0)
        XCTAssertEqual(review.bytes, inventory.bytes)
        let before = try await target.load()
        XCTAssertTrue(before.entries.isEmpty)
        let restored = try await target.restoreBackup(review)
        XCTAssertEqual(restored, 2)
        let originals = await target.originals(for: files)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(originals[files[0]])), png)
        let loaded = try await target.load()
        XCTAssertEqual(loaded.entries, inventory.items)
        XCTAssertEqual(loaded.entries.first(where: { $0.favorite })?.recipe, recipe)
        _ = try await target.apply(.trash, to: [files[0]])
        _ = try await target.apply(.favorite(true), to: [files[1]])
        let duplicate = try await target.reviewBackup(zip)
        XCTAssertEqual(duplicate.skipped, 2)
        let added = try await target.restoreBackup(review)
        XCTAssertEqual(added, 0)
        let final = try await target.load()
        XCTAssertEqual(final.entries.filter(\.deleted).map(\.filename), [files[0]])
        XCTAssertTrue(final.entries.allSatisfy(\.favorite))
        XCTAssertNil(originals[files[2]])
    }

    @MainActor func testStudioArchiveRejectsChangedCorruptAndInvalidMembersWithoutPartialRestore() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = StudioStore(root: root.appendingPathComponent("source"))
        let target = StudioStore(root: root.appendingPathComponent("target"))
        let url = root.appendingPathComponent("works.zip")
        let png = try XCTUnwrap(UIImage(systemName: "sun.max")?.pngData())
        let ids = try await source.add([png, png], prompt: "日出", model: "gpt-image-1").files
        try await source.exportBackup(names: Set(ids), to: url)
        let review = try await target.reviewBackup(url)
        var data = try Data(contentsOf: url)
        let second = try XCTUnwrap(data.range(of: png, options: .backwards))
        data[second.lowerBound + 8] ^= 1
        try data.write(to: url)
        do {
            _ = try await target.restoreBackup(review)
            XCTFail("A damaged original must abort the import")
        } catch {}
        let empty = try await target.load()
        XCTAssertTrue(empty.entries.isEmpty)
        do { _ = try await target.reviewBackup(url); XCTFail("Invalid checksum") } catch {}
        try data.prefix(32).write(to: url)
        do { _ = try await target.reviewBackup(url); XCTFail("Incomplete archive") } catch {}
        XCTAssertThrowsError(try StudioBackup.checkPNG(Data([0,1,2])))
        for name in ["../abc.png", "Favorites/../abc.png", "/abc.png", "abc\\foo.png", ".png", "a.jpg", "a\0.png"] {
            XCTAssertFalse(StudioBackup.validName(name))
        }
    }

    @MainActor func testLegacyAlbumSelectionAndOriginalLinksSurviveMigration() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = StudioStore(root: root.appendingPathComponent("v6"))
        let target = StudioStore(root: root.appendingPathComponent("v7"))
        let previous = try await source.load()
        let name = "Favorites/原图.png"
        try FileManager.default.createDirectory(at: previous.root.appendingPathComponent("Favorites"), withIntermediateDirectories: true)
        let png = try XCTUnwrap(UIImage(systemName: "star")?.pngData())
        try png.write(to: previous.root.appendingPathComponent(name))
        try Data(#"[{"filename":"Favorites/原图.png","model":"old","prompt":"原图","date":1,"favorite":true,"deleted":false}]"#.utf8).write(to: previous.catalog)
        _ = try await source.add([png], prompt: "skip", model: "new")
        let chosen = try await source.inventory(selection: [name])
        XCTAssertEqual(chosen.items.count, 1)
        XCTAssertNil(chosen.items.first?.recipe)
        let url = root.appendingPathComponent("legacy.zip")
        try await source.exportBackup(names: chosen.names, to: url)
        let review = try await target.reviewBackup(url)
        let added = try await target.restoreBackup(review)
        XCTAssertEqual(added, 1)
        let album = try await target.load()
        XCTAssertEqual(album.entries, chosen.items)
        let original = await target.originals(for: [name])
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(original[name])), png)
    }
}
