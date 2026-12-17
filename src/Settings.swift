import Foundation

/// What the user chose in the menu bar; kept in the app's defaults.
struct Settings {
    var shortcut: Modifiers
    var showsBadge: Bool
    /// Set once the app has registered itself as a login item; after that the menu toggle owns it.
    var didEnableLaunchAtLogin: Bool

    private enum Key {
        static let shortcut = "shortcut"
        static let showsBadge = "showsBadge"
        static let didEnableLaunchAtLogin = "didEnableLaunchAtLogin"
    }

    static func load(from defaults: UserDefaults = .standard) -> Settings {
        let stored = (defaults.object(forKey: Key.shortcut) as? Int).map(Modifiers.init(rawValue:)) ?? []
        return Settings(
            // A shortcut of fewer than two keys would fire on every lone ⌘ — fall back to the default.
            shortcut: stored.count >= ShortcutRecorder.minimumKeyCount ? stored : .defaultShortcut,
            showsBadge: defaults.object(forKey: Key.showsBadge) as? Bool ?? true,
            didEnableLaunchAtLogin: defaults.bool(forKey: Key.didEnableLaunchAtLogin)
        )
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(shortcut.rawValue, forKey: Key.shortcut)
        defaults.set(showsBadge, forKey: Key.showsBadge)
        defaults.set(didEnableLaunchAtLogin, forKey: Key.didEnableLaunchAtLogin)
    }
}
