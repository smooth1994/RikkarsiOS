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

    func testPerformanceExample() throws {
        // This is an example of a performance test case.
        self.measure {
            // Put the code you want to measure the time of here.
        }
    }

}
