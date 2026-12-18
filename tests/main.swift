import CoreGraphics
import Foundation

var failures = 0

func expect(_ actual: Bool, equals expected: Bool, _ step: String) {
    if actual != expected {
        failures += 1
        print("  FAIL \(step) → \(actual)")
    }
}

func scenario(_ name: String, _ body: () throws -> Void) {
    print("• \(name)")
    do { try body() } catch {
        failures += 1
        print("  FAIL \(name) → threw \(error)")
    }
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

// MARK: - Updates

scenario("versions compare component by component") {
    expect(UpdateChecker.isNewer("1.0.2", than: "1.0.1"), equals: true, "a patch newer")
    expect(UpdateChecker.isNewer("1.0.1", than: "1.0.2"), equals: false, "a patch older")
    expect(UpdateChecker.isNewer("1.0.2", than: "1.0.2"), equals: false, "the same version")
    expect(UpdateChecker.isNewer("1.0.10", than: "1.0.9"), equals: true, "ten beats nine")
    expect(UpdateChecker.isNewer("1.1", than: "1.0.9"), equals: true, "a minor beats a patch")
    expect(UpdateChecker.isNewer("2.0", than: "1.99.99"), equals: true, "a major wins")
    expect(UpdateChecker.isNewer("1.0.1", than: "1.0"), equals: true, "a patch over a bare minor")
}

scenario("a release is parsed from the GitHub API JSON") {
    let json = """
    {
      "tag_name": "v1.0.2",
      "html_url": "https://github.com/korovkin37-stack/ShitfSwitch/releases/tag/v1.0.2",
      "assets": [
        { "name": "SHA256SUMS.txt", "browser_download_url": "https://github.com/korovkin37-stack/ShitfSwitch/releases/download/v1.0.2/SHA256SUMS.txt" },
        { "name": "ShiftSwitch-1.0.2-macOS.zip", "browser_download_url": "https://github.com/korovkin37-stack/ShitfSwitch/releases/download/v1.0.2/ShiftSwitch-1.0.2-macOS.zip" }
      ]
    }
    """.data(using: .utf8)!
    let release = try UpdateChecker.parseRelease(json)
    expect(release.version == "1.0.2", equals: true, "the version without the v")
    expect(release.tag == "v1.0.2", equals: true, "the tag is kept")
    expect(release.archiveURL?.lastPathComponent == "ShiftSwitch-1.0.2-macOS.zip", equals: true, "the zip is picked over the rest")
    expect(release.pageURL.absoluteString == "https://github.com/korovkin37-stack/ShitfSwitch/releases/tag/v1.0.2", equals: true, "the page url")
}

scenario("a release without a zip asset has no archive") {
    let json = #"{"tag_name": "v2.0", "html_url": "https://example.com", "assets": []}"#.data(using: .utf8)!
    let release = try UpdateChecker.parseRelease(json)
    expect(release.archiveURL == nil, equals: true, "no archive")
}

scenario("a payload without a tag is rejected") {
    let json = #"{"tag_name": 42}"#.data(using: .utf8)!
    var threw = false
    do { _ = try UpdateChecker.parseRelease(json) } catch { threw = true }
    expect(threw, equals: true, "a bad payload throws")
}

scenario("only GitHub's own servers are trusted") {
    expect(UpdateChecker.trustedURL("https://github.com/owner/repo/releases/download/v1/a.zip") != nil, equals: true, "github.com")
    expect(UpdateChecker.trustedURL("https://objects.githubusercontent.com/a.zip") != nil, equals: true, "where GitHub keeps the downloads")
    expect(UpdateChecker.trustedURL("http://github.com/a.zip") == nil, equals: true, "plain http")
    expect(UpdateChecker.trustedURL("https://example.com/a.zip") == nil, equals: true, "another host")
    expect(UpdateChecker.trustedURL("https://github.com.example.com/a.zip") == nil, equals: true, "a host that merely starts like GitHub")
    expect(UpdateChecker.trustedURL("https://github.com@example.com/a.zip") == nil, equals: true, "GitHub in the user-info part")
    expect(UpdateChecker.trustedURL("file:///tmp/a.zip") == nil, equals: true, "a local file")
}

scenario("a release whose archive lives elsewhere has no archive") {
    let json = #"{"tag_name": "v2.0", "html_url": "https://example.com/fake", "assets": [{"name": "a.zip", "browser_download_url": "https://example.com/a.zip"}]}"#.data(using: .utf8)!
    let release = try UpdateChecker.parseRelease(json)
    expect(release.archiveURL == nil, equals: true, "the foreign zip is ignored")
    expect(release.pageURL.absoluteString == "https://github.com/korovkin37-stack/ShitfSwitch/releases", equals: true, "the foreign page gives way to the repository")
}

scenario("the relaunch script quotes its paths and stays inside the app's folder") {
    let script = try UpdateInstaller.relaunchScript(
        app: URL(fileURLWithPath: "/tmp/a'b/ShiftSwitch.app"),
        backup: URL(fileURLWithPath: "/tmp/a'b/.ShiftSwitch-update-1/ShiftSwitch-previous.app")
    )
    expect(script.contains("APP='/tmp/a'\\''b/ShiftSwitch.app'"), equals: true, "a quote in the path is escaped")
    expect(script.contains("/usr/bin/open \"$APP\""), equals: true, "the app is opened by the quoted variable")
    var refused = false
    do {
        _ = try UpdateInstaller.relaunchScript(
            app: URL(fileURLWithPath: "/tmp/x.app"),
            backup: URL(fileURLWithPath: "/tmp/elsewhere/ShiftSwitch-previous.app")
        )
    } catch { refused = true }
    expect(refused, equals: true, "a backup outside the staging folder is refused")
}

// The install itself is tried on a copy of the freshly built app; build.sh passes its path in.

let builtApp = ProcessInfo.processInfo.environment["SHIFT_SWITCH_APP"].map { URL(fileURLWithPath: $0) }

func makeSandbox() throws -> URL {
    let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("ShiftSwitch-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
    return sandbox
}

func zip(_ source: URL, to archive: URL) throws {
    let ditto = Process()
    ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    ditto.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", source.path, archive.path]
    try ditto.run()
    ditto.waitUntilExit()
    expect(ditto.terminationStatus == 0, equals: true, "the test archive is packed")
}

scenario("an update replaces the app and keeps the previous version beside it") {
    guard let builtApp else { print("  skipped: no built app to install from"); return }
    let fm = FileManager.default
    let sandbox = try makeSandbox()
    defer { try? fm.removeItem(at: sandbox) }

    let archive = sandbox.appendingPathComponent("ShiftSwitch-9.9.9-macOS.zip")
    try zip(builtApp, to: archive)
    let installed = sandbox.appendingPathComponent("ShiftSwitch.app")
    try fm.copyItem(at: builtApp, to: installed)

    let release = GitHubRelease(version: "9.9.9", tag: "v9.9.9", pageURL: URL(string: "https://github.com")!, archiveURL: archive)
    let backup = try UpdateInstaller.install(release, replacing: installed)

    expect(UpdateInstaller.carriesValidSignature(installed), equals: true, "the new copy is in place")
    expect(UpdateInstaller.carriesValidSignature(backup), equals: true, "the previous version is kept intact")
    expect(backup.lastPathComponent == UpdateInstaller.backupName, equals: true, "under the backup name")
    let inTheOpen = try fm.contentsOfDirectory(atPath: sandbox.path).filter { !$0.hasPrefix(".") }.sorted()
    expect(inTheOpen == [archive.lastPathComponent, "ShiftSwitch.app"], equals: true, "nothing is left in the open")
}

scenario("a tampered archive is refused and the installed app is left alone") {
    guard let builtApp else { print("  skipped: no built app to install from"); return }
    let fm = FileManager.default
    let sandbox = try makeSandbox()
    defer { try? fm.removeItem(at: sandbox) }

    let tampered = sandbox.appendingPathComponent("tampered/ShiftSwitch.app")
    try fm.createDirectory(at: tampered.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.copyItem(at: builtApp, to: tampered)
    try Data().write(to: tampered.appendingPathComponent("Contents/Info.plist"))   // the seal no longer holds
    let archive = sandbox.appendingPathComponent("bad.zip")
    try zip(tampered, to: archive)
    let installed = sandbox.appendingPathComponent("ShiftSwitch.app")
    try fm.copyItem(at: builtApp, to: installed)

    let release = GitHubRelease(version: "9.9.9", tag: "v9.9.9", pageURL: URL(string: "https://github.com")!, archiveURL: archive)
    var refused = false
    do {
        _ = try UpdateInstaller.install(release, replacing: installed)
    } catch UpdateInstaller.InstallError.invalidSignature {
        refused = true
    }
    expect(refused, equals: true, "the tampered archive is refused")
    expect(UpdateInstaller.carriesValidSignature(installed), equals: true, "the installed app is untouched")
    let staged = try fm.contentsOfDirectory(atPath: sandbox.path).filter { $0.hasPrefix(".ShiftSwitch-update-") }
    expect(staged.isEmpty, equals: true, "nothing is staged")
    expect(UpdateInstaller.carriesValidSignature(sandbox) == false, equals: true, "a folder that is not a bundle does not pass either")
}

print(failures == 0 ? "All ComboTracker tests passed." : "\(failures) ComboTracker test(s) FAILED.")
exit(failures == 0 ? 0 : 1)
