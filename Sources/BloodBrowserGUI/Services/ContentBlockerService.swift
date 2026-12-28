import Foundation
import WebKit

/// 内置网络层 + 图层广告与追踪器屏蔽服务（使用 WebKit 原生 WKContentRuleList，零 JS 额外开销）
final class ContentBlockerService {
    static let shared = ContentBlockerService()
    private var cachedRuleList: WKContentRuleList?
    private let identifier = "com.local.hydrogen.contentblocker.v1"

    private init() {}

    static let adCosmeticCSS: String = """
    ins.adsbygoogle,
    [id^="google_ads_"],
    [id^="div-gpt-ad"],
    [class*="ad-banner"],
    [class*="ad-container"],
    [class*="ad-wrapper"],
    [class*="sponsored-ad"],
    [data-ad-slot],
    [data-testid="ad-slot"],
    iframe[src*="doubleclick.net"],
    iframe[src*="googlesyndication.com"],
    iframe[src*="taboola.com"],
    iframe[src*="outbrain.com"] {
        display: none !important;
        visibility: hidden !important;
        height: 0 !important;
        min-height: 0 !important;
        pointer-events: none !important;
    }
    """

    private static let rulesJSON: String = """
    [
      {"trigger":{"url-filter":".*doubleclick\\\\.net.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*googlesyndication\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*googleadservices\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*google-analytics\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*taboola\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*outbrain\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*adnxs\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*criteo\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*pubmatic\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*scorecardresearch\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*amazon-adsystem\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*moatads\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*adsrvr\\\\.org.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*rubiconproject\\\\.com.*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*hotjar\\\\.com.*"},"action":{"type":"block"}}
    ]
    """

    func loadRuleList(completion: @escaping (WKContentRuleList?) -> Void) {
        if let cached = cachedRuleList {
            completion(cached)
            return
        }
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: identifier,
            encodedContentRuleList: Self.rulesJSON
        ) { [weak self] list, _ in
            DispatchQueue.main.async {
                self?.cachedRuleList = list
                completion(list)
            }
        }
    }
}
