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
    var onPasswordDetected: (String, String, String) -> Void = { _, _, _ in }
    var autofillProvider: (String) -> (String, String)? = { _ in nil }

    enum ChromeEvent {
        case collapse
        case expand
        case underlap(Bool)
    }

    private static let handlerName = "hydrogenChromeEvent"
    private static let pwdHandlerName = "hydrogenPasswordBridge"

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
        controller.add(WeakScriptMessageHandler(delegate: context.coordinator), name: Self.pwdHandlerName)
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
        controller.addUserScript(WKUserScript(source: Self.passwordDetectorScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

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
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: pwdHandlerName)
    }


    static let passwordDetectorScript: String = """

(function() {
  if (window.__hydrogenPwdInstalled) return;
  window.__hydrogenPwdInstalled = true;
  var lastKey = "";
  function findUsernameInput(pwInput) {
    var form = pwInput.form || document;
    var selectors = [
      'input[type="email"]',
      'input[autocomplete*="username" i]',
      'input[name*="user" i]',
      'input[name*="email" i]',
      'input[name*="login" i]',
      'input[name*="account" i]',
      'input[type="text"]'
    ];
    for (var s = 0; s < selectors.length; s++) {
      var list = form.querySelectorAll(selectors[s]);
      for (var i = 0; i < list.length; i++) {
        var el = list[i];
        if (el && el.offsetParent !== null && el.value && el.value.trim().length > 0) {
          return el.value.trim();
        }
      }
    }
    return "";
  }
  function report(pwInput) {
    if (!pwInput || !pwInput.value || pwInput.value.length < 1) return;
    var domain = (location.hostname || "").toLowerCase();
    if (!domain) return;
    var user = findUsernameInput(pwInput) || "default";
    var pwd = pwInput.value;
    var key = domain + "|" + user + "|" + pwd;
    if (key === lastKey) return;
    lastKey = key;
    try {
      window.webkit.messageHandlers.hydrogenPasswordBridge.postMessage({
        type: "save_prompt",
        domain: domain,
        username: user,
        password: pwd
      });
    } catch (e) {}
  }
  document.addEventListener("submit", function(e) {
    var target = e.target;
    if (!target || !target.querySelector) return;
    var pw = target.querySelector('input[type="password"]');
    if (pw) report(pw);
  }, true);
  document.addEventListener("keydown", function(e) {
    if (e.key === "Enter" && e.target && e.target.type === "password") {
      report(e.target);
    }
  }, true);
  document.addEventListener("blur", function(e) {
    if (e.target && e.target.type === "password" && e.target.value && e.target.value.length > 0) {
      setTimeout(function() { report(e.target); }, 180);
    }
  }, true);
})();

"""

    static func jsonQuote(_ s: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [s]),
              let raw = String(data: data, encoding: .utf8),
              raw.count >= 2 else { return "\"\"" }
        return String(raw.dropFirst().dropLast())
    }

    static func makeAutofillScript(username: String, password: String) -> String {
        let tpl = """

(function(userVal, passVal) {
  function setNativeValue(el, val) {
    if (!el || el.value) return false;
    var setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value").set;
    if (setter) setter.call(el, val); else el.value = val;
    el.dispatchEvent(new Event("input", { bubbles: true }));
    el.dispatchEvent(new Event("change", { bubbles: true }));
    return true;
  }
  function fillNow() {
    var pwInputs = document.querySelectorAll('input[type="password"]');
    for (var i = 0; i < pwInputs.length; i++) {
      var pw = pwInputs[i];
      if (!pw || pw.offsetParent === null) continue;
      setNativeValue(pw, passVal);
      if (userVal && userVal !== "default") {
        var form = pw.form || document;
        var userEl = form.querySelector('input[type="email"], input[autocomplete*="username" i], input[name*="user" i], input[name*="email" i], input[name*="login" i], input[type="text"]');
        if (userEl && userEl.offsetParent !== null) setNativeValue(userEl, userVal);
      }
      return true;
    }
    return false;
  }
  if (!fillNow()) {
    setTimeout(fillNow, 500);
    setTimeout(fillNow, 1200);
  }
})(__USER__, __PASS__);

"""
        return tpl
            .replacingOccurrences(of: "__USER__", with: jsonQuote(username))
            .replacingOccurrences(of: "__PASS__", with: jsonQuote(password))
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
            // 安全原则：仅对 HTTPS 或本地 loopback 自动填充密码
            if let url = webView.url,
               let host = url.host?.lowercased(),
               (url.scheme?.lowercased() == "https" || host == "localhost" || host == "127.0.0.1"),
               let cred = parent.autofillProvider(host) {
                let js = WebContentView.makeAutofillScript(username: cred.0, password: cred.1)
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            if message.name == WebContentView.pwdHandlerName && type == "save_prompt" {
                let domain = (body["domain"] as? String) ?? ""
                let user = (body["username"] as? String) ?? "default"
                let pwd = (body["password"] as? String) ?? ""
                DispatchQueue.main.async {
                    self.parent.onPasswordDetected(domain, user, pwd)
                }
                return
            }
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
