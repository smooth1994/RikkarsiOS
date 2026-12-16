# RikkaRs iOS 重建与验收记录

更新于 2026 年 12 月 16 日。对照 Android 工作树的 Compose 页面、中文资源、请求处理和 Room 实体。参考提交为 b915f76。iOS 旧版源码保留在本地分支 backup/before-android-rebuild-4434695。该分支只保存源码，不含用户数据。

## 运行与检查

使用 Xcode 打开 [RikkarsiOS.xcworkspace](RikkarsiOS.xcworkspace)，选择 RikkarsiOS scheme。最低部署版本为 iOS 17.0。Swift、UIKit、SnapKit、WCDB.swift 和 IQKeyboardManagerSwift 通过现有工程与 CocoaPods 配置运行。聊天页使用系统键盘布局引导，避免输入框被重复抬升。

1. 启动进入新聊天。点击左下角模型图标，在模型面板右上角配置提供商。也可以从左侧抽屉进入设置和提供商。
2. 选择 OpenAI 兼容、Claude 或 Google，填写名称、API 根地址、模型 ID 和服务所需的密钥。返回聊天后核对标题下的助手、模型和提供商。已有会话使用自己选定的模型。绑定模型的助手优先使用自己的设置。
3. 点击加号打开附件和对话工具。左侧抽屉提供历史、搜索、助手、收藏、统计、创作和设置。右侧抽屉提供上下文预览、记忆表、会话提示词、压缩、分支和导出。
4. 长按模型可调整显示名和能力标签。长按会话可置顶、改名、移入文件夹或归档。消息的更多菜单用于编辑、收藏、隐藏、分享和删除。

## 重要差异与数据范围

- 当前重建覆盖主要操作路径。页面对照表中的文件表示功能落点，多个 Android 页面可能合并到一个 iOS 入口。尚未逐像素验收，也未完成全部工作流。
- 颜色默认选用 Android 内置樱花粉，可在偏好设置中换成另外六套配色。字体、系统图标、返回手势、键盘、相册与文件选择器使用 iOS 控件。部分二级页面保留了原生列表和弹窗。
- [请求协议](RikkarsiOS/Features/Providers/ProviderProtocol.swift) 支持三种协议的流式与非流式回复、工具和用量解析。OpenAI 兼容路径采用 Chat Completions。服务端可能自行路由模型，客户端只能记录选择值和服务返回值，无法根据模型自述核实后端。Google 原生搜索与函数工具当前互斥。尚未覆盖 Responses、Vertex 和所有厂商自定义参数。
- [消息渲染](RikkarsiOS/Features/Chat/RichReply.swift) 在本地加载 KaTeX、Mermaid、Marked 和 DOMPurify。普通文本用原生 Markdown 样式。复杂内容在 WebKit 完成排版前显示文本。长会话会重建消息视图，性能仍需大样本测试。
- 自动压缩默认关闭。启用后根据估算的文本 Token 数和保留条数决定是否请求压缩模型，长文本可能分段发出多个请求。聊天建议需要单独启用。iOS 只申请有限后台执行时间，授权后可在后台回复完成时发出不带正文的本地通知。
- 模型 API Key 使用钥匙串。请求头、请求体和聊天内容依旧保存在本机，手动填写的自定义字段可能含敏感信息。提供商二维码使用 Android 的 ai-provider:v1 格式，配置交换不复制密钥或自定义请求头体。URL 的查询、登录信息及片段会被移除。路径或文本本身如含私密数据，请在分享前检查。

## 数据备份与跨平台迁移

从设置进入数据备份。导入会先预览数量并要求确认，已有会话和助手按标识跳过。新增服务地址使用新的本地标识，导入后需要单独配置凭据。

