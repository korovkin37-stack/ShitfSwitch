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

    /// The language code, with a warning sign for as long as macOS keeps the app from the keyboard.
    func refreshStatusBar() {
        let state = access
        if state != shownAccess { logger.info("keyboard access: \(state.logName, privacy: .public)") }
        shownAccess = state
        let code = InputSources.current()?.code ?? "…"
        statusItem?.button?.title = state == .noPermission ? "\(code) ⚠︎" : code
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

        switch access {
        case .listening:
            menu.addItem(infoItem("Доступ к клавишам: есть"))
        case .noPermission:
            menu.addItem(infoItem("Доступ к клавишам: нет"))
            let allowItem = NSMenuItem(title: "Разрешить…", action: #selector(requestAccess), keyEquivalent: "")
            allowItem.target = self
            menu.addItem(allowItem)
        case .secureInput:
            menu.addItem(infoItem("Защищённый ввод: сочетание временно не работает"))
        }

        menu.addItem(.separator())

        let badgeItem = NSMenuItem(title: "Индикатор у курсора", action: #selector(toggleBadge), keyEquivalent: "")
        badgeItem.target = self
        badgeItem.state = settings.showsBadge ? .on : .off
        menu.addItem(badgeItem)

        let shortcutTitle = isRecording ? "Отменить выбор сочетания" : "Сочетание клавиш: \(settings.shortcut.symbol)"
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

        refreshStatusBar()
    }

    /// A line of text without an action; the menu greys such items out on its own.
    private func infoItem(_ title: String) -> NSMenuItem {
        NSMenuItem(title: title, action: nil, keyEquivalent: "")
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
        settings.launchAtLoginDecided = true   // the user has spoken; the app will not decide for them again
        settings.save()
        setLaunchAtLogin(!launchesAtLogin)
    }

    @objc func quit() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Launch at login

    var launchesAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns false if macOS refused, with the reason in the log.
    @discardableResult
    func setLaunchAtLogin(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            logger.error("could not turn launch at login \(enabled ? "on" : "off", privacy: .public): \(error.localizedDescription, privacy: .public)")
            return false
        }
        logger.info("launch at login status: \(SMAppService.mainApp.status.logName, privacy: .public)")
        return true
    }
}

extension SwitchController: NSMenuItemValidation {
    // Recording needs the keyboard events themselves: without them the hint would never go away.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(changeShortcut): isRecording || access == .listening
        default: true
        }
    }
}

extension AccessState {
    var logName: String {
        switch self {
        case .listening: "listening"
        case .noPermission: "blocked (no permission or no event tap)"
        case .secureInput: "secure input is on"
        }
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
