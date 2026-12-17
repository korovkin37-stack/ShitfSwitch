import AppKit
import ServiceManagement

/// The menu bar item: the current layout as its language code, plus a menu to switch layouts
/// and change the settings.
extension SwitchController: NSMenuDelegate {
    func setUpStatusBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        menu.delegate = self
        item.menu = menu
        statusItem = item
        refreshStatusBar()
    }

    /// The language code, with a warning sign as long as the shortcut cannot work for lack of permission.
    func refreshStatusBar() {
        let code = InputSources.current()?.code ?? "…"
        statusItem?.button?.title = CGPreflightListenEventAccess() ? code : "\(code) ⚠︎"
    }

    // The menu is rebuilt every time it opens, so the checkmarks always match the current state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let currentID = InputSources.current()?.id
        for layout in InputSources.keyboardLayouts() {
            let item = NSMenuItem(title: layout.name, action: #selector(selectLayout(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = layout.id
            item.state = layout.id == currentID ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let hasAccess = CGPreflightListenEventAccess()
        let accessItem = NSMenuItem(title: hasAccess ? "Доступ к клавишам: есть" : "Доступ к клавишам: нет", action: nil, keyEquivalent: "")
        menu.addItem(accessItem)
        if !hasAccess {
            let allowItem = NSMenuItem(title: "Разрешить…", action: #selector(requestAccess), keyEquivalent: "")
            allowItem.target = self
            menu.addItem(allowItem)
        }

        menu.addItem(.separator())

        let badgeItem = NSMenuItem(title: "Индикатор у курсора", action: #selector(toggleBadge), keyEquivalent: "")
        badgeItem.target = self
        badgeItem.state = settings.showsBadge ? .on : .off
        menu.addItem(badgeItem)

        let shortcutTitle = isRecording ? "Отменить выбор сочетания" : "Сочетание клавиш:  \(settings.shortcut.symbol)"
        let shortcutItem = NSMenuItem(title: shortcutTitle, action: #selector(changeShortcut), keyEquivalent: "")
        shortcutItem.target = self
        menu.addItem(shortcutItem)

        let loginItem = NSMenuItem(title: "Запускать при входе", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = launchesAtLogin ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Завершить ShiftSwitch", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc func selectLayout(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        guard let layout = InputSources.keyboardLayouts().first(where: { $0.id == id }) else { return }
        InputSources.select(layout)
    }

    /// Asks macOS for the Input Monitoring permission again and takes the user to its settings pane.
    @objc func requestAccess() {
        CGRequestListenEventAccess()
        if let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(pane)
        }
    }

    @objc func toggleBadge() {
        settings.showsBadge.toggle()
        settings.save()
        if !settings.showsBadge { badge.dismiss() }
    }

    @objc func changeShortcut() {
        if isRecording { stopRecording() } else { startRecording() }
    }

    @objc func toggleLaunchAtLogin() {
        setLaunchAtLogin(!launchesAtLogin)
    }

    @objc func quit() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Launch at login

    var launchesAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            logger.error("could not turn launch at login \(enabled ? "on" : "off", privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
        logger.info("launch at login status: \(SMAppService.mainApp.status.logName, privacy: .public)")
    }
}

extension SMAppService.Status {
    var logName: String {
        switch self {
        case .notRegistered: "not registered"
        case .enabled: "enabled"
        case .requiresApproval: "waiting for the user's approval in System Settings"
        case .notFound: "not found"
        @unknown default: "unknown"
        }
    }
}
