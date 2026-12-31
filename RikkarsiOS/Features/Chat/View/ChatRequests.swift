import UIKit
@preconcurrency import AVFoundation

extension ChatViewController {
    func compressContext(keep: Int, size: Int, instructions: String) {
        guard sendingTask == nil, compressionTask == nil else { showError("请等当前请求完成后再压缩上下文。"); return }
        do {
            guard requireProvider() else { return }
            let all = try AppDatabase.shared.messages(for: conversation.id).filter { infoByID[$0.id]?.hidden != true }
            var messages = all.dropLast(min(keep, all.count))
            while messages.count < all.count && all[messages.count].role == "tool" && !messages.isEmpty { messages = messages.dropLast() }
            guard messages.count >= 2, let last = messages.last else { notice("消息数量不足", "请减少保留的消息数量或添加更多消息。"); return }
            let transcript = messages.map { message -> String in
                let content: String
                if let stored = StoredChatPayload.decode(message.content) { content = stored.text + (stored.imageJPEGBase64.isEmpty ? "" : " [含图片附件]") }
                else if let calls = StoredAgentToolCallsPayload.decode(message.content) { content = calls.displayText }
                else if let result = StoredToolResultPayload.decode(message.content) { content = result.displayText }
                else { content = message.content }
                let role = ["user": "用户", "assistant": "助手", "tool": "工具"][message.role] ?? message.role
                return "\(role)：\(content)"
            }.joined(separator: "\n")
            let prompt = PromptTemplate.compression.render(["content":String(transcript.suffix(36000)), "target_tokens":String(size),"additional_context":instructions])
            isCompressingContext = true
            updateNavigationActions()
            updateSendButtonState()
            compressionTask = Task { [weak self] in
                guard let self else { return }
                defer {
                    self.compressionTask = nil
                    self.isCompressingContext = false
                    self.updateNavigationActions()
                    self.updateSendButtonState()
                }
                do {
                    var generated = ""
                    let model = ModelPurpose.compression.provider ?? self.provider
                    _ = try await self.client.stream(provider: model, turns: [ChatTurn(role: "user", content: prompt)], selectedModel: model.model) { generated += $0 }
                    let summary = generated.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !summary.isEmpty else { throw OpenAICompatibleClient.ClientError.invalidStream }
                    try AppDatabase.shared.save(ConversationSummaryRecord(conversationID: self.conversation.id, summary: String(summary.suffix(12_000)), coveredThrough: last.createdAt, updatedAt: Date().timeIntervalSince1970))
                    self.showNotice(title: "上下文已压缩", message: "后续请求会携带摘要和压缩后的新消息。")
                } catch is CancellationError {
                    return
                } catch {
                    self.showError("压缩失败：\(error.localizedDescription)")
                }
            }
            updateSendButtonState()
        } catch { showError("读取对话失败：\(error.localizedDescription)") }
    }

    @objc func send() { submit(generate: true) }

    func submit(generate: Bool, queued: PendingTurn? = nil) {
        if let sendingTask {
            pendingApprovalBox?.resolve(false)
            pendingApprovalAlert?.dismiss(animated: true)
            sendingTask.cancel()
            return
        }
        guard compressionTask == nil else {
            showNotice(title: "正在压缩上下文", message: "压缩完成后即可发送。当前输入和附件已保留。")
            return
        }
        guard draftTask == nil, requireProvider() else { return }
        if audioEngine.isRunning { stopVoiceInput() }
        let item = queued ?? pendingTurn
        guard !item.empty, !isProcessingAttachments else { return }
        guard item.media.isEmpty || provider.api == .google || (provider.astraVideo && item.media.count == 1 && item.media[0].mime.hasPrefix("video/")) else { notice("请切换到支持该附件的模型或移除附件"); return }
        if generate && provider.isImageModel {
            guard item.media.isEmpty && item.documents.isEmpty && !item.content.isEmpty else {
                notice("请输入图片描述，生图只支持文字和参考图。")
                return
            }
        }
        let text = item.content
        let images = item.images
        var updatedConversation = conversation
        do {
            if cachedMessages.isEmpty && ["新聊天","新对话"].contains(updatedConversation.title) {
                let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "新对话"
                updatedConversation.title = String(firstLine.prefix(40))
            }
            let storedContent: String
            if images.isEmpty && item.media.isEmpty { storedContent = text }
            else {
                let payload = StoredChatPayload(format: "rikkars-chat-v1", text: text, imageJPEGBase64: images.map { $0.base64EncodedString() }, media:item.media.isEmpty ? nil : item.media)
                storedContent = String(data: try JSONEncoder().encode(payload), encoding: .utf8) ?? text
            }
            let message = MessageRecord(id: UUID().uuidString, conversationID: conversation.id, role: "user", content: storedContent, createdAt: Date().timeIntervalSince1970)
            try AppDatabase.shared.save(updatedConversation, appending: message, assistantID: assistant?.id)
            composerPresenter.didPersist(threadID: updatedConversation.id)
            isPersisted = true
            if previewList != nil { togglePreview() }
            conversation = updatedConversation
            if let queued {
                queue.removeAll { $0.id == queued.id }
                renderQueue()
            } else { clearInput() }
            navigationItem.title = conversation.title
            refreshHeader()
        } catch {
            showError(error.localizedDescription)
            return
        }

        inputViewBox.resignFirstResponder()
        if generate { startConversationRequest(normalSend:true) }
        else { renderSavedMessages(); updateSendButtonState() }
    }

