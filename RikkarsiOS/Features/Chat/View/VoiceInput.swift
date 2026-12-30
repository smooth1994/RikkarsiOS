import UIKit
import Speech
@preconcurrency import AVFoundation

extension ChatViewController {
    @objc func toggleVoiceInput() {
        if audioEngine.isRunning {
            endVoiceMode()
            return
        }
        guard speechRecognizer?.isAvailable == true else { endVoiceMode(); showError("当前设备的语音识别服务不可用。"); return }
        let id = UUID()
        voiceSessionID = id
        SFSpeechRecognizer.requestAuthorization { [weak self] speechStatus in
            guard let self else { return }
            let onPermission: @Sendable (Bool) -> Void = { microphoneAllowed in
                DispatchQueue.main.async {
                    guard self.voiceSessionID == id else { return }
                    guard speechStatus == .authorized, microphoneAllowed else {
                        self.endVoiceMode()
                        self.showError("语音输入需要语音识别和麦克风权限，请在系统设置中允许后重试。")
                        return
                    }
                    self.startVoiceInput()
                }
            }
            if #available(iOS 17.0, *) {
                AVAudioApplication.requestRecordPermission(completionHandler: onPermission)
            } else {
                AVAudioSession.sharedInstance().requestRecordPermission(onPermission)
            }
        }
    }

    func startVoiceInput() {
        guard let id = voiceSessionID else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            speechRequest = request
            voiceDraftPrefix = inputViewBox.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw AttachmentError.unsupported("麦克风不可用") }
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                request.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            voiceButton.setImage(UIImage(systemName: "stop.circle.fill"), for: .normal)
            voiceButton.tintColor = .systemRed
            renderQueue()
            speechTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self, self.voiceSessionID == id else { return }
                    if let result {
                        let phrase = result.bestTranscription.formattedString
                        self.inputViewBox.text = [self.voiceDraftPrefix, phrase].filter { !$0.isEmpty }.joined(separator: " ")
                        self.textViewDidChange(self.inputViewBox)
                        if self.voiceMode {
                            self.voiceTimeout?.cancel()
                            self.voiceTimeout = Task { [weak self] in
                                try? await Task.sleep(nanoseconds: 1_600_000_000)
                                if !Task.isCancelled { self?.finishPhrase(id) }
                            }
                        }
                    }
                    if error != nil { self.endVoiceMode() }
                    else if result?.isFinal == true {
                        if self.voiceMode { self.finishPhrase(id) } else { self.stopVoiceInput() }
                    }
                }
            }
        } catch {
            endVoiceMode()
            showError("无法启动语音输入：\(error.localizedDescription)")
        }
    }

    func stopVoiceInput() {
        voiceSessionID = nil
        voiceTimeout?.cancel()
        voiceTimeout = nil
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        speechRequest?.endAudio()
        speechRequest = nil
        speechTask?.cancel()
        speechTask = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        voiceButton.setImage(UIImage(systemName: "mic"), for: .normal)
        voiceButton.tintColor = Ink.onSurface
    }
}