| 格式 | 支持内容 | 边界 |
| --- | --- | --- |
| iOS 本地 JSON | 会话和内嵌附件、消息版本、标签、置顶、摘要、助手、提供商和模型清单、技能、记忆、结构化文档与修订 | 明文文件。排除密钥、自定义请求头体、MCP、工作区授权、独立图库、头像、会话背景和大部分偏好 |
| [Android ZIP 导入](RikkarsiOS/Core/AndroidImport.swift) | 从 settings.json 读取支持的模型和助手配置。从 rikka_hub.db 读取会话、消息版本、已选版本、思考、翻译、用量、隐藏、收藏、文件夹、标签与普通记忆 | 适用于使用 message_node 表的当前数据库结构。Android 附件和工具内容用文本标记保留。未恢复上传目录、图库、结构化记忆、技能包、外部授权及脚本。只读导入，未实现反向生成 Android 备份 |
| [ZIP 读取](RikkarsiOS/Core/AndroidArchive.swift) | 读取指定条目并校验 CRC，支持存储和 Deflate | 不支持加密包、ZIP64 和分卷。配置上限 16 MiB，数据库上限 256 MiB。大批量写入时界面可能短暂停顿 |

## 验证范围

- 隔离的 iPhone 17 模拟器使用 iOS 27.2，41 项单元测试和 15 项界面测试全部通过，失败和跳过均为 0。另完成通用 iOS 设备 arm64 Release 构建，产物的最低系统版本为 17.0，未签名。本机没有 iOS 17 运行时，未验证企业签名分发。
- 在独立 iPhone SE 第三代模拟器上使用 iOS 26.1 启动旧表结构的合成数据库。WCDB 自动新增列后，原有提供商、默认助手、会话与消息仍在，数据库完整性检查通过。未对用户的实际数据库执行升级。
- [单元测试](RikkarsiOSTests/RikkarsiOSTests.swift) 覆盖 WCDB 操作、版本和分支、上下文、流式与非流式、模型优先级、工具、压缩、队列、备份和渲染。Android ZIP 测试使用[合成数据生成器](RikkarsiOSTests/Fixtures/make_android_sample.py)及其生成的样本，不包含用户数据。
- [界面测试](RikkarsiOSUITests/RikkarsiOSUITests.swift) 覆盖启动、抽屉、设置、助手提示词、模型与提供商、附件、历史、搜索、收藏、图片创作、备份入口、键盘、发送成功和失败后重试。模拟服务使用本地 URLProtocol 和保留域名。未发起实际模型计费请求。
- 仍需 Android 实机并排比对、真实备份兼容测试、真实大规模 iOS 数据升级验证、相机与语音权限、后台系统暂停、远程 MCP、真实模型和图像服务联调。Android SDK 在当前工作区所指的位置不可用。
- 执行自动化测试可在工作区选用一个独立模拟器后按 Command-U。界面测试的启动参数仅用于 Debug 环境，数据写入独立测试数据库。请勿用日常资料做破坏性测试。

## Android 页面逐项对照

页面范围为 app/src/main/java/me/rerere/rikkahub/ui/pages 下的 66 个以 Page.kt 结尾的文件。组件、服务、权限与后台任务还需单独核对。

<!-- pages -->

