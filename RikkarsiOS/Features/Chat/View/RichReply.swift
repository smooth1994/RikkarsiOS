// 使用 WKWebView 显示聊天回复中的公式、表格和 Mermaid 图表，并根据内容调整视图高度。

import SnapKit
import UIKit
import WebKit

@MainActor
final class RichReply: UIView, WKNavigationDelegate {
  private let browser: WKWebView
  private let fallback: UITextView
  private let source: String
  private let fontSize: CGFloat
  private let observer = LayoutObserver()
  private var height: Constraint?
  var didResize: (() -> Void)?
  private(set) var renderedCount: Int?

  static func needsRender(_ text: String) -> Bool {
    text.contains("~~~mermaid") || text.contains(String(repeating: "\u{60}", count: 3) + "mermaid")
      || text.contains("\\(") || text.contains("\\[") || text.contains("$$")
      || text.range(of: #"\$[^$\n]+\$"#, options: .regularExpression) != nil
      || text.range(of: #"\|[ \t]*:?-{3,}:?[ \t]*\|"#, options: .regularExpression) != nil
  }

  init(_ text: String, fontSize: CGFloat, fallback: UITextView) {
    self.source = text
    self.fontSize = fontSize
    self.fallback = fallback
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.userContentController.add(observer, name: "layout")
    browser = WKWebView(frame: .zero, configuration: config)
    super.init(frame: .zero)
    observer.owner = self
    addSubview(fallback)
    fallback.snp.makeConstraints { $0.edges.equalToSuperview() }
    browser.navigationDelegate = self
    browser.scrollView.isScrollEnabled = false
    browser.scrollView.backgroundColor = .clear
    browser.isOpaque = false
    browser.backgroundColor = .clear
    browser.alpha = 0
    addSubview(browser)
    browser.snp.makeConstraints { $0.edges.equalToSuperview() }
    browser.accessibilityIdentifier = "message.rich"
    guard
      let file = Bundle.main.url(
        forResource: "index", withExtension: "html", subdirectory: "ChatRenderer")
    else { return }
    browser.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
  }
  required init?(coder: NSCoder) { fatalError() }

  func webView(
    _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    let allowed =
      navigationAction.request.url?.isFileURL == true && navigationAction.navigationType == .other
    decisionHandler(allowed ? .allow : .cancel)
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    let args: [String: Any] = [
      "source": source, "fontSize": fontSize, "dark": traitCollection.userInterfaceStyle == .dark,
    ]
    webView.callAsyncJavaScript(
      "return await renderReply(source, fontSize, dark)", arguments: args, in: nil, in: .page
    ) { [weak self] result in
      if case .success(let count) = result { self?.renderedCount = count as? Int }
    }
  }

  private func resize(_ value: CGFloat) {
    guard value > 0, value.isFinite, value < 100000 else { return }
    if let height {
      height.update(offset: value)
    } else {
      fallback.removeFromSuperview()
      browser.alpha = 1
      snp.makeConstraints { self.height = $0.height.equalTo(value).constraint }
    }
    didResize?()
  }

  private final class LayoutObserver: NSObject, WKScriptMessageHandler {
    weak var owner: RichReply?
    func userContentController(
      _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
      if let value = message.body as? NSNumber { owner?.resize(CGFloat(value.doubleValue)) }
    }
  }
}
