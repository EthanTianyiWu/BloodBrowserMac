import SwiftUI
import WebKit
import AppKit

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
    let smartDarkMode: Bool
    let adBlockEnabled: Bool
    let httpsOnlyMode: Bool
    let highRefreshRateEnabled: Bool
    let extensionPayload: (css: String, js: String)
    var onTitleChange: (String) -> Void
    var onChromeEvent: (ChromeEvent) -> Void
    var onPasswordDetected: (String, String, String) -> Void = { _, _, _ in }
    var autofillProvider: (String) -> (String, String)? = { _ in nil }
    var onOpenNewTab: (String) -> Void = { _ in }

    enum ChromeEvent {
        case collapse
        case expand
        case underlap(Bool)
    }

    private static let handlerName = "hydrogenChromeEvent"
    private static let pwdHandlerName = "hydrogenPasswordBridge"

    // 真实 macOS Safari User-Agent，修复 Google 旧版 fallback UI 与 reCAPTCHA 误判机器人问题
    private static let safariUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Safari/605.1.15"

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // 持久化 Cookie、LocalStorage、IndexedDB 与缓存
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = "Version/18.4 Safari/605.1.15"

        // 安全加固：钓鱼/恶意网站提醒、禁止跨文件访问
        config.preferences.isFraudulentWebsiteWarningEnabled = true
        config.preferences.setValue(false, forKey: "allowFileAccessFromFileURLs")
        // 允许用户主动点击触发的安全弹窗（确保 reCAPTCHA / OAuth 登录弹窗正常）
        config.preferences.javaScriptCanOpenWindowsAutomatically = false

        let controller = WKUserContentController()
        controller.add(WeakScriptMessageHandler(delegate: context.coordinator), name: Self.handlerName)
        controller.add(WeakScriptMessageHandler(delegate: context.coordinator), name: Self.pwdHandlerName)
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = Self.safariUserAgent
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.wantsLayer = true
        webView.layerContentsRedrawPolicy = .duringViewResize

        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()

        // 1. 原生广告与追踪拦截规则（网络层）
        if context.coordinator.lastAdBlock != adBlockEnabled {
            context.coordinator.lastAdBlock = adBlockEnabled
            controller.removeAllContentRuleLists()
            if adBlockEnabled {
                ContentBlockerService.shared.loadRuleList { list in
                    if let list { controller.add(list) }
                }
            }
        }

        // 2. 注入智能微缩状态栏与遮挡感知脚本（仅主框架，绝不碰 reCAPTCHA 等子框架）
        let corner = (layoutStyle == .top) ? "top-left" : "bottom-left"
        let observerJS = Self.makeChromeObserverScript(corner: corner, enabled: autoCollapseEnabled)
        controller.addUserScript(WKUserScript(source: observerJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: Self.passwordDetectorScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        // 3. 动态同步布局角与智能夜间模式（无需整页刷新即可切换）
        let needsConfigSync = (context.coordinator.lastCorner != corner || context.coordinator.lastAutoCollapse != autoCollapseEnabled)
        if needsConfigSync {
            context.coordinator.lastCorner = corner
            context.coordinator.lastAutoCollapse = autoCollapseEnabled
            webView.evaluateJavaScript("window.__hydrogenUpdateConfig && window.__hydrogenUpdateConfig('\(corner)', \(autoCollapseEnabled ? "true" : "false"));", completionHandler: nil)
        }

        // 4. 智能深色模式（参考 macOS 现代深色：自动识别已深色网页避免双重反转，保护图片/视频/图标原色）
        let darkJS = Self.makeSmartDarkModeScript(enabled: smartDarkMode)
        controller.addUserScript(WKUserScript(source: darkJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        if context.coordinator.lastSmartDark != smartDarkMode {
            context.coordinator.lastSmartDark = smartDarkMode
            webView.evaluateJavaScript(darkJS, completionHandler: nil)
        }

        // 5. 内置广告图层屏蔽 CSS
        if adBlockEnabled {
            let escaped = ContentBlockerService.adCosmeticCSS
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "`", with: "\\`")
            let adScript = "(function(){var id='hydrogen-adblock-css';if(!document.getElementById(id)){var s=document.createElement('style');s.id=id;s.innerHTML=`\(escaped)`;(document.head||document.documentElement).appendChild(s);}})();"
            controller.addUserScript(WKUserScript(source: adScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
            webView.evaluateJavaScript(adScript, completionHandler: nil)
        } else {
            webView.evaluateJavaScript("var el=document.getElementById('hydrogen-adblock-css');if(el)el.remove();", completionHandler: nil)
        }

        // 6. 120Hz ProMotion 顺滑渲染提示
        if highRefreshRateEnabled {
            webView.layer?.drawsAsynchronously = true
        } else {
            webView.layer?.drawsAsynchronously = false
        }

        // 7. 用户插件注入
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

    static func makeSmartDarkModeScript(enabled: Bool) -> String {
        let on = enabled ? "true" : "false"
        return """
        (function() {
          var STYLE_ID = 'hydrogen-smart-dark-style';
          var existing = document.getElementById(STYLE_ID);
          if (!\(on)) {
            if (existing) existing.remove();
            document.documentElement.style.colorScheme = '';
            return;
          }
          function parseLum(color) {
            if (!color || color === 'transparent' || color === 'rgba(0, 0, 0, 0)') return null;
            var m = color.match(/rgba?\\((\\d+),\\s*(\\d+),\\s*(\\d+)/);
            if (!m) return null;
            var r = parseInt(m[1], 10) / 255;
            var g = parseInt(m[2], 10) / 255;
            var b = parseInt(m[3], 10) / 255;
            return 0.2126 * r + 0.7152 * g + 0.0722 * b;
          }
          var host = (location.hostname || '').toLowerCase();
          var bodyBg = document.body ? getComputedStyle(document.body).backgroundColor : '';
          var htmlBg = getComputedStyle(document.documentElement).backgroundColor;
          var lum = parseLum(bodyBg);
          if (lum === null) lum = parseLum(htmlBg);
          // 已经是深色背景的网站（如 YouTube/GitHub 深色）不二次反转
          if (lum !== null && lum < 0.36) {
            if (existing) existing.remove();
            document.documentElement.style.colorScheme = 'dark';
            return;
          }
          document.documentElement.style.colorScheme = 'dark';
          if (existing) return;
          var s = document.createElement('style');
          s.id = STYLE_ID;
          s.innerHTML = [
            'html { filter: invert(0.92) hue-rotate(180deg) contrast(0.95) brightness(0.96) !important; background: #141619 !important; }',
            'img, video, picture, canvas, svg, [role="img"], [style*="background-image"] { filter: invert(1) hue-rotate(180deg) !important; }',
            'iframe[src*="recaptcha"], iframe[title*="reCAPTCHA"] { filter: none !important; }'
          ].join('\\n');
          (document.head || document.documentElement).appendChild(s);
        })();
        """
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

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var parent: WebContentView
        var lastURL: String = ""
        var lastLoadedHTML: String = ""
        var lastCorner: String = ""
        var lastAutoCollapse: Bool = true
        var lastSmartDark: Bool? = nil
        var lastAdBlock: Bool? = nil

        init(_ parent: WebContentView) { self.parent = parent }

        // 安全策略：拦截危险协议 + HTTPS-First 自动升级
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let scheme = (url.scheme ?? "").lowercased()
            if ["javascript", "vbscript"].contains(scheme) {
                decisionHandler(.cancel)
                return
            }
            // HTTPS-First：外部 HTTP 自动升级 HTTPS（放行 localhost / 127.0.0.1 / .local）
            if parent.httpsOnlyMode,
               navigationAction.targetFrame?.isMainFrame == true,
               scheme == "http",
               let host = url.host?.lowercased(),
               host != "localhost", host != "127.0.0.1", !host.hasSuffix(".local"),
               var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                comps.scheme = "https"
                if let upgraded = comps.url {
                    decisionHandler(.cancel)
                    webView.load(URLRequest(url: upgraded))
                    return
                }
            }
            decisionHandler(.allow)
        }

        // 支持新窗口/登录弹窗（OAuth / reCAPTCHA / target=_blank），不再静默丢弃
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                if url.scheme == "http" || url.scheme == "https" {
                    DispatchQueue.main.async {
                        self.parent.onOpenNewTab(url.absoluteString)
                    }
                }
            }
            return nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let title = webView.title, !title.isEmpty {
                parent.onTitleChange(title)
            }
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
