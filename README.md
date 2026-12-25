# RikkaRs iOS

RikkaRs 是一款用 Swift 和 UIKit 开发的原生 AI 聊天客户端。你可以接入 OpenAI 兼容服务、Claude 或 Google，为不同助手配置模型和提示词，并在设备上管理会话与记忆。

**最低部署版本为 iOS 15.0**。编译和启动应用无需配置模型密钥。发送消息前，请先准备可用的模型服务、模型 ID 和服务要求的凭据。

## 快速运行

在 macOS 上准备 Xcode、iOS 模拟器和 CocoaPods。项目使用过的构建环境为 Xcode 26.6 和 CocoaPods 1.17.0。依赖版本见 [Podfile.lock](Podfile.lock)。

在包含 [Podfile](Podfile) 的项目根目录执行以下命令。

```bash
pod install
open RikkarsiOS.xcworkspace
```

在 Xcode 中选择 `RikkarsiOS` scheme 和一个 iPhone 模拟器，按 `⌘R` 启动。若使用真机，请先在应用 Target 的 **Signing & Capabilities** 中选择自己的开发团队。

## 发出第一条消息

1. 打开左侧抽屉，进入 **设置 → 提供商 → 添加提供商**。也可以从新聊天左下角的模型面板进入提供商配置。
2. 选择提供商预设，核对自动填入的名称和 API 根地址。使用自定义服务时，手动选择协议并填写地址。输入 API Key，点击 **获取模型列表** 选择默认模型，也可以手动填写模型 ID。按需点击 **测试连接**，确认后会发出一次可能计费的短请求。最后点击 **保存**。

   **高级设置** 默认收起，包含标签、键值对形式的额外请求头和 JSON 附加参数。附加参数也用于图片生成。API Key 请填在独立的密钥栏。温度和 Top P 可在助手编辑页通过滑块调整或恢复默认。
3. 返回聊天页，选择刚配置的模型，核对标题下的助手、模型和提供商。
4. 发送「请只回复 OK」。收到回复后，再尝试附件、工具调用等依赖模型能力的功能。

### API 根地址怎么填

客户端会在根地址后追加请求路径。保留服务要求的版本前缀，省略具体操作路径。例如，服务商给出的完整接口为 `https://example.com/v1/chat/completions` 时，根地址填 `https://example.com/v1`。示例域名仅用于说明格式。

| 协议 | 客户端追加的聊天路径 |
| --- | --- |
| OpenAI 兼容 | `chat/completions` |
| Claude | `messages` |
| Google | 流式使用 `models/{模型 ID}:streamGenerateContent`，非流式使用 `models/{模型 ID}:generateContent` |

具体拼接逻辑见 [ProviderProtocol.swift](RikkarsiOS/Features/Providers/ProviderProtocol.swift)。

## 常用功能

- **左侧抽屉**可查找历史消息、管理助手和收藏。长按会话可置顶、改名、移动到文件夹或归档。
- **右侧抽屉**可预览上下文、查看记忆、调整会话提示词、压缩历史或导出对话。
- **聊天输入区**可添加附件或使用语音输入。应用支持识别图片和 PDF 中的文字，并在回复中显示公式、表格和 Mermaid 图表。

## 2.0.0 会话管理

- **批量整理**　打开左侧抽屉的「聊天历史」，选中「会话」或「已归档」，可先按文件夹筛选。点「选择」后逐条勾选或全选，再归档、移动或移入回收站。全选只作用于当前列表。
- **恢复误删**　在「聊天历史 → 回收站」点会话右侧的恢复按钮，或多选后点「恢复」。原先已归档的会话仍在「已归档」中。生成回复时，请先停止当前任务再移入回收站。
- **清理空间**　回收站没有自动过期时间。确认永久删除或清空后，相关消息、内嵌附件、收藏和草稿会从本机移除。已导出的备份文件不受影响。回收站仍保留助手和提供商关联。
- **查找原文**　在「搜索聊天」输入关键词，选择所有助手、当前助手或当前会话。消息类型和「仅收藏」可以组合使用。点按命中项会跳到原文。尚未保存的新聊天无法限定当前会话。
- **升级与备份**　从 1.0.0 升级会在原数据库中新增回收站表，无需重新导入。回收站里的会话不出现在搜索、收藏列表和新导出的 JSON 中。导入旧备份不会自动恢复同一 ID 的已删除会话，请在回收站中恢复。

