import AppKit
import Carbon
import os
import ServiceManagement

let logger = Logger(subsystem: "com.vinnineo.ShiftSwitch", category: "app")

/// Whether the shortcut can work right now, and if not, what is in the way.
enum AccessState: Equatable {
    case listening
    case noPermission
    /// A password field or the like has focus: macOS withholds keyboard events from event taps.
    case secureInput
}

@main
struct ShiftSwitchMain {
    @MainActor
    static func main() {
        // `ShiftSwitch --next` switches the layout once and exits — handy for testing without the event tap.
        if CommandLine.arguments.contains("--next") {
            print(InputSources.selectNext().map { "\($0)" } ?? "Only one keyboard layout is enabled — nothing to switch.")
            return
        }

        // `ShiftSwitch --check-updates` prints the installed and the newest version and exits.
        if CommandLine.arguments.contains("--check-updates") {
            let installed = UpdateChecker.currentVersion
            do {
                let release = try UpdateChecker.latestRelease()
                let verdict = UpdateChecker.isNewer(release.version, than: installed) ? "update available" : "up to date"
                print("Installed \(installed), latest \(release.tag) — \(verdict)")
                if let archive = release.archiveURL { print("Archive: \(archive)") }
            } catch {
                print("Update check failed: \(error.localizedDescription)")
                exit(1)
            }
            return
        }

        // A second copy of the app would switch the layout a second time.
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        let siblings = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        guard bundleID.isEmpty || siblings.isEmpty else { return }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = SwitchController()
        controller.start()
        withExtendedLifetime(controller) { app.run() }
    }
}

/// Listens to modifier keys through a listen-only event tap and switches the layout when the
/// user's shortcut is pressed on its own. The menu bar side lives in SwitchController+Menu.swift.
@MainActor
final class SwitchController: NSObject {
    var settings: Settings
    var tracker: ComboTracker
    /// Non-nil while the user is choosing a new shortcut.
    var recorder: ShortcutRecorder?
    let badge = LayoutBadge()
    let menu = NSMenu()
    var statusItem: NSStatusItem?
    var eventTap: CFMachPort?
    var retryTimer: Timer?
    private var accessTimer: Timer?
    private var layoutObserver: NSObjectProtocol?
    /// The access state the status item was last drawn for.
    var shownAccess: AccessState?
    /// The newest GitHub release, once a check has found one newer than the installed version.
    var pendingUpdate: GitHubRelease?
    /// True while an update check is in flight.
    var checkingForUpdates = false

    override init() {
        settings = Settings.load()
        tracker = ComboTracker(shortcut: settings.shortcut)
        super.init()
    }

    var isRecording: Bool { recorder != nil }

    var access: AccessState {
        let tapIsUp = eventTap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
        guard CGPreflightListenEventAccess(), tapIsUp else { return .noPermission }
        return IsSecureEventInputEnabled() ? .secureInput : .listening
    }

    func start() {
        setUpStatusBar()
        observeLayoutChanges()
        enableLaunchAtLoginOnce()
        // Nothing tells us when the permission is taken away or macOS switches the tap off.
        accessTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            MainActor.assumeIsolated { self.checkAccess() }
        }
        checkForUpdatesIfNeeded()

        if installEventTap() { return }

        logger.info("waiting for the Input Monitoring permission")
        CGRequestListenEventAccess()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated {
                if self.installEventTap() {
                    self.retryTimer?.invalidate()
                    self.retryTimer = nil
                }
            }
        }
    }

    // MARK: - Layout changes from anywhere (our shortcut, Ctrl+Space, the system menu, another app)

    private func observeLayoutChanges() {
        layoutObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.layoutDidChange() }
        }
    }

    private func layoutDidChange() {
        if let layout = InputSources.current() {
            logger.info("current layout: \(layout.name, privacy: .public) (\(layout.code, privacy: .public))")
        }
        refreshStatusBar()
    }

    func switchLayout() {
        guard let change = InputSources.selectNext() else {
            logger.info("nothing to switch to")
            return
        }
        logger.info("switched \(change.from, privacy: .public) → \(change.to, privacy: .public)")
        if settings.showsBadge { badge.show(change.to, near: NSEvent.mouseLocation) }
    }

    // MARK: - Choosing a new shortcut

    func startRecording() {
        recorder = ShortcutRecorder()
        tracker = ComboTracker(shortcut: settings.shortcut)
        badge.show("Нажмите новое сочетание клавиш  ·  Esc — отмена", near: NSEvent.mouseLocation, fontSize: 15, hideAfter: nil)
    }

    func stopRecording() {
        recorder = nil
        badge.dismiss()
    }

    private func finishRecording(_ outcome: ShortcutRecorder.Outcome) {
        recorder = nil
        guard case .recorded(let shortcut) = outcome else {
            tracker = ComboTracker(shortcut: settings.shortcut)
            badge.dismiss()
            return
        }
        settings.shortcut = shortcut
        settings.save()
        tracker = ComboTracker(shortcut: shortcut)
        logger.info("shortcut is now \(shortcut.symbol, privacy: .public)")
        badge.show(shortcut.symbol, near: NSEvent.mouseLocation)
    }

    // MARK: - Launch at login

    /// The app starts with the Mac from the first launch on, unless the user turns it off in the menu.
    private func enableLaunchAtLoginOnce() {
        guard !settings.launchAtLoginDecided else { return }
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval:
            break   // already registered, nothing left to ask macOS for
        default:
            // Only remembered once macOS has accepted it, so that a failed attempt is retried next launch.
            guard setLaunchAtLogin(true) else { return }
        }
        settings.launchAtLoginDecided = true
        settings.save()
    }

    // MARK: - Event tap

    private func installEventTap() -> Bool {
        guard CGPreflightListenEventAccess() else { return false }

        let eventTypes: [CGEventType] = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = eventTypes.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<SwitchController>.fromOpaque(userInfo).takeUnretainedValue()
            MainActor.assumeIsolated { controller.handle(type, event: event) }
            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            logger.error("could not create the event tap")
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        eventTap = tap
        logger.info("event tap is active")
        refreshStatusBar()
        return true
    }

    private func handle(_ type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            checkAccess()
        case .flagsChanged:
            let state = ModifierState(flags: event.flags)
            if isRecording {
                if let outcome = recorder?.update(with: state), outcome != .waiting { finishRecording(outcome) }
            } else if tracker.update(with: state) {
                switchLayout()
            }
        case .keyDown:
            guard isRecording else {
                tracker.interrupt()
                badge.dismiss()
                return
            }
            // The only key whose code the app ever looks at is Esc, and only while recording.
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            if let outcome = recorder?.keyDown(keyCode: keyCode), outcome != .waiting { finishRecording(outcome) }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            tracker.interrupt()
        default:
            break
        }
    }

    /// Switches a tap that macOS turned off back on and keeps the warning sign in the menu bar honest.
    private func checkAccess() {
        if let eventTap, !CGEvent.tapIsEnabled(tap: eventTap) {
            logger.error("event tap was switched off — switching it back on")
            CGEvent.tapEnable(tap: eventTap, enable: true)
        }
        guard shownAccess != access else { return }
        refreshStatusBar()
    }
}
