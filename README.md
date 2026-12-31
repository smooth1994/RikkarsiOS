# RikkaRs iOS

RikkaRs 是一款用 Swift 和 UIKit 开发的原生 AI 聊天客户端。你可以接入 OpenAI 兼容服务、Claude 或 Google，为不同助手配置模型和提示词，并在设备上管理会话与记忆。

**最低部署版本为 iOS 15.0**。编译和启动应用无需配置模型密钥。发送消息前，请先准备可用的模型服务、模型 ID 和服务要求的凭据。

## 6.0.0 图像生成与模型通道

### 使用神稳 AI 生成图片

1. 进入 **设置 → 提供商 → 添加提供商**，选择「神稳 AI」。根地址为 `https://api.shenwenai.com/v1`，协议为 OpenAI。已有提供商只填了 `https://api.shenwenai.com` 也可直接用。
2. 在密钥栏填入对应通道的生图专用 Key。点「获取模型列表」，将有权限的模型设为当前模型并保存。GPT Image 与 Grok 生图使用不同通道。如果目录只有 GPT Image，请选 `gpt-image-2` 或目录中的完整 ID。若要使用 `grok-imagine-image`，需让该密钥的模型目录包含它。若同时使用文字聊天，建议单独添加文字服务。
3. 在聊天页切换到上述模型，标题下方显示「图像生成」。点输入区的调节按钮选择画幅和张数，点完成，输入描述并发送。也可以在 **工具 → 图像创作** 里选择服务和模型。选中灵感卡只填入文字。
4. 图片出现在聊天里时，点图查看、双击缩放。原图在 **图像创作 → 相册**，可分享、收藏或用作参考图。移除会话不会同步清除创作相册。聊天备份只含聊天内的预览图，重要原图请另行保存。

