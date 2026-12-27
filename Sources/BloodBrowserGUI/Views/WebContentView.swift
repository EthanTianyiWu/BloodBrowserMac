import SwiftUI
import WebKit

/// 渲染 Blood 引擎返回的 HTML（注入本地插件 JS/CSS）或在 WebKit 原生模式下直接浏览
struct WebContentView: NSViewRepresentable {
    let tab: BrowserTab
    let extensionPayload: (css: String, js: String)
    var onTitleChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let contentController = WKUserContentController()
        config.userContentController = contentController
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
            let cssScript = "var s=document.createElement('style');s.innerHTML=`\(escaped)`;document.head.appendChild(s);"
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

        init(_ parent: WebContentView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let title = webView.title, !title.isEmpty {
                parent.onTitleChange(title)
            }
        }
    }
}
