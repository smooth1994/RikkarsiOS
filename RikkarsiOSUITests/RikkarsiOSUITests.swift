//
//  RikkarsiOSUITests.swift
//  RikkarsiOSUITests
//
//  Created by mac on 2026/12/15.
//

import XCTest

final class RikkarsiOSUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testMainTabsAndChatWelcomeAreVisible() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["开始一段新对话"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["对话"].exists)
        XCTAssertTrue(app.tabBars.buttons["会话"].exists)
        XCTAssertTrue(app.tabBars.buttons["助手"].exists)
        XCTAssertTrue(app.tabBars.buttons["扩展"].exists)
        XCTAssertTrue(app.tabBars.buttons["设置"].exists)
    }

    @MainActor
    func testChatComposerStaysAboveKeyboardAndPersistsFailedRequest() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat"]
        app.launch()

        let newConversation = app.navigationBars.buttons["home.newConversation"]
        XCTAssertTrue(newConversation.waitForExistence(timeout: 5))
        newConversation.tap()

        let composer = app.textViews["chat.composer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        composer.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(composer.frame.maxY, keyboard.frame.minY + 2)
        composer.typeText("session smoke test")

        let send = app.buttons["chat.send"]
        XCTAssertTrue(send.isHittable)
        send.tap()

        let failureAlert = app.alerts["请求未完成"]
        XCTAssertTrue(failureAlert.waitForExistence(timeout: 25))
        let transcript = app.textViews["chat.transcript"]
        let displayedText = transcript.value as? String ?? transcript.label
        XCTAssertTrue(displayedText.contains("session smoke test"))
        let retry = failureAlert.buttons["chat.retryFromAlert"].firstMatch
        XCTAssertTrue(retry.exists)
        retry.tap()

        let retryFailureAlert = app.alerts["请求未完成"]
        XCTAssertTrue(retryFailureAlert.waitForExistence(timeout: 25))
        let retriedTranscript = app.textViews["chat.transcript"].value as? String ?? ""
        XCTAssertTrue(retriedTranscript.contains("session smoke test"))
        retryFailureAlert.buttons["好"].firstMatch.tap()
        XCTAssertFalse(app.buttons["正在思考"].exists)
    }

    @MainActor
    func testProviderListShowsModelAndAddressOnSeparateLines() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat"]
        app.launch()
        app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(app.staticTexts["UI Test Provider"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["ui-test-model\nhttps://example.invalid/v1"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Provider model and API on separate lines"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
