import SwiftUI
import WebKit

struct WebContentView: NSViewRepresentable {
    let tab: BrowserTab
    let extensionPayload: (css: String, js: String)
    var onTitleChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // 持久化 Cookie、LocalStorage、IndexedDB 与缓存
        config.websiteDataStore = .default()
        // 安全加固：禁止脚本无手势自动弹窗、禁止跨文件访问
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.preferences.setValue(false, forKey: "allowFileAccessFromFileURLs")
        config.userContentController = WKUserContentController()

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()

        if !extensionPayload.css.isEmpty {
            let escaped = extensionPayload.css
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "`", with: "\\`")
            let cssScript = "var s=document.createElement('style');s.innerHTML=`\(escaped)`;(document.head||document.documentElement).appendChild(s);"
            controller.addUserScript(WKUserScript(source: cssScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        if !extensionPayload.js.isEmpty {
            controller.addUserScript(WKUserScript(source: extensionPayload.js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }

        if tab.engineMode == .blood {
            if !tab.renderedHTML.isEmpty {
                let baseURL = URL(string: tab.urlString)
                if context.coordinator.lastLoadedHTML != tab.renderedHTML || context.coordinator.lastURL != tab.urlString {
                    context.coordinator.lastLoadedHTML = tab.renderedHTML
                    context.coordinator.lastURL = tab.urlString
                    webView.loadHTMLString(tab.renderedHTML, baseURL: baseURL)
                }
            }
        } else {
            if let url = URL(string: tab.urlString), context.coordinator.lastURL != tab.urlString {
                context.coordinator.lastURL = tab.urlString
                context.coordinator.lastLoadedHTML = ""
                webView.load(URLRequest(url: url))
            }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebContentView
        var lastURL: String = ""
        var lastLoadedHTML: String = ""

        init(_ parent: WebContentView) { self.parent = parent }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let title = webView.title, !title.isEmpty {
                parent.onTitleChange(title)
            }
        }
    }
}