## 数据、密钥与权限

会话和提供商配置使用 WCDB 存储。提供商的 API Key 单独保存在系统钥匙串中。导入提供商配置后，请单独填写密钥。不要把真实密钥写入源码、示例地址或测试数据。

发送消息时，所选模型服务会收到请求中的内容。发送敏感材料前，建议先检查当前提供商、上下文和附件。扫码、语音输入和日历功能分别需要相机、麦克风与语音识别、日历权限。

## 代码导航

| 目录 | 主要职责 |
| --- | --- |
| [Base](RikkarsiOS/Base/) | 主题、导航、弹窗和助手编辑页面 |
| [Core](RikkarsiOS/Core/) | WCDB 数据访问、偏好设置、聊天备份和 Android 数据导入 |
| [Features/Chat](RikkarsiOS/Features/Chat/) | 消息收发、上下文、提示词、工具调用和回复渲染 |
| [Features/Providers](RikkarsiOS/Features/Providers/) | 提供商配置、协议适配、模型选择和配置交换 |
| [Features/Home](RikkarsiOS/Features/Home/) | 抽屉、资料页和设置入口 |
| [Features/Extensions](RikkarsiOS/Features/Extensions/) | 原生扩展功能和记忆修订历史 |
| [Utils](RikkarsiOS/Utils/) | 钥匙串、文档 OCR、日历授权和正则替换等通用工具 |

新增跨模块工具时优先放入 `Utils`，业务专用逻辑留在所属模块。使用高于 iOS 15.0 的系统 API 时，通过 `#available` 分支提供旧系统可用的实现。

## 构建与测试

在项目根目录执行以下命令可验证模拟器编译，无需指定具体机型。

```bash
xcodebuild -workspace RikkarsiOS.xcworkspace \
  -scheme RikkarsiOS -configuration Debug \
  -destination 'generic/platform=iOS Simulator' build
```

运行[单元测试](RikkarsiOSTests/RikkarsiOSTests.swift)时，在 Xcode 中选中具体模拟器，按 `⌘6` 打开测试导航器，运行 `RikkarsiOSTests`。也可在终端执行以下命令，提示输入时粘贴列表中可用 iPhone 模拟器的 UUID。

```bash
xcrun simctl list devices available
printf '请输入模拟器 UUID 并回车\n'
read -r SIMULATOR_ID
xcodebuild -workspace RikkarsiOS.xcworkspace \
  -scheme RikkarsiOS -destination "id=${SIMULATOR_ID}" \
  -only-testing:RikkarsiOSTests test
```

最低部署版本与实际测试系统需要分开看。当前已在 iOS 18.1 模拟器上通过单元测试。iOS 15 真机仍需重点验证扫码、语音授权、日历读写和聊天弹窗。

## 常见问题

| 现象 | 优先检查 |
| --- | --- |
| 找不到 SnapKit 或 WCDBSwift | 在根目录执行 `pod install`，确认打开的是 `.xcworkspace`。 |
| 请求返回 404 | 核对协议和根地址，检查版本前缀是否遗漏，聊天路径是否重复。 |
| 导入配置后提示未授权 | 在提供商编辑页重新填写对应服务的 API Key。 |
| 切换模型后旧会话仍使用原模型 | 检查当前会话的模型选择，以及助手是否绑定了特定模型。 |

更多功能验收场景见 [iOS 重建与验收记录](MIGRATION_PLAN.md)。该历史记录中的 iOS 17.0 是当时的部署目标，当前工程和 Podfile 已调整为 iOS 15.0。
