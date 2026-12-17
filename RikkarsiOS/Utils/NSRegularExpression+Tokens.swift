// 根据正则匹配结果或捕获组替换占位符，原样保留替换文本中的美元符号和反斜杠。

import Foundation

extension NSRegularExpression {
  func replacingTokens(in text: String, group: Int = 0, transform: (String) -> String) -> String {
    let source = text as NSString
    var result = ""
    var start = 0
    // Build from the original UTF-16 ranges; substitutions are literal, not regex templates.
    for match in matches(in: text, range: NSRange(location: 0, length: source.length)) {
      result += source.substring(with: NSRange(location: start, length: match.range.location - start))
      result += transform(source.substring(with: match.range(at: group)))
      start = NSMaxRange(match.range)
    }
    return result + source.substring(from: start)
  }
}
