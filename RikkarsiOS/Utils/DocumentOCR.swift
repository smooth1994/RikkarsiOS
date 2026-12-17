// 使用 Vision 识别图片和 PDF 页面中的文字，按页序合并识别结果。

import PDFKit
import UIKit
import Vision

enum DocumentOCR {
    static func recognize(_ image: UIImage) throws -> String {
        guard let cgImage = image.cgImage else { return "" }
        return try recognize(cgImage)
    }

    static func recognize(_ document: PDFDocument, maximumPages: Int = 20) throws -> String {
        let pageCount = min(document.pageCount, maximumPages)
        var pages: [String] = []
        for index in 0..<pageCount {
            guard let page = document.page(at: index) else { continue }
            let size = page.bounds(for: .mediaBox).size
            let scale = min(2, 1800 / max(max(size.width, size.height), 1))
            let image = page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox)
            if let text = try? recognize(image), !text.isEmpty { pages.append(text) }
        }
        return pages.joined(separator: "\n\n")
    }

    private static func recognize(_ cgImage: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = Array(Locale.preferredLanguages.prefix(2))
        try VNImageRequestHandler(cgImage: cgImage).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
