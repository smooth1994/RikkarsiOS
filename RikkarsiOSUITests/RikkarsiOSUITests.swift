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
    private func launch(_ sample: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat"] + (sample ? ["--sample-thread"] : [])
        app.launch()
        XCTAssertTrue(app.textViews["chat.composer"].waitForExistence(timeout: 6))
        return app
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testChatIsRootAndDrawerOpensSettings() {
        let app = launch()
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertTrue(app.staticTexts["新聊天"].exists)
        capture(app,"New chat")
        app.buttons["chat.drawer"].tap()
        XCTAssertTrue(app.buttons["drawer.settings"].waitForExistence(timeout:3))
        capture(app,"Chat drawer")
        app.buttons["drawer.settings"].tap()
        XCTAssertTrue(app.buttons["settings.providers"].waitForExistence(timeout:4))
        capture(app,"Settings")
        app.buttons["settings.assistants"].tap()
        XCTAssertTrue(app.navigationBars["助手设置"].waitForExistence(timeout:4))
        capture(app,"Assistants")
    }

    @MainActor
    func testSelectedModelAndAttachmentGrid() {
        let app = launch()
        app.buttons["chat.model"].tap()
        XCTAssertTrue(app.cells["model.ui-test-model"].waitForExistence(timeout:4))
        capture(app,"Models")
        app.cells["model.ui-test-model"].tap()
        XCTAssertTrue(app.buttons["chat.attach"].waitForExistence(timeout:4))
        app.buttons["chat.attach"].tap()
        XCTAssertTrue(app.buttons["对话工具"].waitForExistence(timeout:4))
        capture(app,"Attachments")
        app.buttons["对话工具"].tap()
        XCTAssertTrue(app.buttons["导出对话"].waitForExistence(timeout:4))
        capture(app,"Conversation tools")
    }

    @MainActor
    func testMessagePreviewAndFavorites() {
        let app = launch(true)
        XCTAssertTrue(app.buttons["复制"].firstMatch.waitForExistence(timeout:4))
        capture(app,"Conversation")
        app.buttons["chat.preview"].tap()
        XCTAssertTrue(app.tables.cells.firstMatch.waitForExistence(timeout:4))
        app.tables.cells.firstMatch.tap()
        app.buttons.matching(NSPredicate(format:"label == '更多选项' AND identifier != 'chat.attach'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["添加收藏"].waitForExistence(timeout:4))
        app.buttons["添加收藏"].tap()
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.favorites"].tap()
        XCTAssertTrue(app.navigationBars["收藏"].waitForExistence(timeout:4))
        XCTAssertFalse(app.staticTexts["暂无收藏"].exists)
    }

    @MainActor
    func testChatComposerStaysAboveKeyboardAndPersistsFailedRequest() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat"]
        app.launch()

        let newConversation = app.buttons["home.newConversation"]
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
        let transcript = app.textViews["message.body.user"].firstMatch
        let displayedText = transcript.value as? String ?? transcript.label
        XCTAssertTrue(displayedText.contains("session smoke test"))
        let retry = failureAlert.buttons["chat.retryFromAlert"].firstMatch
        XCTAssertTrue(retry.exists)
        retry.tap()

        let retryFailureAlert = app.alerts["请求未完成"]
        XCTAssertTrue(retryFailureAlert.waitForExistence(timeout: 25))
        let retriedTranscript = app.textViews["message.body.user"].firstMatch.value as? String ?? ""
        XCTAssertTrue(retriedTranscript.contains("session smoke test"))
        retryFailureAlert.buttons["好"].firstMatch.tap()
        XCTAssertFalse(app.buttons["正在思考"].exists)
    }

    @MainActor
    func testProviderListShowsModelAndAddressOnSeparateLines() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat"]
        app.launch()
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.settings"].tap()
        app.buttons["settings.providers"].tap()
        XCTAssertTrue(app.staticTexts["UI Test Provider"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["ui-test-model\nhttps://example.invalid/v1"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Provider model and API on separate lines"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testAssistantDetailsAndTools() {
        let app = launch()
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.assistants"].tap()
        let card = app.cells["assistantCard.default-assistant"]
        XCTAssertTrue(card.waitForExistence(timeout:4))
        card.tap()
        XCTAssertTrue(app.buttons["assistant.基础设定"].waitForExistence(timeout:4))
        capture(app,"Assistant detail")
        app.buttons["assistant.赋能工具"].tap()
        XCTAssertTrue(app.navigationBars["赋能工具"].waitForExistence(timeout:4))
        capture(app,"Tools")
    }

    @MainActor
    func testAssistantPromptTemplateAndSettings() {
        let app = launch()
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.assistants"].tap()
        app.cells["assistantCard.default-assistant"].tap()
        app.buttons["assistant.提示词"].tap()
        let template = app.textViews["assistant.messageTemplate"]
        XCTAssertTrue(template.waitForExistence(timeout:4))
        XCTAssertEqual(template.value as? String,"{{ message }}")
        capture(app,"Prompt")
        template.tap()
        template.typeText(" demo")
        app.navigationBars.buttons["保存"].tap()
        app.buttons["assistant.提示词"].tap()
        XCTAssertTrue(template.waitForExistence(timeout:4))
        XCTAssertTrue((template.value as? String)?.contains("demo") == true)
    }

    @MainActor
    func testBackupCanBeFoundFromSettings() {
        let app = launch()
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.settings"].tap()
        let search = app.descendants(matching:.any)["settings.search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout:4))
        search.tap()
        search.typeText("backup")
        app.buttons["settings.backup"].tap()
        XCTAssertTrue(app.buttons["backup.android"].waitForExistence(timeout:4))
        capture(app,"Backup")
    }

    @MainActor
    func testNewInstallCanReachProviderEditor() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--unconfigured"]
        app.launch()
        XCTAssertTrue(app.buttons["chat.model"].waitForExistence(timeout:5))
        app.buttons["chat.model"].tap()
        XCTAssertTrue(app.buttons["models.settings"].waitForExistence(timeout:4))
        app.buttons["models.settings"].tap()
        app.buttons["providers.add"].tap()
        XCTAssertTrue(app.textFields["provider.name"].waitForExistence(timeout:5))
        XCTAssertTrue(app.buttons["Claude"].exists)
        app.buttons["Google"].tap()
        capture(app,"Provider editor")
        XCTAssertTrue(app.buttons["Google"].isSelected)
        for (field, value) in [("name","Demo"),("url","https://example.invalid/v1"),("model","demo-model")] {
            let entry = app.textFields["provider." + field]
            entry.tap()
            entry.typeText(value)
        }
        app.navigationBars.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["demo-model\nhttps://example.invalid/v1"].waitForExistence(timeout:5))
        app.staticTexts["Demo"].tap()
        XCTAssertTrue(app.buttons["Google"].waitForExistence(timeout:4))
        XCTAssertTrue(app.buttons["Google"].isSelected)
        XCTAssertEqual(app.textFields["provider.model"].value as? String, "demo-model")
    }

    @MainActor
    func testModelSettings() {
        let app = launch()
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.settings"].tap()
        app.buttons["settings.model"].tap()
        XCTAssertTrue(app.buttons["modelSetting.quick"].waitForExistence(timeout:4))
        XCTAssertTrue(app.buttons["modelSetting.ocr"].exists)
        capture(app,"Model settings")
    }

    @MainActor
    func testRichReply() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat","--sample-thread","--rich-reply"]
        app.launch()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout:12))
        XCTAssertTrue(app.webViews.firstMatch.staticTexts["勾股定理"].waitForExistence(timeout:5))
        capture(app,"Rich reply")
    }

    @MainActor
    func testSuccessStreamInChat() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat","--sample-stream"]
        app.launch()
        let input = app.textViews["chat.composer"]
        XCTAssertTrue(input.waitForExistence(timeout:5))
        input.tap()
        input.typeText("hello")
        app.buttons["chat.send"].tap()
        let message = app.textViews["message.body.assistant"].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout:8))
        XCTAssertEqual(message.value as? String,"收到消息")
        XCTAssertFalse(app.staticTexts["正在思考"].exists)
        XCTAssertTrue(app.buttons["思考过程"].exists)
        XCTAssertTrue(app.staticTexts["Tokens: 16"].exists)
        capture(app,"Stream success")
    }

    @MainActor
    func testImageStudioNavigation() {
        let app = launch()
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.studio"].tap()
        XCTAssertTrue(app.textViews["studio.prompt"].waitForExistence(timeout:5))
        capture(app,"Image studio")
        app.buttons["studio.tab.1"].tap()
        XCTAssertTrue(app.navigationBars["相册"].waitForExistence(timeout:3))
        app.buttons["studio.tab.2"].tap()
        XCTAssertTrue(app.navigationBars["空间"].waitForExistence(timeout:3))
    }

    @MainActor
    func testHistoryPinAndSearch() {
        let app = launch(true)
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.history"].tap()
        XCTAssertTrue(app.tables.cells.firstMatch.waitForExistence(timeout:4))
        app.buttons["置顶"].firstMatch.tap()
        XCTAssertTrue(app.buttons["取消置顶"].firstMatch.waitForExistence(timeout:4))
        capture(app,"History")
        app.buttons["搜索消息"].tap()
        let search = app.descendants(matching:.any)["search.query"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout:4))
        search.tap()
        search.typeText("东京")
        XCTAssertTrue(app.tables.cells.firstMatch.waitForExistence(timeout:4))
        capture(app,"Search")
        app.tables.cells.firstMatch.tap()
        XCTAssertTrue(app.textViews["chat.composer"].waitForExistence(timeout:4))
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let app = XCUIApplication()
            app.launchArguments = ["--ui-testing-chat"]
            app.launch()
        }
    }
}
