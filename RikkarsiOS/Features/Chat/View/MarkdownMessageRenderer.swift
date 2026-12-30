import UIKit

struct MarkdownMessageRenderer {
    static func render(_ source: String, baseFont: UIFont, textColor: UIColor) -> NSAttributedString {
        guard let parsed = try? AttributedString(markdown: source, options: .init(interpretedSyntax: .full)) else {
            return NSAttributedString(string: source, attributes: [.font: baseFont, .foregroundColor: textColor])
        }
        let output = NSMutableAttributedString()
        var lastBlock: Int?
        for run in parsed.runs {
            let text = String(parsed[run.range].characters)
            guard !text.isEmpty else { continue }
            let components = run.presentationIntent?.components ?? []
            var header: Int?
            var listNumber: Int?
            var ordered = false
            var quote = false
            var isCodeBlock = false
            for part in components {
                switch part.kind {
                case .header(let level): header = level
                case .listItem(let index): if listNumber == nil { listNumber = index }
                case .orderedList: ordered = true
                case .blockQuote: quote = true
                case .codeBlock: isCodeBlock = true
                default: break
                }
            }
            let block = components.first?.identity
            let startsBlock = output.length == 0 || lastBlock != block
            if startsBlock && output.length > 0 && !output.string.hasSuffix("\n") {
                output.append(NSAttributedString(string:"\n",attributes:[.font:baseFont]))
            }
            lastBlock = block
            var font = baseFont
            var traits: UIFontDescriptor.SymbolicTraits = []
            if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true { traits.insert(.traitBold) }
            if run.inlinePresentationIntent?.contains(.emphasized) == true { traits.insert(.traitItalic) }
            if run.inlinePresentationIntent?.contains(.code) == true || isCodeBlock { font = UIFont.monospacedSystemFont(ofSize: baseFont.pointSize * (isCodeBlock ? 0.94 : 0.96), weight: .regular) }
            else if let header { font = UIFont.systemFont(ofSize: baseFont.pointSize + CGFloat(max(1, 5 - header)), weight: .bold) }
            else if !traits.isEmpty, let descriptor = baseFont.fontDescriptor.withSymbolicTraits(baseFont.fontDescriptor.symbolicTraits.union(traits)) { font = UIFont(descriptor: descriptor, size: baseFont.pointSize) }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
            if run.inlinePresentationIntent?.contains(.code) == true || isCodeBlock { attributes[.backgroundColor] = UIColor.secondarySystemBackground }
            if let link = run.link { attributes[.link] = link; attributes[.foregroundColor] = UIColor.link }
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 3
            style.paragraphSpacing = listNumber != nil ? 3 : 7
            if header != nil { style.paragraphSpacingBefore = 6 }
            if quote { style.headIndent = 15; attributes[.foregroundColor] = Ink.onSurfaceVariant }
            if let listNumber, startsBlock {
                style.headIndent = 20
                let marker = ordered ? "\(listNumber). " : "• "
                output.append(NSAttributedString(string:marker,attributes:[.font:baseFont,.foregroundColor:textColor,.paragraphStyle:style]))
            } else if quote && startsBlock {
                output.append(NSAttributedString(string:"▏",attributes:[.font:baseFont,.foregroundColor:Ink.primary]))
            }
            if run.inlinePresentationIntent?.contains(.strikethrough) == true { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            attributes[.paragraphStyle] = style
            output.append(NSAttributedString(string: text, attributes: attributes))
        }
        return output
    }

}
