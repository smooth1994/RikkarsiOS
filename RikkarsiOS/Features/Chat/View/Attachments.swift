import UIKit
import UniformTypeIdentifiers
import PDFKit
import Speech
@preconcurrency import AVFoundation

extension ChatViewController {
    @objc func chooseImages() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image, .pdf, .plainText, .rtf, .audio, .movie], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard !urls.isEmpty else { return }
        isProcessingAttachments = true
        updateSendButtonState()
        Task { [weak self] in
            guard let self else { return }
            var failures: [String] = []
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    let ext = url.pathExtension.lowercased()
                    if self.provider.astraVideo, UTType(filenameExtension: ext)?.conforms(to: .movie) == true {
                        guard pendingMedia.isEmpty, let movie = InlineMedia.shortMovie(url) else {
                            throw AttachmentError.unsupported("每条消息可添加一个不超过 14 MB 的 MP4、MOV 或 M4V 视频。")
                        }
                        pendingMedia.append(movie)
                    } else if self.provider.api == .google, let type = UTType(filenameExtension:ext),
                       type.conforms(to:.movie) || type.conforms(to:.audio), let mime = type.preferredMIMEType {
                        let bytes = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
                        guard (1...14_000_000).contains(bytes) else { throw AttachmentError.unsupported("内嵌音视频不能超过 14 MB。") }
                        self.pendingMedia.append(InlineMedia(name:url.lastPathComponent,mime:mime,data:try Data(contentsOf:url)))
                    } else if ["mp3", "m4a", "wav", "aiff", "aif", "caf", "aac", "mp4", "mov", "m4v"].contains(ext) {
                        let transcription = try await self.transcribeMedia(at: url, isVideo: ["mp4", "mov", "m4v"].contains(ext))
                        self.pendingDocumentContext.append("[\(["mp4", "mov", "m4v"].contains(ext) ? "视频" : "音频")转写：\(url.lastPathComponent)]\n\(String(transcription.prefix(60_000)))")
                    } else {
                        let data = try Data(contentsOf: url)
                        if let image = UIImage(data: data) {
                            guard let jpeg = image.jpegData(compressionQuality: 0.68), jpeg.count <= 8 * 1024 * 1024 else { throw AttachmentError.unsupported("图片无法读取或压缩后仍超过 8 MB。") }
                            self.pendingImages.append(jpeg)
                        } else if ext == "pdf", let document = PDFDocument(url: url) {
                            var extracted = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
                            if extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { extracted = (try? DocumentOCR.recognize(document)) ?? "" }
                            guard !extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AttachmentError.unsupported("PDF 没有可提取的文字，OCR 也未识别出内容。") }
                            self.pendingDocumentContext.append("[PDF 附件：\(url.lastPathComponent)]\n\(String(extracted.prefix(60_000)))")
                        } else if let text = Self.readTextDocument(data: data, fileExtension: ext) {
                            self.pendingDocumentContext.append("[文档附件：\(url.lastPathComponent)]\n\(String(text.prefix(60_000)))")
                        } else {
                            throw AttachmentError.unsupported("暂不支持读取该格式。")
                        }
                    }
                } catch { failures.append("\(url.lastPathComponent)：\(error.localizedDescription)") }
            }
            self.isProcessingAttachments = false
            self.refreshAttachments()
            self.updateSendButtonState()
            if !failures.isEmpty { self.showError("部分附件未能加入会话。\n" + failures.joined(separator: "\n")) }
        }
    }

    enum AttachmentError: LocalizedError {
        case unsupported(String)
        var errorDescription: String? { if case let .unsupported(message) = self { return message }; return nil }
    }

    func transcribeMedia(at sourceURL: URL, isVideo: Bool) async throws -> String {
        guard let recognizer = speechRecognizer, recognizer.isAvailable else { throw AttachmentError.unsupported("此设备当前无法进行语音识别。") }
        var audioURL = sourceURL
        var temporaryURL: URL?
        if isVideo {
            let asset = AVURLAsset(url: sourceURL)
            _ = try await asset.load(.tracks)
            guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw AttachmentError.unsupported("无法提取视频中的音轨。") }
            let destination = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
            exporter.outputURL = destination
            exporter.outputFileType = .m4a
            exporter.shouldOptimizeForNetworkUse = false
            await exporter.export()
            switch exporter.status {
            case .completed: break
            case .cancelled: throw CancellationError()
            default: throw exporter.error ?? AttachmentError.unsupported("视频音轨导出失败。")
            }
            audioURL = destination
            temporaryURL = destination
        }
        defer { if let temporaryURL { try? FileManager.default.removeItem(at: temporaryURL) } }
        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        let status = await withCheckedContinuation { result in
            SFSpeechRecognizer.requestAuthorization { result.resume(returning:$0) }
        }
        guard status == .authorized else { throw AttachmentError.unsupported("请在设置中允许语音识别。") }
        return try await withCheckedThrowingContinuation { continuation in
            recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.isEmpty { continuation.resume(throwing: AttachmentError.unsupported("没有识别出语音内容。")) }
                    else { continuation.resume(returning: text) }
                } else if let error { continuation.resume(throwing: error) }
            }
        }
    }

    static func readTextDocument(data: Data, fileExtension: String) -> String? {
        if fileExtension.lowercased() == "rtf" {
            return try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil).string
        }
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { return nil }
        return text
    }
}
