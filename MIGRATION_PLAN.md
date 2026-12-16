# RikkaRs iOS 迁移清单

## 目标

在现有空白 iOS 工程中，以 Swift、UIKit、SnapKit 和 WCDB.swift 重建 RikkaRs 的用户能力。Android 的 Kotlin、Jetpack Compose、Room、PRoot 和 Android 系统 API 仅作为行为参考，不能直接编译复用。iOS 版本应保留核心数据语义和服务协议，并为平台差异提供原生交互。

## 当前实现进度

- 最低部署版本为 iOS 17.0。使用 CocoaPods 接入 SnapKit 与 WCDB.swift，布局采用 UIKit + SnapKit。
- 已建立对话、会话、助手、设置四个主入口。助手页支持创建、编辑、归档/恢复和删除，并可配置 Provider/模型、系统提示词、温度、Top-p 与上下文消息上限。
- Provider 支持新增、编辑、删除与列表展示，含自定义 Headers 和请求 Body JSON。API Key 保存于 Keychain。配置支持标签、兼容 `/models` 目录查询、收藏模型浏览/切换/取消收藏、JSON 文件交换及二维码生成/图片识别导入。交换载荷不含 API Key，按 Provider ID 合并。
- WCDB 保存助手、Provider、会话、会话-助手关联、消息和会话元数据。会话支持重开、重命名、归档/恢复、删除、文件夹创建/筛选/移动/重命名/删除，以及按历史用户消息创建独立分支。删除文件夹会保留会话并移至未分类。新会话首条消息用于生成标题。
- 对话支持 OpenAI Chat Completions 兼容文本及图片多模态请求、SSE 流式呈现、自定义 Headers/Body 和消息持久化。支持图片、PDF、纯文本、RTF、音频和视频附件。音频和视频会提取音轨并使用 Speech 转写，PDF 无文字层时会调用 Vision OCR，文本内容作为请求上下文。图片内嵌显示并作为图片内容发送。
- 第 4 阶段已加入基础 Markdown、代码和链接样式、图片附件、OCR、语音输入、音频/视频转写、手动和可选自动 TTS、OpenAI 兼容 `/images/generations` 高级参数、多图生成、本机 PNG 历史浏览/分享和结果收藏。LaTeX 和 Mermaid 仍以可读文本/代码块方式降级显示。
- 第 2 阶段已覆盖核心会话路径。第 3 阶段已覆盖 Provider 配置、模型目录/收藏、标签、JSON/二维码交换和提示词预设。第 5 阶段已提供可取消 Agent 工具循环、工具预算、授权提示、Skills/记忆/工作区/日历/MCP 工具和 `finish_work`。子代理目前返回一次性文本报告。第 6 阶段已提供普通记忆、结构化记忆、作用域检索、上下文摘要、Skills、Streamable HTTP MCP 和 OAuth 2.1 PKCE 授权。第 7 阶段已提供安全作用域工作区、文本编辑、路径越界防护、基础 Git 状态读取和 EventKit 日历。扩展页另有全局搜索和脱敏诊断入口。
- 当前自动化验证以 iPhone 17 模拟器（iOS 27.2 runtime）执行。该环境验证 iOS 17.0 deployment target 的编译设置，但未覆盖 iOS 17 runtime。真实 Provider 网络联调、iOS 17 真机、企业签名与分发验证尚未执行。

## 功能范围与建议顺序

