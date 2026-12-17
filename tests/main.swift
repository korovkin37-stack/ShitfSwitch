import CoreGraphics
import Foundation

var failures = 0

func expect(_ actual: Bool, equals expected: Bool, _ step: String) {
    if actual != expected {
        failures += 1
        print("  FAIL \(step) → \(actual)")
    }
}

func scenario(_ name: String, _ body: () -> Void) {
    print("• \(name)")
    body()
}

/// Feeds the sequence to a fresh tracker and expects it never to switch.
func expectNever(_ name: String, shortcut: Modifiers = .defaultShortcut, _ states: [ModifierState], interruptsAfter: Set<Int> = []) {
    scenario(name) {
        var tracker = ComboTracker(shortcut: shortcut)
        for (index, state) in states.enumerated() {
            expect(tracker.update(with: state), equals: false, "step \(index)")
            if interruptsAfter.contains(index) { tracker.interrupt() }
        }
    }
}

/// Feeds the sequence to a recorder and returns its first outcome other than `.waiting`.
func feed(_ recorder: inout ShortcutRecorder, _ states: [ModifierState], keyDownAfter: [Int: UInt16] = [:]) -> ShortcutRecorder.Outcome {
    for (index, state) in states.enumerated() {
        let outcome = recorder.update(with: state)
        if outcome != .waiting { return outcome }
        if let keyCode = keyDownAfter[index] {
            let keyOutcome = recorder.keyDown(keyCode: keyCode)
            if keyOutcome != .waiting { return keyOutcome }
        }
    }
    return .waiting
}

func record(_ name: String, _ states: [ModifierState], keyDownAfter: [Int: UInt16] = [:], equals expected: ShortcutRecorder.Outcome) {
    scenario(name) {
        var recorder = ShortcutRecorder()
        let outcome = feed(&recorder, states, keyDownAfter: keyDownAfter)
        expect(outcome == expected, equals: true, "got \(outcome)")
    }
}

let none = ModifierState()
let cmd = ModifierState(held: .command)
let shift = ModifierState(held: .shift)
let ctrl = ModifierState(held: .control)
let opt = ModifierState(held: .option)
let cmdShift = ModifierState(held: [.command, .shift])
let ctrlShift = ModifierState(held: [.control, .shift])
let optShift = ModifierState(held: [.option, .shift])
let cmdCtrlShift = ModifierState(held: [.command, .control, .shift])
let key3: UInt16 = 20
let escape: UInt16 = 53

scenario("⌘⇧ released alone switches exactly once (⇧ released first)") {
    var t = ComboTracker(shortcut: .defaultShortcut)
    expect(t.update(with: cmd), equals: false, "⌘ down")
    expect(t.update(with: cmdShift), equals: false, "⇧ down")
    expect(t.update(with: cmdShift), equals: false, "modifier auto-repeat while held")
    expect(t.update(with: cmd), equals: true, "⇧ up switches")
    expect(t.update(with: none), equals: false, "⌘ up does nothing")
}

scenario("⌘⇧ released alone switches exactly once (⌘ released first, ⇧ first in)") {
    var t = ComboTracker(shortcut: .defaultShortcut)
    expect(t.update(with: shift), equals: false, "⇧ down")
    expect(t.update(with: cmdShift), equals: false, "⌘ down")
    expect(t.update(with: shift), equals: true, "⌘ up switches")
    expect(t.update(with: none), equals: false, "⇧ up does nothing")
}

scenario("⌘ held, ⇧ tapped twice → two switches") {
    var t = ComboTracker(shortcut: .defaultShortcut)
    expect(t.update(with: cmd), equals: false, "⌘ down")
    expect(t.update(with: cmdShift), equals: false, "⇧ down")
    expect(t.update(with: cmd), equals: true, "⇧ up")
    expect(t.update(with: cmdShift), equals: false, "⇧ down again")
    expect(t.update(with: cmd), equals: true, "⇧ up again")
    expect(t.update(with: none), equals: false, "⌘ up")
}

scenario("a fresh chord after a cancelled one still switches") {
    var t = ComboTracker(shortcut: .defaultShortcut)
    expect(t.update(with: cmdShift), equals: false, "chord")
    t.interrupt()
    expect(t.update(with: cmd), equals: false, "⇧ up after a cancelled chord")
    expect(t.update(with: cmdShift), equals: false, "⇧ down again")
    expect(t.update(with: cmd), equals: true, "⇧ up switches")
}

expectNever("single modifiers never switch", [cmd, none, shift, none, shift, none])
expectNever("⌘⇧3 (screenshot) does not switch", [cmd, cmdShift, cmd, none], interruptsAfter: [1])
expectNever("⇧⌘Z (redo) does not switch", [shift, cmdShift, shift, none], interruptsAfter: [1])
expectNever("⌘⇧ with ⌃ does not switch (⌃ first)", [ctrl, cmdCtrlShift, cmdShift, none])
expectNever("⌘⇧ with ⌃ does not switch (⌃ last)", [cmdShift, cmdCtrlShift, cmdShift, none])
expectNever("⌘⇧-click does not switch", [cmdShift, none], interruptsAfter: [0])
expectNever("⇧-selection followed by ⌘C does not switch", [shift, cmdShift, shift, none], interruptsAfter: [0, 1])

