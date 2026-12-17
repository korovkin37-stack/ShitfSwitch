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
    }

    static func load(from defaults: UserDefaults = .standard) -> Settings {
        let stored = (defaults.object(forKey: Key.shortcut) as? Int).map(Modifiers.init(rawValue:)) ?? []
        return Settings(
            // A shortcut of fewer than two keys would fire on every lone ⌘ — fall back to the default.
            shortcut: stored.count >= ShortcutRecorder.minimumKeyCount ? stored : .defaultShortcut,
            showsBadge: defaults.object(forKey: Key.showsBadge) as? Bool ?? true,
            launchAtLoginDecided: defaults.bool(forKey: Key.launchAtLoginDecided)
        )
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(shortcut.rawValue, forKey: Key.shortcut)
        defaults.set(showsBadge, forKey: Key.showsBadge)
        defaults.set(launchAtLoginDecided, forKey: Key.launchAtLoginDecided)
    }
}