    @objc func retryLastRequest() {
        guard lastRequestFailed, sendingTask == nil else { return }
        if let target = failedRegeneration {
            guard let current = cachedMessages.first(where: { $0.id == target.id }) else { return }
            waitingForRegeneration = current
        }
        startConversationRequest(retry: true)
    }

    func startConversationRequest(normalSend:Bool = false, retry: Bool = false) {
        guard !busy, requireProvider() else { return }
        imageIssue = nil
        failedRegeneration = nil
        if !retry { imageRequestID = UUID().uuidString }
        suggestionTask?.cancel()
        suggestions = []
        lastRequestFailed = false
        liveStreamingText = ""
        liveStreamingStartedAt = Date()
        sendingTask = Task { [weak self] in
            guard let self else { return }
            let app = UIApplication.shared
            var backgroundID = UIBackgroundTaskIdentifier.invalid
            backgroundID = app.beginBackgroundTask(withName:"Chat reply") { [weak self] in
                self?.sendingTask?.cancel()
                if backgroundID != .invalid {
                    app.endBackgroundTask(backgroundID)
                    backgroundID = .invalid
                }
            }
            var completed = false
            defer {
                if backgroundID != .invalid { app.endBackgroundTask(backgroundID); backgroundID = .invalid }
                self.pendingApprovalBox?.resolve(false)
                self.pendingApprovalAlert?.dismiss(animated: true)
                self.pendingApprovalBox = nil
                self.pendingApprovalAlert = nil
                self.sendingTask = nil
                self.liveStreamingText = ""
                self.liveStreamingStartedAt = nil
                self.liveRender?.cancel()
                self.liveRender = nil
                self.liveReasoning = ""
                self.waitingForRegeneration = nil
                self.renderSavedMessages()
                self.updateNavigationActions()
                self.updateSendButtonState()
                if !completed {
                    self.queuePaused = !self.queue.isEmpty
                    self.endVoiceMode()
                }
                self.renderQueue()
                if completed && !self.queuePaused && !self.queue.isEmpty {
                    Task { @MainActor [weak self] in self?.nextQueuedTurn() }
                } else if completed && self.voiceMode && !self.speechSynthesizer.isSpeaking {
                    self.resumeVoice()
                } else if completed && self.queue.isEmpty && !self.voiceMode && !self.provider.isImageModel { self.requestSuggestions() }
            }
            var partialResponse = ""
            do {
                if self.provider.isImageModel {
                    try await self.generateImageReply()
                    ReplyNotifications.postIfNeeded(for: self.conversation.id)
                    completed = true
                    return
                }
                let toolset = await AgentRuntime.buildToolset(assistantID: self.assistant?.id, conversationID: self.conversation.id, enableTools: ModelCapabilities.load(self.provider).tools)
                var summary = self.waitingForRegeneration == nil ? try AppDatabase.shared.conversationSummary(id: self.conversation.id) : nil
                if normalSend { summary = try await self.compressAutomatically(previous:summary,context:toolset.context) }
                let prompt = self.overridePrompt
                let requestContext = [toolset.context, prompt, summary.map { "Earlier conversation summary. Use it as context, and prefer newer messages if there is a conflict.\n\($0.summary)" }]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
                var executedToolCalls = 0
                var finishedByTool = false

                for _ in 0...(AgentRuntime.maxToolCallsPerTurn + 1) {
                    try Task.checkCancellation()
                    let saved = try AppDatabase.shared.messages(for: self.conversation.id)
                    let turns = self.visibleTurns(saved, summary: summary)
                    let availableTools = waitingForRegeneration == nil && executedToolCalls < AgentRuntime.maxToolCallsPerTurn ? toolset.tools : []
                    let response = try await self.client.stream(
                        provider: self.provider,
                        turns: turns,
                        assistant: self.requestAssistant,
                        additionalSystemContext: requestContext,
                        tools: availableTools,
                        selectedModel: self.provider.model,
                        reasoning: ModelCapabilities.load(self.provider).reasoning ? UserDefaults.standard.string(forKey: "reasoning." + self.provider.id) : nil,
                        search: self.useWebSearch,
                        allowVideoUpload: true,
                        onReasoning: { [weak self] delta in
                            self?.liveReasoning += delta
                            self?.appendToTranscript("")
                        }
                    ) { [weak self] delta in
                        partialResponse += delta
                        self?.appendToTranscript(delta)
                    }

                    if response.toolCalls.isEmpty {
                        guard !response.text.isEmpty else { throw OpenAICompatibleClient.ClientError.invalidStream }
                        try Task.checkCancellation()
                        try self.saveReply(response)
                        ReplyNotifications.postIfNeeded(for:self.conversation.id)
                        completed = true
                        if self.voiceMode || UserDefaults.standard.bool(forKey: "chat.autoSpeak") {
                            self.speakText(response.text)
                        }
                        break
                    }

                    let callsPayload = StoredAgentToolCallsPayload(format: "rikkars-tool-calls-v1", text: response.text, toolCalls: response.toolCalls, signedThinking:response.signedThinking)
                    let encodedCalls = String(data: try JSONEncoder().encode(callsPayload), encoding: .utf8) ?? response.text
                    try AppDatabase.shared.append(MessageRecord(
                        id: UUID().uuidString,
                        conversationID: self.conversation.id,
                        role: "assistant",
                        content: encodedCalls,
                        createdAt: Date().timeIntervalSince1970
                    ))
                    partialResponse = ""
                    liveStreamingText = ""
                    liveReasoning = ""
                    self.renderSavedMessages()

                    for call in response.toolCalls {
                        try Task.checkCancellation()
                        let result: String
                        if let tool = toolset.tools.first(where: { $0.name == call.function.name }) {
                            if executedToolCalls >= AgentRuntime.maxToolCallsPerTurn && tool.name != "finish_work" {
                                result = "Tool call budget reached. Complete the response without calling more tools."
                            } else {
                                result = await AgentRuntime.run(tool, call: call) { [weak self] prompt in
                                    guard let self else { return false }
                                    return await self.requestToolApproval(prompt)
                                }
                                executedToolCalls += 1
                                if tool.name == "finish_work" { finishedByTool = true }
                            }
                        } else {
                            result = "Tool error: the requested tool is not available in this conversation."
                        }
                        let payload = StoredToolResultPayload(format: "rikkars-tool-result-v1", toolCallID: call.id, name: call.function.name, result: result)
                        let stored = String(data: try JSONEncoder().encode(payload), encoding: .utf8) ?? result
                        try AppDatabase.shared.append(MessageRecord(
                            id: UUID().uuidString,
                            conversationID: self.conversation.id,
                            role: "tool",
                            content: stored,
                            createdAt: Date().timeIntervalSince1970
                        ))
                    }
                    if finishedByTool { completed = true; break }
                    self.renderSavedMessages()
                }
            } catch {
                let cancelled = Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled
                if self.waitingForRegeneration == nil && !partialResponse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let content = cancelled ? partialResponse + "\n\n（已停止生成）" : partialResponse
                    try? AppDatabase.shared.append(MessageRecord(id: UUID().uuidString, conversationID: self.conversation.id, role: "assistant", content: content, createdAt: Date().timeIntervalSince1970))
                }
                guard !cancelled else { return }
                self.failedRegeneration = self.waitingForRegeneration
                if let issue = error as? ImageChannelIssue {
                    self.imageIssue = issue
                } else if case let OpenAICompatibleClient.ClientError.httpStatus(status, detail) = error,
                          status == 401 || status == 403 {
                    let permission = status == 403 && detail.contains("API_KEY_CAPABILITY_NOT_ENABLED")
                    if permission && self.provider.isShenwen,
                       let issue = try? await ImageService.channelIssue(for: self.provider) {
                        self.imageIssue = issue
                    } else {
                        self.imageIssue = ImageChannelIssue(model: self.provider.model, choices: [],
                            detail: permission ? "这把密钥不支持聊天。请切换到匹配的生图模型，或检查密钥通道。" : "服务拒绝了请求，请检查密钥和模型权限。")
                    }
                } else {
                    self.lastRequestFailed = true
                    self.showRequestError(error)
                }
            }
        }
        renderSavedMessages()
        updateNavigationActions()
        updateSendButtonState()
    }

    func requestToolApproval(_ prompt: String) async -> Bool {
        guard viewIfLoaded?.window != nil else { return false }
        let box = ToolApprovalContinuationBox()
        pendingApprovalBox = box
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                box.install(continuation)
                let alert = UIAlertController(title: "确认工具操作", message: prompt, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "拒绝", style: .cancel) { _ in box.resolve(false) })
                alert.addAction(UIAlertAction(title: "允许一次", style: .default) { _ in box.resolve(true) })
                box.onResolve = { [weak self, weak alert] _ in
                    if self?.pendingApprovalBox === box {
                        self?.pendingApprovalBox = nil
                        self?.pendingApprovalAlert = nil
                    }
                    if alert?.presentingViewController != nil { alert?.dismiss(animated: true) }
                }
                pendingApprovalAlert = alert
                present(alert, animated: true)
            }
        } onCancel: {
            Task { @MainActor in box.resolve(false) }
        }
    }
}