scenario("a custom ⌃⇧ shortcut switches, and ⌘⇧ no longer does") {
    let ctrlShiftShortcut = Modifiers([.control, .shift])
    var t = ComboTracker(shortcut: ctrlShiftShortcut)
    expect(t.update(with: ctrl), equals: false, "⌃ down")
    expect(t.update(with: ctrlShift), equals: false, "⇧ down")
    expect(t.update(with: ctrl), equals: true, "⇧ up switches")
    expect(t.update(with: none), equals: false, "⌃ up")
    for state in [cmd, cmdShift, cmd, none] {
        expect(t.update(with: state), equals: false, "⌘⇧ is no longer the shortcut")
    }
}
expectNever("⌃⇧Tab (previous tab) does not switch with a ⌃⇧ shortcut", shortcut: [.control, .shift], [ctrl, ctrlShift, ctrl, none], interruptsAfter: [1])
expectNever("⌃⇧⌘ (three keys) does not switch with a ⌃⇧ shortcut", shortcut: [.control, .shift], [ctrlShift, cmdCtrlShift, ctrlShift, none])
expectNever("⌃ alone does not switch with a ⌃⇧ shortcut", shortcut: [.control, .shift], [ctrl, none])
expectNever("⌥⇧ with ⌘ does not switch with an ⌥⇧ shortcut", shortcut: [.option, .shift], [optShift, ModifierState(held: [.command, .option, .shift]), optShift, none])

scenario("shortcut symbols follow the macOS order ⌃ ⌥ ⇧ ⌘") {
    expect(Modifiers([.command, .shift]).symbol == "⇧⌘", equals: true, "⇧⌘")
    expect(Modifiers([.control, .shift]).symbol == "⌃⇧", equals: true, "⌃⇧")
    expect(Modifiers([.option, .shift]).symbol == "⌥⇧", equals: true, "⌥⇧")
    expect(Modifiers([.option, .command, .shift]).symbol == "⌥⇧⌘", equals: true, "⌥⇧⌘")
    expect(Modifiers.defaultShortcut.symbol == "⇧⌘", equals: true, "default is ⇧⌘")
}

record("recorder: ⌃⇧ pressed and released", [ctrl, ctrlShift, ctrl], equals: .recorded([.control, .shift]))
record("recorder: ⇧⌥ with ⇧ first in", [shift, optShift, shift], equals: .recorded([.option, .shift]))
record("recorder: three keys are recorded as three", [cmd, cmdShift, cmdCtrlShift, cmdShift], equals: .recorded([.command, .control, .shift]))
record("recorder: a lone ⌥ is not a shortcut", [opt, none], equals: .waiting)
record("recorder: a regular key in the middle spoils the press", [cmd, cmdShift, cmd, none], keyDownAfter: [1: key3], equals: .waiting)
scenario("recorder: Esc gives up right away") {
    var recorder = ShortcutRecorder()
    expect(recorder.keyDown(keyCode: escape) == .cancelled, equals: true, "Esc")
}
record("recorder: Esc gives up in the middle of a press", [cmd, cmdShift], keyDownAfter: [1: escape], equals: .cancelled)
record("recorder: repeats while held do not spoil the press", [ctrlShift, ctrlShift, ctrl], equals: .recorded([.control, .shift]))
record("recorder: a spoiled press is followed by a clean one", [cmd, cmdShift, cmd, none, ctrl, ctrlShift, ctrl], keyDownAfter: [1: key3], equals: .recorded([.control, .shift]))

scenario("modifier flags are parsed from raw keyboard event flags") {
    // NX_SHIFTMASK | NX_COMMANDMASK | NX_DEVICELCMDKEYMASK | NX_DEVICERSHIFTKEYMASK: left ⌘ + right ⇧
    let both = ModifierState(flags: CGEventFlags(rawValue: 0x00020000 | 0x00100000 | 0x08 | 0x04))
    expect(both == cmdShift, equals: true, "left ⌘ + right ⇧")
    let all = ModifierState(flags: CGEventFlags(rawValue: 0x00020000 | 0x00100000 | 0x00040000 | 0x00080000 | 0x00800000))
    expect(all.held == [.command, .shift, .control, .option, .function], equals: true, "every modifier is recognised")
    let capsOnly = ModifierState(flags: CGEventFlags(rawValue: 0x00010000))
    expect(capsOnly == none, equals: true, "caps lock is ignored")
}

print(failures == 0 ? "All ComboTracker tests passed." : "\(failures) ComboTracker test(s) FAILED.")
exit(failures == 0 ? 0 : 1)