V6 向神稳 AI 生图前会先查询同一服务的 `/v1/models`，只提交匹配密钥通道的模型。若目录不匹配，聊天页保留本轮消息，点「换用」或「其他模型」后核对参数，再点「生成」。创作页会保留输入内容，按发送按钮才生成。可在提供商设置中永久修改默认模型。生图 Key 无法请求普通文字聊天。对已识别图像模型的「测试连接」只检查模型目录，不实际生图。详情见[服务商接入说明](https://shenwenai.com/docs/image-generation)。

### 其他图像服务

在 **设置 → 模型设置 → 图像模型** 中选择图像模型，或从输入框左下角的加号将草稿带入创作页。聊天模型列表支持按「全部」「聊天」「图片生成」筛选。长按任一非 Claude 模型，选择「生图接口」，可将自定义 ID 用作生图模型。也可从创作页的「生成设置」切换接口。接口选择会立即按提供商和模型 ID 保存，选择「自动识别」可清除覆盖。模型名称不含生图标识的自定义别名需要手动指定。

| 接口 | 主要调用方式 | 选择说明 |
| --- | --- | --- |
| OpenAI Images | `images/generations`，参考图使用 `images/edits` | GPT Image 与兼容中转。可按模型设置尺寸和张数 |
| Grok Imagine | Images 路径，JSON 中使用 `aspect_ratio` | 支持一张参考图，神稳需对应的 Grok 密钥 |
| Gemini 原生 | `models/{模型 ID}:generateContent` | Google 协议，支持参考图和画幅 |
| Google Imagen | `models/{模型 ID}:predict` | Google 协议，使用 `instances` 与 `parameters` |
| OpenRouter | `chat/completions` 与 `modalities` | 自动识别官方域名，区分图片输出与图文输出 |
| 聊天接口生图 | `chat/completions` | 手动选择，用于以图片链接、Markdown 图片或数据 URL 返回结果的中转 |
| OpenAI Responses | `responses` 与 `image_generation` 工具 | 手动选择，模型 ID 填支持该工具的主模型 |
| 火山方舟 Seedream | `images/generations` | 支持文生图与 JSON 参考图。自定义接入点 ID 可手动指定 |
| 硅基流动 | `images/generations` | 使用 `image_size` 和 `batch_size` |
| 百炼 Qwen Image | `api/v1/services/aigc/multimodal-generation/generation` | 同步多模态接口，自动适配百炼预设的兼容根地址 |
| 智谱 CogView | `images/generations` | 使用 CogView 支持的常见尺寸 |

同名模型在不同中转上可能使用不同协议。先核对服务文档和模型目录，必要时手动选接口。各接口均使用该提供商配置的认证方式。以上为客户端已实现的请求格式，具体模型是否开放、是否支持参考图及尺寸由服务端决定。仅返回异步任务编号、需要轮询或回调的接口暂未接入。客户端不会在失败后自动改换模型或向其他提供商重发。

「月下行舟」为本次通过神稳 AI 的 GPT Image 2 生成的示例插画，随 App 本地提供。点灵感卡只会填入描述。聊天结果点「继续创作」可将第一张图带入创作页，打开原图可查看实际像素。神稳 AI 的附加字段传输中断时，客户端会尝试读取已经完整返回且可解码的图片。

每次生图只发送当前描述、参考图及服务配置，不带聊天历史、记忆或工具。默认请求一张，多张请在生成设置里选择。服务实际支持的张数、比例、参考图和费用由提供商决定。取消会停止本机等待，服务商可能已开始处理并计费。

### 整理创作相册

在 **资料库 → 创作相册** 或 **图像创作 → 相册** 查看本机原图。轻点图片可查看原图、分享、使用提示词或添加参考图。图片上的爱心表示已收藏。

- 点放大镜搜索提示词和模型名。用空格分隔关键词，例如 `grok 山湖`，可筛选同时包含这两个关键词的作品。点「选择」旁的图标，可把不同时间使用同一提示词生成的图片放在一起。
- 在相册或收藏页点「选择」，可以批量分享、收藏或移至回收站。全部选中的图片都已收藏时，按钮会变为「取消收藏」。全选只包含当前筛选结果，修改搜索词或切换页面会退出选择。
- 点右上角的「⋯ → 回收站」可恢复图片，恢复时保留收藏状态。也可选择部分图片永久删除。搜索框展开时隐藏「清空回收站」。永久删除前请核对确认框中的张数。删除原图后，聊天里的预览图仍会保留。

### 导航与功能

界面参考 [Cherry Studio 移动端](https://cherryai.com.cn/mobile) 和 [官方移动端项目](https://github.com/CherryHQ/cherry-studio-app) 的分区、模型对比和助手工作流。RikkaRs 使用原生 UIKit 实现，保留原有的 WCDB 数据、钥匙串、主题索引和左右抽屉。iPhone 主要入口在底部，支持新版系统导航的 iPad 会在顶部显示。

| 入口 | 常用操作 |
| --- | --- |
| 对话 | 点标题下方的助手名切换助手，点模型按钮切换当前会话模型。点提问灵感会追加到现有草稿，不会发出请求。 |
| 助手 | 点气泡开始聊天，点卡片管理助手。选择推荐模板后可编辑提示词和模型，保存后才会创建助手。 |
| 工具 | 打开多模型对比、图像创作、翻译、快捷消息、提示词、技能和 MCP 服务。 |
| 资料库 | 通过历史、草稿箱、收藏、搜索或最近对话返回原文。还可查看创作相册，管理记忆、工作区和备份。 |
| 设置 | 搜索服务名称或功能名，管理提供商、外观、语音、备份和日志。 |

**多模型对比**可以从工具页、已配置模型的新聊天页或输入框左下角的加号进入。从聊天进入时只复制输入框文字。选择 2 至 3 个不同的提供商与模型组合，点击「开始对比」才会发出独立请求，可能分别计费。对比不附带当前聊天历史、附件、助手记忆或工具。一个请求出错不会中断其他请求。点击「继续对话」会停止仍在生成的其他回答，把本轮问题、所选回答、模型及用量作为新会话保存。离开对比页不会将未选回答写入历史。

**草稿**保存在设备上。未发出第一条消息时，每个助手保留一份文字草稿，重新选择该助手即可恢复。第一条消息写入数据库后，草稿改为按会话保存。「资料库 → 草稿箱」列出已有会话的文字草稿，可切换到已归档列表。附件、语音和发送队列不会随文字草稿持久化。

## 快速运行

在 macOS 上准备 Xcode、iOS 模拟器和 CocoaPods。项目使用过的构建环境为 Xcode 26.6 和 CocoaPods 1.17.0。依赖版本见 [Podfile.lock](Podfile.lock)。

在包含 [Podfile](Podfile) 的项目根目录执行以下命令。

```bash
pod install
open RikkarsiOS.xcworkspace
```

在 Xcode 中选择 `RikkarsiOS` scheme 和一个 iPhone 模拟器，按 `⌘R` 启动。若使用真机，请先在应用 Target 的 **Signing & Capabilities** 中选择自己的开发团队。

## 发出第一条消息

1. 进入 **设置 → 提供商 → 添加提供商**。首次使用也可以点新聊天页的「连接模型」。
2. 选择提供商预设，核对自动填入的名称和 API 根地址。使用自定义服务时，手动选择协议并填写地址。输入 API Key，点击 **获取模型列表** 选择默认模型，也可以手动填写模型 ID。文字模型按需点击 **测试连接**，确认后会发出一次可能计费的短请求。最后点击 **保存**。

   **高级设置** 默认收起，包含标签、键值对形式的额外请求头和 JSON 附加参数。附加参数也用于图片生成。API Key 请填在独立的密钥栏。温度和 Top P 可在助手编辑页通过滑块调整或恢复默认。
3. 返回聊天页，选择刚配置的模型，核对标题下的助手和输入区的模型。
4. 发送「请只回复 OK」。收到回复后，再尝试附件、工具调用等依赖模型能力的功能。

### API 根地址怎么填

客户端会在根地址后追加请求路径。保留服务要求的版本前缀，省略具体操作路径。例如，服务商给出的完整接口为 `https://example.com/v1/chat/completions` 时，根地址填 `https://example.com/v1`。示例域名仅用于说明格式。

| 协议 | 客户端追加的聊天路径 |
| --- | --- |
| OpenAI 兼容 | `chat/completions` |
| Claude | `messages` |
| Google | 流式使用 `models/{模型 ID}:streamGenerateContent`，非流式使用 `models/{模型 ID}:generateContent` |

具体拼接逻辑见 [ProviderProtocol.swift](RikkarsiOS/Features/Providers/Model/ProviderProtocol.swift)。

## 常用功能

- **左侧抽屉**可搜索、查看收藏、打开图像创作或新建对话。会话按置顶和活动时间分组，点筛选图标可组合文件夹、标签和草稿条件。助手管理在底部「助手」页。长按会话可置顶、改名、移动到文件夹或归档。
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
| [Navigation](RikkarsiOS/Navigation/) | 五个导航栈、当前聊天路由与跨页面跳转 |
| [DesignSystem](RikkarsiOS/DesignSystem/) | 主题、列表、分组、导航栏和弹窗 |
| [Features/Assistants](RikkarsiOS/Features/Assistants/) | 助手模板、列表和编辑 |
| [Features/Studio](RikkarsiOS/Features/Studio/) | 图像模型、生成请求、参考图、灵感卡和本地相册 |
| [Features/Comparison](RikkarsiOS/Features/Comparison/) | 多模型并发、取消、逐个结果展示与继续对话 |
| [Features/History](RikkarsiOS/Features/History/) | 会话索引、草稿和文件夹筛选、批量管理 |
| [Features/Library](RikkarsiOS/Features/Library/) | 资料库、收藏与统计 |
| [Features/Settings](RikkarsiOS/Features/Settings/) | 搜索与设置分组 |
| [Core](RikkarsiOS/Core/) | WCDB 数据访问、偏好设置、聊天备份和 Android 数据导入 |
| [Features/Chat](RikkarsiOS/Features/Chat/) | 消息收发、上下文、提示词、工具调用和回复渲染 |
| [Features/Providers](RikkarsiOS/Features/Providers/) | 提供商配置、协议适配、模型选择和配置交换 |
| [Features/Home](RikkarsiOS/Features/Home/) | 首页灵感、最近对话、左右抽屉和工具入口 |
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

最低部署版本与实际测试系统需要分开看。开发时使用 iOS 18.1 和 iOS 26.5 模拟器验证。iOS 15 真机仍需重点验证扫码、语音授权、日历读写和聊天弹窗。

## 常见问题

| 现象 | 优先检查 |
| --- | --- |
| 找不到 SnapKit 或 WCDBSwift | 在根目录执行 `pod install`，确认打开的是 `.xcworkspace`。 |
| 请求返回 404 | 核对协议和根地址，检查版本前缀是否遗漏，聊天路径是否重复。 |
| 导入配置后提示未授权 | 在提供商编辑页重新填写对应服务的 API Key。 |
| 切换模型后旧会话仍使用原模型 | 检查当前会话的模型选择，以及助手是否绑定了特定模型。 |

UI 自动化使用独立的测试数据库和本地模型响应。建议在专用模拟器运行，因为测试启动会重置该模拟器中的测试数据和部分应用偏好。

更多功能验收场景见 [iOS 重建与验收记录](MIGRATION_PLAN.md)。该历史记录中的 iOS 17.0 是当时的部署目标，当前工程和 Podfile 已调整为 iOS 15.0。
