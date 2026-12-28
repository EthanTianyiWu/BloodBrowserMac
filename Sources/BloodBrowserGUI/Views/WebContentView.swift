import SwiftUI
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

struct WebContentView: NSViewRepresentable {
    let tab: BrowserTab
    let layoutStyle: TabLayoutStyle
    let autoCollapseEnabled: Bool
    let extensionPayload: (css: String, js: String)
    var onTitleChange: (String) -> Void
    var onChromeEvent: (ChromeEvent) -> Void

    enum ChromeEvent {
        case collapse
        case expand
        case underlap(Bool)
    }

    private static let handlerName = "hydrogenChromeEvent"

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // 持久化 Cookie、LocalStorage、IndexedDB 与缓存
        config.websiteDataStore = .default()
        // 安全加固：禁止脚本无手势自动弹窗、禁止跨文件访问
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.preferences.setValue(false, forKey: "allowFileAccessFromFileURLs")

        let controller = WKUserContentController()
        controller.add(WeakScriptMessageHandler(delegate: context.coordinator), name: Self.handlerName)
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()

        // 注入智能微缩状态栏与气泡下方遮挡检测脚本
        let corner = (layoutStyle == .top) ? "top-left" : "bottom-left"
        let observerJS = Self.makeChromeObserverScript(corner: corner, enabled: autoCollapseEnabled)
        controller.addUserScript(WKUserScript(source: observerJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        // 动态同步当前页面状态（无需等待刷新即可切换布局角）
        if context.coordinator.lastCorner != corner || context.coordinator.lastAutoCollapse != autoCollapseEnabled {
            context.coordinator.lastCorner = corner
            context.coordinator.lastAutoCollapse = autoCollapseEnabled
            let syncJS = "window.__hydrogenUpdateConfig && window.__hydrogenUpdateConfig('\(corner)', \(autoCollapseEnabled ? "true" : "false"));"
            webView.evaluateJavaScript(syncJS, completionHandler: nil)
        }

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

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: handlerName)
    }

    private static func makeChromeObserverScript(corner: String, enabled: Bool) -> String {
        """
        (function() {
          if (window.__hydrogenObserverInstalled) {
            window.__hydrogenUpdateConfig && window.__hydrogenUpdateConfig('\(corner)', \(enabled ? "true" : "false"));
            return;
          }
          window.__hydrogenObserverInstalled = true;
          var cfg = { corner: '\(corner)', enabled: \(enabled ? "true" : "false") };
          var lastY = window.scrollY || 0;
          var downAccum = 0;
          var ticking = false;
          var lastUnderlap = null;
          var post = function(payload) {
            try { window.webkit.messageHandlers.\(handlerName).postMessage(payload); } catch (e) {}
          };
          window.__hydrogenUpdateConfig = function(c, en) {
            cfg.corner = c;
            cfg.enabled = en;
            checkUnderlap();
          };
          function hasInteractiveOrText(el) {
            if (!el || el === document.body || el === document.documentElement) return false;
            var tag = (el.tagName || '').toUpperCase();
            if (tag === 'A' || tag === 'BUTTON' || tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || tag === 'IMG') return true;
            var txt = (el.innerText || '').trim();
            return txt.length > 0 && el.children.length <= 2;
          }
          function checkUnderlap() {
            var x = (cfg.corner === 'top-left') ? 96 : 38;
            var y = (cfg.corner === 'top-left') ? 28 : Math.max(20, window.innerHeight - 38);
            var el = document.elementFromPoint(x, y);
            var hit = hasInteractiveOrText(el);
            if (hit !== lastUnderlap) {
              lastUnderlap = hit;
              post({ type: 'underlap', active: hit });
            }
          }
          function handleScroll() {
            var y = window.scrollY || 0;
            var dy = y - lastY;
            lastY = y;
            if (cfg.enabled) {
              if (y <= 10) {
                downAccum = 0;
                post({ type: 'expand' });
              } else if (dy > 0) {
                downAccum += dy;
                if (y > 64 && downAccum >= 36) {
                  downAccum = 0;
                  post({ type: 'collapse' });
                }
              } else if (dy < -24) {
                downAccum = 0;
              }
            }
            checkUnderlap();
            ticking = false;
          }
          window.addEventListener('scroll', function() {
            if (!ticking) {
              ticking = true;
              window.requestAnimationFrame(handleScroll);
            }
          }, { passive: true });
          // 页面内部深挖点击（处于滚动状态时点击正文链接/卡片）也保持收起以最大化可视面积
          document.addEventListener('click', function(e) {
            if (!cfg.enabled) return;
            var y = window.scrollY || 0;
            if (y > 40 && e.target && e.target.closest && e.target.closest('a,button,article,[role="button"]')) {
              post({ type: 'collapse' });
            }
          }, { passive: true, capture: true });
          window.addEventListener('resize', checkUnderlap, { passive: true });
          setTimeout(checkUnderlap, 450);
        })();
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: WebContentView
        var lastURL: String = ""
        var lastLoadedHTML: String = ""
        var lastCorner: String = ""
        var lastAutoCollapse: Bool = true

        init(_ parent: WebContentView) { self.parent = parent }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let title = webView.title, !title.isEmpty {
                parent.onTitleChange(title)
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            DispatchQueue.main.async {
                switch type {
                case "collapse":
                    self.parent.onChromeEvent(.collapse)
                case "expand":
                    self.parent.onChromeEvent(.expand)
                case "underlap":
                    let active = (body["active"] as? Bool) ?? false
                    self.parent.onChromeEvent(.underlap(active))
                default:
                    break
                }
            }
        }
    }
}
