import AppKit

/// 根据 macOS 系统浅色/深色外观动态切换 Hydrogen 的 Dock 应用图标
final class AppearanceIconManager {
    static let shared = AppearanceIconManager()

    private var appearanceObservation: NSKeyValueObservation?
    private var themeObserver: NSObjectProtocol?

    private init() {}

    func start() {
        applyCurrentIcon()

        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.applyCurrentIcon()
            }
        }

        themeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.applyCurrentIcon()
        }
    }

    func applyCurrentIcon() {
        let isDark = isSystemDarkAppearance()
        let candidates = isDark
            ? [("AppIcon-Dark", "icns"), ("AppIcon-Dark-1024", "png")]
            : [("AppIcon-Light", "icns"), ("AppIcon-Light-1024", "png")]

        for (name, ext) in candidates {
            if let url = Bundle.main.url(forResource: name, withExtension: ext),
               let image = NSImage(contentsOf: url) {
                NSApp.applicationIconImage = image
                return
            }
        }
    }

    private func isSystemDarkAppearance() -> Bool {
        if let app = NSApp {
            let match = app.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua
        }
        let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle")
        return style?.lowercased() == "dark"
    }

    deinit {
        appearanceObservation?.invalidate()
        if let observer = themeObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }
}