| 阶段 | Android 能力 | iOS 实现方向 | 主要边界 |
| --- | --- | --- | --- |
| 1. 基础设施 | Provider、模型、设置、数据库、日志 | Swift 模块化分层，WCDB.swift 数据库，Keychain 密钥存储，URLSession 网络，统一错误与日志脱敏 | 最低支持 iOS 17.0；数据迁移和凭据策略已开始落地 |
| 2. 核心对话 | 多 Provider 对话、模型切换、会话归档、文件夹、消息分支、流式响应 | 已实现当前清单的核心路径及对应数据库测试 | 不同 Provider 的请求扩展、工具调用及后台中断恢复仍有限 |
| 3. 配置与内容 | Provider 自定义 URL/Header/Body、模型列表、标签、收藏、导入导出、提示词预设 | 已实现模型目录/收藏浏览、标签、JSON/二维码交换和预设 | 二维码由用户保存后在文件选择器中导入，载荷超限时改用 JSON 文件 |
| 4. 富消息与媒体 | Markdown、LaTeX、Mermaid、图片/文件附件、图片生成、TTS | 已实现 Markdown 基础样式、OCR、音视频转写、语音输入、TTS、图片生成高级参数和多图结果 | LaTeX/Mermaid 暂为可读降级显示，未实现同等公式引擎和图表渲染 |
| 5. Agent 工作流 | 助手基础管理和请求参数已实现；子代理、工具、调用预算、完整 transcript、finish_work | Swift Agent 执行器、工具注册、授权提示、调用预算、Skills/记忆/工作区/MCP/日历工具、可取消任务 | 子代理为一次性报告，未实现 Android 的并发队列、独立预算配置和完整 transcript 浏览；Shell/PRoot 采用安全作用域文件工具替代 |
| 6. 知识与扩展 | Skills、普通/表格记忆、上下文压缩、MCP OAuth | WCDB 记忆与结构化文档、作用域检索、摘要压缩、Skills、Streamable HTTP MCP、OAuth 2.1 PKCE | 动态客户端注册、刷新令牌、语义向量记忆、每表注入门控、后台恢复仍待补齐 |
| 7. 工作区与系统集成 | 工作区文件、编辑器、Git、日历/屏幕时间工具、本地 Web UI | Files 文档选择器/安全作用域访问、原生文本编辑器、路径防护、基础 Git 状态、EventKit 日历、全局搜索和诊断 | iOS 没有 Android 屏幕使用时间 API 的通用等价权限；后台本地 Web 服务、任意 Shell、完整 Git diff/提交操作未接入 |
| 8. 验收与分发 | Android 设置、诊断、备份同步 | 迁移测试、隐私与权限审查、企业签名归档 | 企业签名只影响分发方式，不会解除 iOS 沙盒与 API 限制 |

## 本轮增量

- 补完文件夹重命名、删除与会话移至未分类流程，并保留归档状态；数据库测试覆盖文件夹生命周期及会话分支历史隔离。
- 模型收藏和模型选择分离，新增统一收藏列表。Provider 配置支持二维码生成及从二维码图片导入，密钥不进入交换载荷。
- 附件扩展为图片、PDF、纯文本、RTF、音频和视频。图片内嵌在历史消息，文档及媒体转写以文本上下文加入对话。PDF 文字抽取限制为 60,000 字符，扫描页 OCR 最多处理 20 页。
- 增加兼容 OpenAI `/images/generations` 的图片生成页、高级参数、多图结果、本机 PNG 历史列表、收藏与分享。各服务商的接口差异仍需真实联调验证。
- 扩展页新增 MCP OAuth、全局搜索和脱敏诊断，结构化记忆模板和文档改为多行编辑页面。iPhone 17 模拟器最新 `xcodebuild test` 通过 15 项单元测试和 3 项 UI 测试，`git diff --check` 通过。尚未使用真实 Provider、MCP OAuth 服务或图片服务商测试网络协议。

## 首个可验收里程碑

1. iOS 工程启动与主导航。
2. Provider 和模型配置可保存到 WCDB，API 密钥写入 Keychain。
3. 创建会话、发送兼容 OpenAI 格式的文本请求、接收流式响应并持久化。
4. 会话可重开、重命名、归档、恢复和删除。

第 2、3 阶段主路径已实现，第 4–7 阶段的 iOS 主路径已落地。公式/图表渲染、子代理编排、MCP 完整 OAuth 生命周期、语义记忆、Git 高级操作、屏幕使用时间、Shell、Web UI 等仍属于差异项或后续增强项。

## 已知约束与待核对事项

- Android 仓库的 README 是功能概览，详细验收行为需要继续对照 `app/src/main`、`ai`、`workspace`、`web` 等模块代码和现有测试。
- Android 仓库有未提交修改。本迁移应把它们视为用户现有工作，只读参考，不覆盖、不清理。
- Android 仓库 LICENSE 采用项目自定义的分段双重许可，并允许符合条件的非商业用途按 AGPL v3 使用。移植和分发前应由项目负责人确认适用条件及源代码提供义务。企业签名本身不会决定许可证类别。
- 本次未复制 Android 的仓库操作规范或实现指令作为产品需求。本文只根据用户提出的迁移目标和项目功能概览整理范围。
