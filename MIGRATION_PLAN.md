# RikkaRs iOS 迁移清单

## 目标

在现有空白 iOS 工程中，以 Swift、UIKit、SnapKit 和 WCDB.swift 重建 RikkaRs 的用户能力。Android 的 Kotlin、Jetpack Compose、Room、PRoot 和 Android 系统 API 仅作为行为参考，不能直接编译复用。iOS 版本应保留核心数据语义和服务协议，并为平台差异提供原生交互。

## 当前实现进度

- 最低部署版本为 iOS 17.0。使用 CocoaPods 接入 SnapKit 与 WCDB.swift，布局采用 UIKit + SnapKit。
- 已建立对话、会话、助手、设置四个主入口。助手页仍为占位页。
- Provider 支持新增、编辑、删除与列表展示，含自定义 Headers 和请求 Body JSON。API Key 保存于 Keychain。引用中的会话未删除时会阻止删除 Provider，避免会话失去 Provider 配置。
- WCDB 保存 Provider、会话、消息和会话元数据。会话列表支持重命名、归档/恢复与删除，归档状态单独保存，删除会话时在同一数据库事务中删除消息和元数据。新会话首条消息用于生成标题。
- 对话支持选用已配置的 Provider/模型、应用自定义 Headers/Body 的 OpenAI Chat Completions 兼容文本请求、SSE 流式呈现和消息持久化。
- 仍处于分阶段迁移。归档、文件夹、模型目录、Provider 自定义请求配置、消息分支、富文本/附件、多模态、Agent、Skills、记忆、MCP、工作区、工具调用、搜索、图片生成、语音、备份同步和诊断等能力尚未实现。
- 当前自动化验证通过 iPhone 17 模拟器（iOS 26.1 runtime）执行。该环境验证了 iOS 17.0 deployment target 的编译兼容性，但没有 iOS 17 runtime。真实 Provider 联调、iOS 17 真机、企业签名和分发验证尚未执行。

## 功能范围与建议顺序

| 阶段 | Android 能力 | iOS 实现方向 | 主要边界 |
| --- | --- | --- | --- |
| 1. 基础设施 | Provider、模型、设置、数据库、日志 | Swift 模块化分层，WCDB.swift 数据库，Keychain 密钥存储，URLSession 网络，统一错误与日志脱敏 | 最低支持 iOS 17.0；数据迁移和凭据策略已开始落地 |
| 2. 核心对话 | 多 Provider 对话、模型切换、会话归档、文件夹、消息分支、流式响应 | 原生会话列表与聊天 UI，兼容的 API/SSE 传输，WCDB 持久化 | 接口格式、工具调用和多模态能力依 Provider 而异 |
| 3. 配置与内容 | Provider 自定义 URL/Header/Body、模型列表、标签、收藏、导入导出、提示词预设 | Provider 编辑器、模型目录、JSON/二维码分享、预设管理 | 凭据导入导出需明确安全默认值 |
| 4. 富消息与媒体 | Markdown、LaTeX、Mermaid、图片/文件附件、图片生成、TTS | 原生文本与 WebKit 渲染组合，Photos、文件选择器、语音合成及图片生成接口 | Android 文件路径和权限模型需转换为安全书签/临时文件流程 |
| 5. Agent 工作流 | 助手、子代理、工具、调用预算、完整 transcript、finish_work | Swift Agent 执行器和可取消异步任务，工具注册与授权界面 | Android Shell、PRoot 工具无法照搬，须按 iOS 沙盒设计替代工具 |
| 6. 知识与扩展 | Skills、普通/表格记忆、上下文压缩、MCP OAuth | 数据模型、作用域与检索策略迁移，MCP 客户端和 ASWebAuthenticationSession | 后台持续运行受 iOS 生命周期限制，需定义恢复与中断语义 |
| 7. 工作区与系统集成 | 工作区文件、编辑器、Git、日历/屏幕时间工具、本地 Web UI | Files 文档选择器/安全作用域访问，原生编辑器，EventKit 日历 | iOS 不提供 Android 屏幕使用时间 API 的等价通用权限；后台本地 Web 服务和任意 Shell 有系统沙盒限制 |
| 8. 验收与分发 | Android 设置、诊断、备份同步 | 迁移测试、隐私与权限审查、企业签名归档 | 企业签名只影响分发方式，不会解除 iOS 沙盒与 API 限制 |

## 首个可验收里程碑

1. iOS 工程启动与主导航。
2. Provider 和模型配置可保存到 WCDB，API 密钥写入 Keychain。
3. 创建会话、发送兼容 OpenAI 格式的文本请求、接收流式响应并持久化。
4. 会话可重开、重命名、归档、恢复和删除。

后续阶段按 Android 当前行为逐项补齐。每项完成后补充单元测试或 UI 测试，并记录无法一一对应的平台行为。

## 已知约束与待核对事项

- Android 仓库的 README 是功能概览，详细验收行为需要继续对照 `app/src/main`、`ai`、`workspace`、`web` 等模块代码和现有测试。
- Android 仓库有未提交修改。本迁移应把它们视为用户现有工作，只读参考，不覆盖、不清理。
- Android 仓库 LICENSE 采用项目自定义的分段双重许可，并允许符合条件的非商业用途按 AGPL v3 使用。移植和分发前应由项目负责人确认适用条件及源代码提供义务。企业签名本身不会决定许可证类别。
- 本次未复制 Android 的仓库操作规范或实现指令作为产品需求。本文只根据用户提出的迁移目标和项目功能概览整理范围。
