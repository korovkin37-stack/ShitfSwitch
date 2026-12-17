import Carbon
import CoreGraphics
import Foundation

/// The modifier keys a shortcut can be built from. As an OptionSet the same type is also a set of them:
/// `Modifiers.shift` is the ⇧ key, `[.command, .shift]` is the ⌘⇧ shortcut.
struct Modifiers: OptionSet, Hashable {
    let rawValue: Int

    static let control = Modifiers(rawValue: 1 << 0)
    static let option = Modifiers(rawValue: 1 << 1)
    static let shift = Modifiers(rawValue: 1 << 2)
    static let command = Modifiers(rawValue: 1 << 3)
    static let function = Modifiers(rawValue: 1 << 4)

    /// The shortcut the app starts with.
    static let defaultShortcut = Modifiers([.command, .shift])

    var count: Int { rawValue.nonzeroBitCount }

    /// Written the way macOS does it: ⌃ ⌥ ⇧ ⌘.
    var symbol: String {
        [Modifiers.control, .option, .shift, .command, .function]
            .filter { contains($0) }
            .map(\.keySymbol)
            .joined()
    }

    private var keySymbol: String {
        switch self {
        case .control: "⌃"
        case .option: "⌥"
        case .shift: "⇧"
        case .command: "⌘"
        case .function: "fn"
        default: ""
        }
    }
}

/// The modifier keys that are down right now.
struct ModifierState: Equatable {
    var held = Modifiers()

    init(held: Modifiers = []) {
        self.held = held
    }

    init(flags: CGEventFlags) {
        var held = Modifiers()
        if flags.contains(.maskControl) { held.insert(.control) }
        if flags.contains(.maskAlternate) { held.insert(.option) }
        if flags.contains(.maskShift) { held.insert(.shift) }
        if flags.contains(.maskCommand) { held.insert(.command) }
        if flags.contains(.maskSecondaryFn) { held.insert(.function) }
        self.init(held: held)
    }
}

/// Detects `shortcut` pressed on its own. The switch fires when one of its keys is released and
/// nothing else was pressed while they were all down — so ⌘⇧3, ⌘⇧Z and friends keep working.
struct ComboTracker {
    let shortcut: Modifiers
    private(set) var isChordHeld = false
    private var isCancelled = false

    init(shortcut: Modifiers) {
        self.shortcut = shortcut
    }

    /// Feed the modifier state after a change. Returns true when the layout should be switched.
    mutating func update(with state: ModifierState) -> Bool {
        let held = shortcut.isSubset(of: state.held)
        let shouldSwitch = isChordHeld && !isCancelled && !held
        // Extra modifiers turn the chord into a different shortcut; a cancelled chord stays cancelled.
        let contaminated = !state.held.subtracting(shortcut).isEmpty || (isChordHeld && isCancelled)
        isChordHeld = held
        isCancelled = held && contaminated
        return shouldSwitch
    }

    /// A regular key or a mouse button was pressed while the chord was held.
    mutating func interrupt() {
        if isChordHeld { isCancelled = true }
    }
}

/// Captures a new modifier-only shortcut: feed it modifier changes and key presses until `update`
/// returns `.recorded`. The shortcut is the widest set of keys held in one press — from the first
/// key down to the first key up. Two keys are the minimum: a lone ⌘ or ⇧ is pressed far too often.
struct ShortcutRecorder {
    enum Outcome: Equatable {
        case waiting
        case recorded(Modifiers)
        case cancelled
    }

    static let minimumKeyCount = 2

    private var pressed = Modifiers()
    private var widest = Modifiers()
    private var isTainted = false

    mutating func update(with state: ModifierState) -> Outcome {
        let held = state.held
        defer { pressed = held }

        if held.isEmpty {                  // everything released
            widest = []
            isTainted = false
            return .waiting
        }
        if held.isSuperset(of: pressed) {  // a key went down (or caps lock / auto-repeat toggled)
            widest.formUnion(held)
            return .waiting
        }
        // A key went up: this press is over.
        let outcome: Outcome = isTainted || widest.count < Self.minimumKeyCount ? .waiting : .recorded(widest)
        widest = held
        isTainted = false
        return outcome
    }

    /// A regular key pressed in the middle of a press spoils it; Esc gives up.
    mutating func keyDown(keyCode: UInt16) -> Outcome {
        if keyCode == UInt16(kVK_Escape) { return .cancelled }
        if !pressed.isEmpty { isTainted = true }
        return .waiting
    }
}