extension ChatViewController {
    /// Only the current turn goes to the image provider, including on retry and regeneration.
    private func generateImageReply() async throws {
        let messages = try AppDatabase.shared.messages(for: conversation.id)
        let end = waitingForRegeneration.flatMap { target in messages.firstIndex { $0.id == target.id } } ?? messages.count
        guard let message = messages.prefix(end).last(where: { $0.role == "user" && infoByID[$0.id]?.hidden != true }) else {
            throw ProviderFormError("请先输入图片描述。")
        }
        let payload = StoredChatPayload.decode(message.content)
        guard (payload?.media ?? []).isEmpty else { throw ProviderFormError("图像模型只支持文字和参考图。") }
        let text = payload?.text ?? message.content
        let images = payload?.imageJPEGBase64.compactMap { Data(base64Encoded: $0) } ?? []
        let options = ImageOptions.current(provider)
        let model = provider.model
        let recipe = StudioRecipe(source: .chat, provider: provider, options: options, references: images.count)
        let generated = try await ImageService.generate(prompt: text, provider: provider, options: options,
                                                        references: images, requestID: imageRequestID)
        try Task.checkCancellation()
        let previews = try await Self.imagePreviews(generated)
        let files = try await StudioStore.shared.add(generated, prompt: text, model: model, recipe: recipe).files
        try Task.checkCancellation()
        let reply = StoredChatPayload(format: "rikkars-chat-v1", text: "已生成 \(previews.count) 张图片", imageJPEGBase64: previews, studioFiles: files)
        let stored = String(decoding: try JSONEncoder().encode(reply), as: UTF8.self)
        try saveReply(ChatCompletionResult(model: model, text: stored, toolCalls: []))
    }

    @concurrent private static func imagePreviews(_ images: [Data]) async throws -> [String] {
        guard !images.isEmpty else { throw ProviderFormError("无法读取生图结果。") }
        return try images.map { data in
            try Task.checkCancellation()
            return try autoreleasepool {
                guard let image = UIImage(data: data) else { throw ProviderFormError("无法读取生图结果。") }
                let thumb = image.preparingThumbnail(of: CGSize(width: 900, height: 900)) ?? image
                guard let jpeg = thumb.jpegData(compressionQuality: 0.86) else {
                    throw ProviderFormError("无法读取生图结果。")
                }
                return jpeg.base64EncodedString()
            }
        }
    }
}
