import Foundation

/// What the user chose in the menu bar; kept in the app's defaults.
struct Settings {
    var shortcut: Modifiers
    var showsBadge: Bool
    /// Set once launch at login has been settled — by the first-launch registration or by the menu
    /// toggle — so that the app never decides it for the user again.
    var launchAtLoginDecided: Bool

    private enum Key {
        static let shortcut = "shortcut"
        static let showsBadge = "showsBadge"
        static let launchAtLoginDecided = "launchAtLoginDecided"
        /// What 1.0.0 called the flag before it gained its "decided" meaning.
        static let legacyLaunchAtLogin = "didEnableLaunchAtLogin"
    }

    static func load(from defaults: UserDefaults = .standard) -> Settings {
        let stored = (defaults.object(forKey: Key.shortcut) as? Int).map(Modifiers.init(rawValue:)) ?? []
        return Settings(
            // A shortcut of fewer than two keys would fire on every lone ⌘ — fall back to the default.
            shortcut: stored.count >= ShortcutRecorder.minimumKeyCount ? stored : .defaultShortcut,
            showsBadge: defaults.object(forKey: Key.showsBadge) as? Bool ?? true,
            // 1.0.0 kept the decision under another key: an upgrader who turned launch at
            // login off in the menu keeps that choice instead of being registered again.
            launchAtLoginDecided: defaults.object(forKey: Key.launchAtLoginDecided) as? Bool
                ?? defaults.bool(forKey: Key.legacyLaunchAtLogin)
        )
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(shortcut.rawValue, forKey: Key.shortcut)
        defaults.set(showsBadge, forKey: Key.showsBadge)
        defaults.set(launchAtLoginDecided, forKey: Key.launchAtLoginDecided)
    }
}