| Android 页面 | iOS 实现 | 当前范围与差异 |
| --- | --- | --- |
| assistant/AssistantPage.kt | [AssistantList.swift](RikkarsiOS/Base/AssistantList.swift) | 搜索、使用中和归档、标签筛选、记忆数量、复制和删除 |
| assistant/detail/AssistantBasicPage.kt | [AssistantList.swift](RikkarsiOS/Base/AssistantList.swift) | 绑定模型、采样、上下文、自动压缩、流式开关、联网、标签和最大 Token 数 |
| assistant/detail/AssistantDetailPage.kt | [AssistantDetail.swift](RikkarsiOS/Base/AssistantDetail.swift) | 助手概览及分类入口 |
| assistant/detail/AssistantExperimentsPage.kt | 待迁移 | 未迁移实验开关、脚本钩子或多变量状态系统 |
| assistant/detail/AssistantExtensionsPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 快捷消息、预设、技能等共用扩展管理，缺少助手独立世界书与正则规则 |
| assistant/detail/AssistantHooksPage.kt | 待迁移 | 未迁移实验开关、脚本钩子或多变量状态系统 |
| assistant/detail/AssistantLocalToolPage.kt | [AssistantDetail.swift](RikkarsiOS/Base/AssistantDetail.swift) | 助手工具开关、文件和日历授权。缺少每项工具的完整权限策略 |
| assistant/detail/AssistantMcpPage.kt | [AssistantDetail.swift](RikkarsiOS/Base/AssistantDetail.swift) | 按助手选择启用的服务器 |
| assistant/detail/AssistantMemoryPage.kt | [NativeExtensions.swift](RikkarsiOS/Features/Extensions/NativeExtensions.swift) | 助手与全局记忆、归档和结构化记忆，缺少语义索引 |
| assistant/detail/AssistantMemoryTableDocumentEditorPage.kt | [NativeExtensions.swift](RikkarsiOS/Features/Extensions/NativeExtensions.swift) | 编辑 JSON、校验结构及修订号 |
| assistant/detail/AssistantMemoryTableRevisionHistoryPage.kt | [MemoryRevisions.swift](RikkarsiOS/Features/Extensions/MemoryRevisions.swift) | 查看和恢复历史版本 |
| assistant/detail/AssistantMemoryTableTrashPage.kt | [NativeExtensions.swift](RikkarsiOS/Features/Extensions/NativeExtensions.swift) | 文档删除、回收站和恢复 |
| assistant/detail/AssistantPromptPage.kt | [AssistantDetail.swift](RikkarsiOS/Base/AssistantDetail.swift) | 系统提示、变量与消息模板。仅支持常用变量替换，不执行 Pebble 语句 |
| assistant/detail/AssistantRequestPage.kt | [AssistantDetail.swift](RikkarsiOS/Base/AssistantDetail.swift) | 独立请求头与请求体，按助手和提供商隔离 |
| assistant/detail/AssistantSubagentPage.kt | [AssistantDetail.swift](RikkarsiOS/Base/AssistantDetail.swift) | 可选择接受委派的其他助手 |
| assistant/detail/AssistantSubagentProfilePage.kt | [AgentRuntime.swift](RikkarsiOS/Features/Chat/AgentRuntime.swift) | 复用助手配置，一次委派返回文本。缺少独立档案、多层并发、完整子任务记录 |
| assistant/detail/AssistantToolsPage.kt | [AssistantDetail.swift](RikkarsiOS/Base/AssistantDetail.swift) | 助手工具开关、文件和日历授权。缺少每项工具的完整权限策略 |
| backup/BackupPage.kt | [ChatBackup.swift](RikkarsiOS/Core/ChatBackup.swift) | iOS JSON 导入导出、Android ZIP 部分导入。缺少远程备份和定时任务 |
| chat/ChatPage.kt | [ChatViewController.swift](RikkarsiOS/Features/Chat/ChatViewController.swift) | 双行标题、双侧抽屉、模型、输入栏、队列、消息预览。缺少大屏分栏和完整长会话虚拟化 |
| debug/DebugPage.kt | [NativeExtensions.swift](RikkarsiOS/Features/Extensions/NativeExtensions.swift) | 脱敏诊断，缺少 Android 开发工具 |
| extensions/ExtensionSubagentProfilePage.kt | [AgentRuntime.swift](RikkarsiOS/Features/Chat/AgentRuntime.swift) | 复用助手配置，一次委派返回文本。缺少独立档案、多层并发、完整子任务记录 |
| extensions/ExtensionSubagentsPage.kt | [AgentRuntime.swift](RikkarsiOS/Features/Chat/AgentRuntime.swift) | 复用助手配置，一次委派返回文本。缺少独立档案、多层并发、完整子任务记录 |
| extensions/ExtensionsPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 扩展管理、技能、记忆、工作区、MCP 和日历 |
| extensions/PresetDetailPage.kt | [MaterialSheets.swift](RikkarsiOS/Base/MaterialSheets.swift) | 文本库管理和多行编辑。缺少多段提示编排与完整触发规则 |
| extensions/PromptPage.kt | [MaterialSheets.swift](RikkarsiOS/Base/MaterialSheets.swift) | 文本库管理和多行编辑。缺少多段提示编排与完整触发规则 |
| extensions/QuickMessagesPage.kt | [MaterialSheets.swift](RikkarsiOS/Base/MaterialSheets.swift) | 文本库管理和多行编辑。缺少多段提示编排与完整触发规则 |
| extensions/skills/SkillDetailPage.kt | [NativeExtensions.swift](RikkarsiOS/Features/Extensions/NativeExtensions.swift) | 技能文本导入、编辑、启停和按需加载，缺少目录包管理 |
| extensions/skills/SkillsPage.kt | [NativeExtensions.swift](RikkarsiOS/Features/Extensions/NativeExtensions.swift) | 技能文本导入、编辑、启停和按需加载，缺少目录包管理 |
| extensions/workspace/WorkspaceDetailPage.kt | [NativeExtensions.swift](RikkarsiOS/Features/Extensions/NativeExtensions.swift) | 文件夹授权、文件浏览、文本编辑和基础 Git 状态，缺少完整 Git 操作 |
| extensions/workspace/WorkspaceFileEditorPage.kt | [NativeExtensions.swift](RikkarsiOS/Features/Extensions/NativeExtensions.swift) | 文件夹授权、文件浏览、文本编辑和基础 Git 状态，缺少完整 Git 操作 |
| extensions/workspace/WorkspacePage.kt | [NativeExtensions.swift](RikkarsiOS/Features/Extensions/NativeExtensions.swift) | 文件夹授权、文件浏览、文本编辑和基础 Git 状态，缺少完整 Git 操作 |
| extensions/workspace/WorkspaceTerminalPage.kt | 待迁移 | 未接入 PRoot 或交互式终端 |
| favorite/FavoritePage.kt | [LibraryPages.swift](RikkarsiOS/Features/Home/LibraryPages.swift) | 消息收藏和回到原文。图片收藏在创作内，缺少统一收藏集 |
| history/HistoryPage.kt | [History.swift](RikkarsiOS/Features/Chat/History.swift) | 会话、归档、文件夹、置顶、重命名和删除撤销 |
| imggen/ImgGenPage.kt | [ImageStudio.swift](RikkarsiOS/Features/Chat/ImageStudio.swift) | 生成和参考图编辑、相册、空间、分组与回收站。缺少视频生成和并行任务 |
| log/LogPage.kt | [LibraryPages.swift](RikkarsiOS/Features/Home/LibraryPages.swift) | 最近 100 条请求的模型、响应状态和耗时。缺少原始日志查看 |
| search/SearchPage.kt | [MessageSearch.swift](RikkarsiOS/Features/Chat/MessageSearch.swift) | 当前或全部助手、匹配片段、排序及消息定位，使用内存搜索 |
| setting/ExperimentsPage.kt | 待迁移 | 未迁移实验开关、脚本钩子或多变量状态系统 |
| setting/SemanticMemoryBrowserPage.kt | 待迁移 | 未接入向量记忆配置和语义浏览 |
| setting/SemanticMemorySettingPage.kt | 待迁移 | 未接入向量记忆配置和语义浏览 |
| setting/SettingAboutPage.kt | [LibraryPages.swift](RikkarsiOS/Features/Home/LibraryPages.swift) | 版本与开源许可 |
| setting/SettingClashPage.kt | 待迁移 | 未接入 Clash 和本地 Web 服务 |
| setting/SettingConversationTagsPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 会话标签增删与重命名 |
| setting/SettingDonatePage.kt | 待迁移 | 未接入捐赠页 |
| setting/SettingFilesPage.kt | [LibraryPages.swift](RikkarsiOS/Features/Home/LibraryPages.swift) | 本地消息大小统计和会话跳转。缺少统一文件浏览与清理 |
| setting/SettingMcpPage.kt | [NativeExtensions.swift](RikkarsiOS/Features/Extensions/NativeExtensions.swift) | Streamable HTTP、连接测试、PKCE。动态客户端注册和令牌刷新待补 |
| setting/SettingModelPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 聊天、快速、翻译、建议、压缩、OCR 模型和提示词模板 |
| setting/SettingModelPromptPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 聊天、快速、翻译、建议、压缩、OCR 模型和提示词模板 |
| setting/SettingPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 分类列表及设置搜索 |
| setting/SettingPreferencesGeneralPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 昵称、发送方式、消息显示、自动滚动和朗读等。部分选项仍有差异 |
| setting/SettingPreferencesNetworkPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 可设 User-Agent，未接入 Android 代理和完整网络偏好 |
| setting/SettingPreferencesNotificationPage.kt | [ReplyNotifications.swift](RikkarsiOS/Features/Chat/ReplyNotifications.swift) | 可选后台生成完成提醒。缺少 Android 常驻进度与更新提醒 |
| setting/SettingPreferencesPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 昵称、发送方式、消息显示、自动滚动和朗读等。部分选项仍有差异 |
| setting/SettingPreferencesThemePage.kt | [MaterialTheme.swift](RikkarsiOS/Base/MaterialTheme.swift) | 七套预设的亮暗色。缺少 Android 壁纸取色和自定义主题编辑器 |
| setting/SettingPreferencesUIPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 昵称、发送方式、消息显示、自动滚动和朗读等。部分选项仍有差异 |
| setting/SettingProviderDetailPage.kt | [ProviderSettingsViewController.swift](RikkarsiOS/Features/Providers/ProviderSettingsViewController.swift) | 提供商与模型管理、标签、排序、导入导出。缺少全部内建厂商模板和计费面板 |
| setting/SettingProviderPage.kt | [ProviderSettingsViewController.swift](RikkarsiOS/Features/Providers/ProviderSettingsViewController.swift) | 提供商与模型管理、标签、排序、导入导出。缺少全部内建厂商模板和计费面板 |
| setting/SettingSearchDetailPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 提供商原生联网选项，未覆盖第三方搜索引擎的独立配置 |
| setting/SettingSearchPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 提供商原生联网选项，未覆盖第三方搜索引擎的独立配置 |
| setting/SettingSpeechPage.kt | [SettingsPage.swift](RikkarsiOS/Features/Home/SettingsPage.swift) | 系统听写和朗读语言、语速，第三方语音服务待补 |
| setting/SettingThemePage.kt | [MaterialTheme.swift](RikkarsiOS/Base/MaterialTheme.swift) | 七套预设的亮暗色。缺少 Android 壁纸取色和自定义主题编辑器 |
| setting/SettingWebPage.kt | 待迁移 | 未接入 Clash 和本地 Web 服务 |
| share/handler/ShareHandlerPage.kt | 待迁移 | 已支持向外分享，尚无 iOS 分享扩展接收外部内容 |
| stats/StatsPage.kt | [LibraryPages.swift](RikkarsiOS/Features/Home/LibraryPages.swift) | 本地统计与近 26 周活跃度，尚未覆盖 Android 全部时间范围和指标 |
| translator/TranslatorPage.kt | [LibraryPages.swift](RikkarsiOS/Features/Home/LibraryPages.swift) | 语言切换和翻译模型请求 |
| webview/WebViewPage.kt | 待迁移 | 仅在消息渲染和系统授权中使用网页能力，缺少独立浏览页 |
