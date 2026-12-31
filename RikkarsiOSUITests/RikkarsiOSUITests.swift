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
    private func openSettingsFromDrawer(_ app: XCUIApplication) {
        let settings = app.buttons["drawer.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        // The drawer closes before the navigation controller pushes Settings.
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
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
        XCTAssertTrue(app.tabBars.firstMatch.exists)
        XCTAssertTrue(app.buttons["welcome.starter.0"].exists)
        XCTAssertTrue(app.staticTexts["新聊天"].exists)
        capture(app,"New chat")
        app.buttons["chat.drawer"].tap()
        XCTAssertTrue(app.buttons["drawer.settings"].waitForExistence(timeout:3))
        capture(app,"Chat drawer")
        openSettingsFromDrawer(app)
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
        openSettingsFromDrawer(app)
        let providers = app.buttons["settings.providers"]
        XCTAssertTrue(providers.waitForExistence(timeout: 5))
        providers.tap()
        XCTAssertTrue(app.navigationBars["提供商"].waitForExistence(timeout: 5))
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
        app.tabBars.buttons["tab.assistants"].tap()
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
        app.tabBars.buttons["tab.assistants"].tap()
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
        openSettingsFromDrawer(app)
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
        // The model sheet dismisses before the provider list is pushed.
        XCTAssertTrue(app.navigationBars["提供商"].waitForExistence(timeout: 5))
        let add = app.navigationBars.buttons["providers.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.textFields["provider.name"].waitForExistence(timeout:5))
        app.buttons["provider.preset"].tap()
        app.buttons["自定义服务"].firstMatch.tap()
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
        openSettingsFromDrawer(app)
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
        XCTAssertTrue(app.navigationBars["收藏"].waitForExistence(timeout:3))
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

extension RikkarsiOSUITests {
    @MainActor private func library() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--sample-thread", "--library"]
        app.launch()
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.history"].tap()
        XCTAssertTrue(app.cells["history.thread.sample-thread"].waitForExistence(timeout: 6))
        return app
    }

    @MainActor func testBatchArchiveTrashRestoreAndPurge() {
        let app = library()
        let scope = app.segmentedControls["history.scope"]
        let select = app.navigationBars.buttons["history.select"]
        let first = app.cells["history.thread.sample-thread"]
        select.tap()
        app.navigationBars.buttons["全选"].tap()
        capture(app, "Selected conversations")
        app.buttons["history.action.归档"].tap()
        XCTAssertTrue(app.staticTexts["暂无会话"].waitForExistence(timeout: 4))
        scope.buttons["已归档"].tap()
        XCTAssertEqual(app.cells.count, 2)
        select.tap()
        first.tap()
        app.buttons["history.action.回收站"].tap()
        app.alerts.buttons["移入回收站"].tap()
        XCTAssertTrue(app.cells["history.thread.sample-second"].waitForExistence(timeout: 4))
        XCTAssertFalse(first.exists)
        scope.buttons["回收站"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        capture(app, "Trash")
        app.navigationBars.buttons["清空"].tap()
        app.alerts.buttons["取消"].tap()
        first.buttons["恢复"].tap()
        XCTAssertTrue(app.staticTexts["回收站为空"].waitForExistence(timeout: 4))
        scope.buttons["已归档"].tap()
        XCTAssertTrue(first.exists)
        select.tap()
        app.navigationBars.buttons["全选"].tap()
        app.buttons["history.action.回收站"].tap()
        app.alerts.buttons["移入回收站"].tap()
        scope.buttons["回收站"].tap()
        XCTAssertEqual(app.cells.count, 2)
        app.navigationBars.buttons["清空"].tap()
        app.alerts.buttons["永久删除"].tap()
        XCTAssertTrue(app.staticTexts["回收站为空"].waitForExistence(timeout: 4))
    }

    @MainActor func testCombinedSearchFilters() {
        let app = library()
        app.buttons["搜索消息"].tap()
        let field = app.descendants(matching: .any)["search.query"].firstMatch
        field.tap()
        field.typeText("东京")
        XCTAssertTrue(app.staticTexts["3 条"].waitForExistence(timeout: 6))
        app.segmentedControls.buttons["当前会话"].tap()
        XCTAssertTrue(app.staticTexts["2 条"].waitForExistence(timeout: 4))
        app.buttons["search.role"].tap()
        app.buttons["我的消息"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["1 条"].waitForExistence(timeout: 4))
        app.buttons["search.favorite"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '没有匹配'")).firstMatch.waitForExistence(timeout: 4))
        app.segmentedControls.buttons["所有助手"].tap()
        app.buttons["search.role"].tap()
        app.buttons["助手回复"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["1 条"].waitForExistence(timeout: 4))
        capture(app, "Favorite search")
        app.tables.cells.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["京都旅行"].waitForExistence(timeout: 5))
    }
}

extension RikkarsiOSUITests {
    @MainActor func testFolderSelectionOnlyAffectsVisibleConversations() {
        let app = library()
        let first = app.cells["history.thread.sample-thread"]
        let other = app.cells["history.thread.sample-second"]
        let select = app.navigationBars.buttons["history.select"]
        select.tap()
        first.tap()
        app.buttons["history.action.移动"].tap()
        app.buttons["新建文件夹…"].tap()
        let alert = app.alerts["新建文件夹"]
        alert.textFields.firstMatch.typeText("Trip")
        alert.buttons["保存"].tap()
        app.navigationBars.buttons["文件夹"].tap()
        app.buttons["Trip"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        XCTAssertFalse(other.exists)
        select.tap()
        app.navigationBars.buttons["全选"].tap()
        app.buttons["history.action.归档"].tap()
        XCTAssertTrue(app.staticTexts["暂无会话"].waitForExistence(timeout: 4))
        app.navigationBars.buttons["文件夹"].tap()
        app.buttons["全部会话"].tap()
        XCTAssertTrue(other.waitForExistence(timeout: 4))
        XCTAssertFalse(first.exists)
    }
}

extension RikkarsiOSUITests {
    @MainActor func testWorkspaceKeepsDraftAndStartsAssistant() {
        let app = launch()
        app.buttons["welcome.next"].tap()
        XCTAssertTrue(app.buttons["中英互译"].exists)
        app.buttons["welcome.starter.0"].tap()
        let input = app.textViews["chat.composer"]
        XCTAssertTrue((input.value as? String)?.contains("翻译") == true)
        app.buttons["chat.hideKeyboard"].tap()
        app.tabBars.buttons["tab.tools"].tap()
        XCTAssertTrue(app.buttons["tools.compare"].waitForExistence(timeout: 4))
        capture(app, "Tools home")
        app.tabBars.buttons["tab.assistants"].tap()
        let start = app.buttons["assistant.start.default-assistant"]
        XCTAssertTrue(start.waitForExistence(timeout: 4))
        capture(app, "Assistant home")
        start.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        XCTAssertTrue((input.value as? String)?.contains("翻译") == true)
    }

    @MainActor func testLibraryDraftFilterAndReturnToThread() {
        let app = launch(true)
        let input = app.textViews["chat.composer"]
        input.tap()
        input.typeText("later")
        app.buttons["chat.hideKeyboard"].tap()
        app.tabBars.buttons["tab.library"].tap()
        let drafts = app.buttons["library.drafts"]
        XCTAssertTrue(drafts.waitForExistence(timeout: 4))
        capture(app, "Library")
        drafts.tap()
        let thread = app.cells["history.thread.sample-thread"]
        XCTAssertTrue(thread.waitForExistence(timeout: 4))
        thread.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        XCTAssertEqual(input.value as? String, "later")
    }

    @MainActor func testCompareAndContinueOnSelectedModel() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--sample-stream", "--compare"]
        app.launch()
        let compare = app.buttons["welcome.compare"]
        XCTAssertTrue(compare.waitForExistence(timeout: 6))
        compare.tap()
        app.buttons["compare.add"].tap()
        let second = app.cells["model.deepseek-chat"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        second.tap()
        XCTAssertTrue(app.buttons["compare.model.1"].waitForExistence(timeout: 5))
        let input = app.textViews["compare.prompt"]
        input.tap()
        input.typeText("hello")
        let submit = app.buttons["compare.submit"]
        if !submit.isHittable { app.swipeUp() }
        submit.tap()
        let chosen = app.buttons["compare.continue.1"]
        XCTAssertTrue(chosen.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["compare.continue.0"].waitForExistence(timeout: 4))
        if !chosen.isHittable { app.swipeUp() }
        capture(app, "Compare answers")
        chosen.tap()
        let reply = app.textViews["message.body.assistant"].firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        XCTAssertEqual(reply.value as? String, "收到消息")
        XCTAssertTrue((app.buttons["chat.model"].value as? String)?.contains("deepseek-chat") == true)
        XCTAssertEqual(app.textViews.matching(identifier: "message.body.user").count, 1)
        XCTAssertEqual(app.textViews.matching(identifier: "message.body.assistant").count, 1)
    }
}

extension RikkarsiOSUITests {
    @MainActor func testCreateAssistantFromTemplate() {
        let app = launch()
        app.tabBars.buttons["tab.assistants"].tap()
        let template = app.cells["assistant.template.文字编辑"]
        XCTAssertTrue(template.waitForExistence(timeout: 5))
        template.tap()
        let save = app.navigationBars.buttons["保存"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        let start = app.buttons["与文字编辑对话"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.textViews["chat.composer"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH '文字编辑'")).firstMatch.exists)
    }
}

extension RikkarsiOSUITests {
    @MainActor func testImageChatAndAlbum() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--image-model"]
        app.launch()
        XCTAssertTrue(app.buttons["chat.imageOptions"].waitForExistence(timeout: 6))
        capture(app, "Image chat")
        app.buttons["chat.imageOptions"].tap()
        app.buttons["settings.ratio.9:16"].tap()
        app.buttons["studio.settings.done"].tap()
        XCTAssertTrue(app.staticTexts["图像生成 · 9:16 · 1 张"].waitForExistence(timeout: 4))
        app.buttons["studio.idea.1"].tap()
        app.buttons["chat.send"].tap()
        let album = app.buttons["message.album"].firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 8))
        XCTAssertTrue(app.tabBars.buttons["对话"].exists)
        capture(app, "Image result")
        app.buttons["message.image.0"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["查看原图"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        album.tap()
        XCTAssertTrue(app.navigationBars["相册"].waitForExistence(timeout: 4))
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'studio.result.'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 4))
        result.tap()
        app.buttons["用作参考图"].firstMatch.tap()
        XCTAssertTrue(app.buttons["移除参考图 1"].waitForExistence(timeout: 4))
        capture(app, "Image reference")
    }

    @MainActor func testCreationFromDraft() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--image-model"]
        app.launch()
        let draft = app.textViews["chat.composer"]
        XCTAssertTrue(draft.waitForExistence(timeout: 6))
        draft.tap()
        draft.typeText("a blue lake")
        app.buttons["chat.attach"].tap()
        app.buttons["图像创作"].firstMatch.tap()
        let prompt = app.textViews["studio.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertEqual(prompt.value as? String, "a blue lake")
        app.buttons["studio.ratio.1:1"].tap()
        capture(app, "Studio ready")
        app.buttons["studio.send"].tap()
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'studio.result.'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 6))
        result.tap()
        app.buttons["添加到对话"].firstMatch.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        XCTAssertEqual(draft.value as? String, "a blue lake")
        XCTAssertTrue(app.buttons["图片 1"].exists)
    }

    @MainActor func testRecentDrawer() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--sample-thread", "--library"]
        app.launch()
        app.buttons["chat.drawer"].tap()
        XCTAssertTrue(app.cells["drawer.thread.sample-thread"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["drawer.assistants"].exists)
        capture(app, "Recent conversations")
        app.buttons["drawer.filter"].firstMatch.tap()
        app.buttons["仅看草稿"].firstMatch.tap()
        XCTAssertTrue(app.buttons["drawer.filter"].firstMatch.waitForExistence(timeout: 4))
        app.buttons["drawer.filter"].firstMatch.tap()
        app.buttons["全部会话"].firstMatch.tap()
        app.cells["drawer.thread.sample-second"].tap()
        XCTAssertTrue(app.staticTexts["京都旅行"].waitForExistence(timeout: 5))
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.new"].tap()
        XCTAssertTrue(app.staticTexts["新聊天"].waitForExistence(timeout: 5))
    }
}

extension RikkarsiOSUITests {
    @MainActor func testShenwenSetupAndImageSelection() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--unconfigured"]
        app.launch()
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.studio"].tap()
        app.buttons["studio.setup"].tap()
        app.buttons["studio.providers"].tap()
        app.navigationBars.buttons["providers.add"].tap()
        app.buttons["provider.preset"].tap()
        app.buttons["神稳 AI"].firstMatch.tap()
        XCTAssertEqual(app.textFields["provider.url"].value as? String, "https://api.shenwenai.com/v1")
        let model = app.textFields["provider.model"]
        model.tap()
        model.typeText("grok-imagine-image")
        app.navigationBars.buttons["保存"].tap()
        XCTAssertTrue(app.navigationBars["提供商"].waitForExistence(timeout: 6))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let option = app.buttons["studio.model.grok-imagine-image"]
        XCTAssertTrue(option.waitForExistence(timeout: 6))
        capture(app, "Image services")
        option.tap()
        XCTAssertTrue(app.buttons["studio.ratio.9:16"].waitForExistence(timeout: 4))
        app.buttons["studio.ratio.9:16"].tap()
        XCTAssertTrue(app.buttons["studio.ratio.9:16"].isSelected)
        capture(app, "Grok image studio")
    }
}

extension RikkarsiOSUITests {
    @MainActor func testImageChannelCorrectionKeepsTurnAndRequiresExplicitSend() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--wrong-channel"]
        app.launch()
        let featured = app.buttons["studio.featured"]
        XCTAssertTrue(featured.waitForExistence(timeout: 8))
        featured.tap()
        app.buttons["chat.send"].tap()
        let change = app.buttons["channel.switch"]
        XCTAssertTrue(change.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["模型与密钥不匹配"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        capture(app, "Channel recovery")
        change.tap()
        let generate = app.buttons["channel.generate"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        XCTAssertTrue((app.buttons["chat.model"].value as? String)?.contains("gpt-image-2") == true)
        XCTAssertFalse(app.buttons["message.image.0"].exists)
        generate.tap()
        XCTAssertTrue(app.buttons["message.remix"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.textViews.matching(identifier: "message.body.user").count, 1)
        XCTAssertTrue(app.tabBars.buttons["对话"].exists)
        capture(app, "Recovered image")
        app.buttons["message.remix"].tap()
        XCTAssertTrue(app.buttons["移除参考图 1"].waitForExistence(timeout: 6))
    }

    @MainActor func testStudioChannelCorrectionAndRouting() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--wrong-channel"]
        app.launch()
        let open = app.buttons["welcome.studio"]
        XCTAssertTrue(open.waitForExistence(timeout: 6))
        if !open.isHittable { app.swipeUp() }
        open.tap()
        app.buttons["studio.featured"].tap()
        let prompt = app.textViews["studio.prompt"]
        let original = prompt.value as? String
        app.buttons["studio.send"].tap()
        XCTAssertTrue(app.buttons["channel.switch"].waitForExistence(timeout: 6))
        app.buttons["channel.switch"].tap()
        XCTAssertEqual(prompt.value as? String, original)
        XCTAssertTrue(app.buttons["studio.send"].isEnabled)
        app.buttons["studio.settings"].tap()
        let route = app.buttons["studio.route"]
        XCTAssertTrue(route.waitForExistence(timeout: 5))
        route.tap()
        capture(app, "Image channels")
        app.buttons["OpenAI Images"].firstMatch.tap()
        app.buttons["studio.settings.done"].tap()
        app.buttons["studio.send"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'studio.result.'")).firstMatch.waitForExistence(timeout: 15))
    }

    @MainActor func testModelTypeFilter() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--wrong-channel"]
        app.launch()
        app.buttons["chat.model"].tap()
        let scope = app.segmentedControls["models.scope"]
        scope.buttons["图片生成"].tap()
        XCTAssertTrue(app.cells["model.gpt-image-2"].exists)
        XCTAssertFalse(app.cells["model.gpt-4.1"].exists)
        capture(app, "Image filter")
        scope.buttons["聊天"].tap()
        XCTAssertFalse(app.cells["model.gpt-image-2"].exists)
        app.cells["model.gpt-4.1"].tap()
        XCTAssertTrue(app.buttons["chat.search"].waitForExistence(timeout: 5))
    }
}

extension RikkarsiOSUITests {
    @MainActor func testLongPromptExpandsAndCollapses() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--sample-thread", "--long-prompt"]
        app.launch()
        let toggle = app.buttons["message.expand"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        let message = app.textViews.matching(identifier: "message.body.user").element(boundBy: 1)
        let height = message.frame.height
        toggle.tap()
        XCTAssertGreaterThan(message.frame.height, height)
        if !toggle.isHittable { app.swipeUp() }
        toggle.tap()
        XCTAssertEqual(message.frame.height, height, accuracy: 2)
    }
}

extension RikkarsiOSUITests {
    @MainActor private func openTestAlbum() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--album-samples"]
        app.launch()
        let library = app.buttons["tab.library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 8))
        library.tap()
        app.buttons["library.album"].tap()
        XCTAssertTrue(app.buttons["studio.select"].waitForExistence(timeout: 6))
        return app
    }

    @MainActor func testArtworkRecipeReturnsToDraft() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-chat", "--image-model"]
        app.launch()
        app.buttons["chat.drawer"].tap()
        app.buttons["drawer.studio"].tap()
        app.scrollViews["studio.inspiration"].buttons["studio.featured"].tap()
        let prompt = app.textViews["studio.prompt"]
        let original = prompt.value as? String
        XCTAssertFalse(original?.isEmpty ?? true)
        app.buttons["studio.ratio.9:16"].tap()
        app.buttons["studio.send"].tap()
        let works = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'studio.result.'"))
        XCTAssertTrue(works.firstMatch.waitForExistence(timeout: 8))
        app.buttons["studio.ratio.1:1"].tap()
        works.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["artwork.pixels"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["artwork.pixels"].label.contains("×"))
        XCTAssertEqual(app.staticTexts["artwork.prompt"].label, original)
        let favorite = app.buttons["artwork.favorite"]
        favorite.tap()
        XCTAssertEqual(favorite.label, "取消收藏")
        capture(app, "V7 Artwork")
        app.buttons["artwork.original"].tap()
        XCTAssertTrue(app.navigationBars["查看原图"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Grok 生图"].exists)
        capture(app, "V7 Recipe")
        app.buttons["artwork.reuse"].tap()
        app.alerts.buttons["填入创作页"].tap()
        XCTAssertTrue(app.buttons["studio.recipe"].waitForExistence(timeout: 4))
        XCTAssertEqual(prompt.value as? String, original)
        XCTAssertTrue(app.buttons["studio.ratio.9:16"].isSelected)
        XCTAssertEqual(works.count, 1)
        capture(app, "V7 Draft")
        app.buttons["studio.settings"].tap()
        XCTAssertTrue(app.staticTexts["本次生成设置"].waitForExistence(timeout: 4))
        app.buttons["studio.settings.done"].tap()
        XCTAssertTrue(app.buttons["studio.recipe"].waitForExistence(timeout: 4))
        app.buttons["studio.recipe"].tap()
        XCTAssertTrue(app.buttons["studio.ratio.1:1"].isSelected)
    }

    @MainActor func testStudioBackupAndLegacyArtwork() {
        let app = openTestAlbum()
        let work = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'studio.result.'")).firstMatch
        work.tap()
        XCTAssertTrue(app.buttons["artwork.usePrompt"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["artwork.reuse"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["创作菜单"].tap()
        app.buttons["创作备份"].firstMatch.tap()
        let count = app.staticTexts["backup.studio.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertTrue(count.label.hasPrefix("4 张作品"))
        XCTAssertTrue(app.buttons["backup.studio.import"].exists)
        capture(app, "V7 Backup")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["studio.select"].tap()
        XCTAssertFalse(app.buttons["studio.batch.backup"].isEnabled)
        work.tap()
        app.buttons["studio.batch.backup"].tap()
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertTrue(count.label.hasPrefix("1 张作品"))
        XCTAssertFalse(app.buttons["backup.studio.import"].exists)
        app.buttons["backup.studio.export"].tap()
        XCTAssertTrue(app.alerts["备份 1 张作品？"].waitForExistence(timeout: 4))
        app.alerts.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["backup.studio.export"].isEnabled)
    }

    @MainActor func testStudioGroupedSearchAndBatchFavorites() {
        let app = openTestAlbum()
        let count = app.staticTexts["studio.count"]
        XCTAssertEqual(count.label, "4 张图片")
        capture(app, "Studio album")
        app.buttons["studio.group"].tap()
        XCTAssertTrue(app.staticTexts["山湖与帆船"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts.matching(identifier: "山湖与帆船").count, 1)
        capture(app, "Studio grouped")
        app.buttons["搜索图片"].tap()
        let field = app.descendants(matching: .any)["studio.search"].firstMatch
        field.tap()
        field.typeText("grok 山湖")
        XCTAssertEqual(count.label, "找到 2 张")
        app.buttons["studio.select"].tap()
        XCTAssertFalse(app.buttons["studio.batch.favorite"].isEnabled)
        app.buttons["studio.selectAll"].tap()
        XCTAssertEqual(count.label, "已选 2 / 2 张")
        capture(app, "Studio selection")
        app.buttons["studio.batch.favorite"].tap()
        XCTAssertTrue(app.buttons["studio.select"].waitForExistence(timeout: 4))
        app.buttons["studio.tab.2"].tap()
        XCTAssertEqual(count.label, "2 张图片")
        XCTAssertFalse(field.exists)
        app.buttons["studio.select"].tap()
        let image = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'studio.result.'")).firstMatch
        image.tap()
        XCTAssertEqual(count.label, "已选 1 / 2 张")
        app.buttons["studio.batch.favorite"].tap()
        XCTAssertTrue(app.buttons["studio.select"].waitForExistence(timeout: 4))
        XCTAssertEqual(count.label, "1 张图片")
    }

    @MainActor func testStudioFilteredTrashOnlyAffectsConfirmedImages() {
        let app = openTestAlbum()
        let count = app.staticTexts["studio.count"]
        app.buttons["studio.select"].tap()
        app.buttons["studio.selectAll"].tap()
        app.buttons["studio.batch.trash"].tap()
        app.alerts.buttons["移至回收站"].tap()
        XCTAssertTrue(app.staticTexts["暂无生成的图片"].waitForExistence(timeout: 4))
        app.buttons["创作菜单"].tap()
        app.buttons["回收站"].firstMatch.tap()
        XCTAssertTrue(app.buttons["studio.emptyTrash"].waitForExistence(timeout: 4))
        app.buttons["搜索图片"].tap()
        let search = app.descendants(matching: .any)["studio.search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["studio.emptyTrash"].exists)
        search.tap()
        search.typeText("grok")
        XCTAssertEqual(count.label, "找到 2 张")
        XCTAssertFalse(app.buttons["studio.emptyTrash"].exists)
        app.buttons["studio.select"].tap()
        app.buttons["studio.selectAll"].tap()
        app.buttons["studio.batch.purge"].tap()
        XCTAssertTrue(app.alerts["永久删除 2 张图片？"].waitForExistence(timeout: 3))
        app.alerts.buttons["取消"].tap()
        XCTAssertEqual(count.label, "已选 2 / 2 张")
        app.buttons["studio.batch.purge"].tap()
        app.alerts.buttons["永久删除"].tap()
        XCTAssertTrue(app.staticTexts["没有匹配的图片"].waitForExistence(timeout: 4))
        app.buttons["搜索图片"].tap()
        XCTAssertEqual(count.label, "2 张图片")
        app.buttons["studio.select"].tap()
        app.buttons["studio.selectAll"].tap()
        app.buttons["studio.batch.restore"].tap()
        XCTAssertTrue(app.staticTexts["回收站为空"].waitForExistence(timeout: 4))
        app.buttons["studio.tab.1"].tap()
        XCTAssertEqual(count.label, "2 张图片")
    }
}
