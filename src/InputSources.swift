import Carbon

/// The keyboard layouts enabled in System Settings — the same list Ctrl+Space cycles through.
enum InputSources {
    struct Layout {
        let source: TISInputSource
        let id: String
        let name: String
        /// Language codes of the layout, e.g. ["en"].
        let languages: [String]

        /// "EN" — short enough for the menu bar.
        var code: String { (languages.first ?? String(name.prefix(2))).uppercased() }
    }

    struct Change: CustomStringConvertible {
        let from: String
        let to: String

        var description: String { "\(from) → \(to)" }
    }

    static func keyboardLayouts() -> [Layout] {
        let filter = [kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout] as CFDictionary
        let sources = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
        return sources.map(layout)
    }

    static func current() -> Layout? {
        layout(TISCopyCurrentKeyboardInputSource().takeRetainedValue())
    }

    /// Selects the layout that follows the current one. Returns nil when there is only one layout to choose from.
    static func selectNext() -> Change? {
        let layouts = keyboardLayouts()
        guard layouts.count > 1 else { return nil }

        let currentID = current()?.id
        let index = layouts.firstIndex { $0.id == currentID } ?? -1
        let next = layouts[(index + 1) % layouts.count]
        let from = current()?.name ?? "?"
        select(next)
        return Change(from: from, to: next.name)
    }

    static func select(_ layout: Layout) {
        TISSelectInputSource(layout.source)
    }

    private static func layout(_ source: TISInputSource) -> Layout {
        Layout(
            source: source,
            id: property(kTISPropertyInputSourceID, of: source) as? String ?? "",
            name: property(kTISPropertyLocalizedName, of: source) as? String ?? "?",
            languages: property(kTISPropertyInputSourceLanguages, of: source) as? [String] ?? []
        )
    }

    /// TISGetInputSourceProperty hands back a bare pointer that is really a CFTypeRef.
    private static func property(_ key: CFString, of source: TISInputSource) -> AnyObject? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue()
    }
}
