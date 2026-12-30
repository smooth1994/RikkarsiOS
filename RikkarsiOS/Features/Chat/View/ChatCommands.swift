import UIKit


extension ChatViewController {
    @objc func createBranch() {
        do {
            let userMessages = try AppDatabase.shared.messages(for: conversation.id).filter { $0.role == "user" }
            guard !userMessages.isEmpty else { showError("当前会话还没有用户消息可作为分支起点。"); return }
            let picker = UIAlertController(title: "选择分支起点", message: "新会话会复制所选用户消息之前的对话，并保留该条消息。", preferredStyle: .actionSheet)
            for message in userMessages.reversed() {
                let excerptSource = StoredChatPayload.decode(message.content)?.text ?? message.content
                let excerpt = String(excerptSource.replacingOccurrences(of: "\n", with: " ").prefix(48))
                picker.addAction(UIAlertAction(title: excerpt, style: .default) { [weak self] _ in self?.openBranch(through: message.id) })
            }
            picker.addAction(UIAlertAction(title: "取消", style: .cancel))
            if let popover = picker.popoverPresentationController { popover.sourceView = attachButton; popover.sourceRect = attachButton.bounds }
            present(picker, animated: true)
        } catch { showError("读取会话消息失败：\(error.localizedDescription)") }
    }

    @discardableResult
    func openBranch(through messageID: String) -> ChatViewController? {
        guard !busy else { return nil }
        do {
            let (branch, assistantID) = try AppDatabase.shared.createConversationBranch(from: conversation.id, through: messageID)
            let branchAssistant = (try AppDatabase.shared.assistants()).first { $0.id == assistantID }
            let next = ChatViewController(conversation: branch, provider: provider, assistant: branchAssistant)
            navigationController?.pushViewController(next, animated: true)
            return next
        } catch { showError("创建分支失败：\(error.localizedDescription)"); return nil }
    }

    @objc func showPromptPresets() {
        let presets = (try? JSONDecoder().decode([ChatPromptPreset].self, from: Data(contentsOf: Self.promptPresetURL))) ?? []
        let menu = UIAlertController(title: "提示词预设", message: "点选插入输入框。", preferredStyle: .actionSheet)
        for preset in presets {
            menu.addAction(UIAlertAction(title: preset.name, style: .default) { [weak self] _ in
                guard let self else { return }
                self.inputViewBox.text = [self.inputViewBox.text, preset.prompt].filter { !$0.isEmpty }.joined(separator: "\n")
                self.textViewDidChange(self.inputViewBox)
            })
        }
        menu.addAction(UIAlertAction(title: "保存当前输入为预设…", style: .default) { [weak self] _ in self?.savePromptPreset() })
        if !presets.isEmpty {
            menu.addAction(UIAlertAction(title: "删除预设…", style: .destructive) { [weak self] _ in self?.deletePromptPreset(presets) })
        }
        menu.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = menu.popoverPresentationController { popover.sourceView = attachButton; popover.sourceRect = attachButton.bounds }
        present(menu, animated: true)
    }

    static var promptPresetURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("chat-prompt-presets.json")
    }

    func savePromptPreset() {
        let prompt = inputViewBox.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { showError("先在输入框中填写要保存的提示词。"); return }
        let alert = UIAlertController(title: "保存提示词预设", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "预设名称" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self, let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return }
            var presets = (try? JSONDecoder().decode([ChatPromptPreset].self, from: Data(contentsOf: Self.promptPresetURL))) ?? []
            presets.append(ChatPromptPreset(id: UUID().uuidString, name: name, prompt: prompt))
            do { try JSONEncoder().encode(presets).write(to: Self.promptPresetURL, options: .atomic) }
            catch { self.showError("保存预设失败：\(error.localizedDescription)") }
        })
        present(alert, animated: true)
    }

    func deletePromptPreset(_ presets: [ChatPromptPreset]) {
        let menu = UIAlertController(title: "删除提示词预设", message: nil, preferredStyle: .actionSheet)
        presets.forEach { preset in menu.addAction(UIAlertAction(title: preset.name, style: .destructive) { [weak self] _ in
            let remaining = presets.filter { $0.id != preset.id }
            do { try JSONEncoder().encode(remaining).write(to: Self.promptPresetURL, options: .atomic) }
            catch { self?.showError("删除失败：\(error.localizedDescription)") }
        }) }
        menu.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = menu.popoverPresentationController { popover.sourceView = attachButton; popover.sourceRect = attachButton.bounds }
        present(menu, animated: true)
    }
}
