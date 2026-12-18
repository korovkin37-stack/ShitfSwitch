import AppKit
import ServiceManagement

/// When the last update check ran; throttles the silent one to at most once a day.
private let lastUpdateCheckKey = "lastUpdateCheck"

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
        // The first observation only sets the baseline — logging it would cry "blocked" on every launch.
        if let shownAccess, state != shownAccess {
            logger.info("keyboard access: \(state.logName, privacy: .public)")
        }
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

        let updateTitle = pendingUpdate.map { "Установить ShiftSwitch \($0.version)…" } ?? "Обновление…"
        let updateItem = NSMenuItem(title: updateTitle, action: #selector(checkForUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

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

    // MARK: - Updates from GitHub releases

    @objc func checkForUpdates() {
        guard !checkingForUpdates else { return }
        checkingForUpdates = true
        Task.detached { [weak self] in
            let result = Result { try UpdateChecker.latestRelease() }
            guard let self else { return }
            await MainActor.run { self.updateCheckFinished(result, announce: true) }
        }
    }

    /// The silent check at launch: at most once a day, and only when it finds something newer
    /// does the menu item change.
    func checkForUpdatesIfNeeded() {
        let last = UserDefaults.standard.double(forKey: lastUpdateCheckKey)
        guard Date().timeIntervalSince1970 - last > 24 * 60 * 60 else { return }
        Task.detached { [weak self] in
            let result = Result { try UpdateChecker.latestRelease() }
            guard let self else { return }
            await MainActor.run { self.updateCheckFinished(result, announce: false) }
        }
    }

    @MainActor
    private func updateCheckFinished(_ result: Result<GitHubRelease, Error>, announce: Bool) {
        checkingForUpdates = false
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastUpdateCheckKey)
        switch result {
        case .failure(let error):
            logger.error("update check failed: \(error.localizedDescription, privacy: .public)")
            if announce { showInfoAlert(title: "ShiftSwitch не смог проверить обновления", body: error.localizedDescription) }
        case .success(let release):
            guard UpdateChecker.isNewer(release.version, than: UpdateChecker.currentVersion) else {
                pendingUpdate = nil
                if announce { showInfoAlert(title: "ShiftSwitch \(UpdateChecker.currentVersion) — последний релиз \(release.tag)", body: "Новее не найдено.") }
                return
            }
            pendingUpdate = release
            logger.info("update available: \(release.version, privacy: .public)")
            if announce { offerInstall(release) }
        }
    }

    private func offerInstall(_ release: GitHubRelease) {
        let alert = NSAlert()
        alert.messageText = "ShiftSwitch \(release.version)"
        alert.informativeText = "Установлена версия \(UpdateChecker.currentVersion). Доступно обновление."
        alert.addButton(withTitle: "Установить и перезапустить")
        alert.addButton(withTitle: "Открыть страницу релиза")
        alert.addButton(withTitle: "Не сейчас")
        switch runAlert(alert) {
        case .alertFirstButtonReturn:
            installUpdate(release)
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(release.pageURL)
        default:
            break
        }
    }

    /// Downloads the release archive, swaps the bundles and relaunches. The helper shell has to
    /// open the new copy after this one exits, or the singleton guard in main() shuts it down; it
    /// also puts the previous version back if the new one does not come up.
    private func installUpdate(_ release: GitHubRelease) {
        Task.detached { [weak self] in
            guard let self else { return }
            do {
                let backup = try UpdateInstaller.install(release)
                let script = try UpdateInstaller.relaunchScript(app: Bundle.main.bundleURL, backup: backup)
                let helper = Process()
                helper.executableURL = URL(fileURLWithPath: "/bin/sh")
                helper.arguments = ["-c", script]
                try helper.run()
                await MainActor.run { NSApp.terminate(nil) }
            } catch {
                logger.error("update install failed: \(error.localizedDescription, privacy: .public)")
                await MainActor.run {
                    self.showInfoAlert(title: "Не удалось установить ShiftSwitch \(release.version)", body: error.localizedDescription)
                }
            }
        }
    }

    private func showInfoAlert(title: String, body: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.addButton(withTitle: "OK")
        runAlert(alert)
    }

    /// A menu bar app is rarely the frontmost one when it has something to say: bring the dialog
    /// forward, and hand the focus back once it is answered.
    @discardableResult
    private func runAlert(_ alert: NSAlert) -> NSApplication.ModalResponse {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        let answer = alert.runModal()
        NSApp.deactivate()
        return answer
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
