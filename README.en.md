# ShiftSwitch

<img src="Resources/AppIcon.png" width="144" alt="ShiftSwitch icon" align="right" />

**Switch keyboard layouts in macOS with a modifier-only shortcut, such as ⇧⌘.**

[По-русски](README.md)

macOS won't let you bind layout switching to modifiers alone: in System Settings, ⌘, ⇧, ⌥ and ⌃ always need a regular key to go with them. ShiftSwitch lifts the restriction: it watches the modifier keys and switches the layout when you press and release the shortcut of your choice.

## Features

- **Any combination of modifiers.** ⇧⌘ by default. Record your own of two or more keys in the menu — ⌥⇧, ⌃⇧, ⌃⌥⌘ — simply by pressing and releasing it.
- **Stays out of the way of real shortcuts.** The switch fires on release, and only if nothing else was touched while the keys were down. ⇧⌘3, ⇧⌘Z and ⌃⇧Tab keep working.
- **Menu bar.** The icon shows the current language — EN, RU… Everything else lives in its menu.
- **Cursor badge.** A small pill with the layout name appears next to the pointer for a second. Can be turned off in the menu.
- **Launch at login.** The app registers itself as a login item on first launch; the same menu turns it off.
- **Updates from GitHub.** The “Обновление…” item in the menu checks the newest release and installs it itself; once a day the check runs silently.
- **Sends nothing.** No keystroke logging; networking is only for update checks — see “Privacy”.

## Install

Requires macOS 13 Ventura or later. The build is universal — Apple Silicon and Intel. Tested on macOS 27.

### Prebuilt

1. Download `ShiftSwitch-<version>-macOS.zip` from [Releases](../../releases) and unpack it.
2. Move `ShiftSwitch.app` to the Applications folder. Leave it there afterwards: the login item remembers the path.
3. The app is signed ad-hoc, with no developer certificate, so macOS cannot verify it and blocks the first launch. Allow it in either of these ways:
   - open the app once, then **System Settings → Privacy & Security → “Open Anyway”**;
   - or strip the download attribute in Terminal:
     ```sh
     xattr -dr com.apple.quarantine /Applications/ShiftSwitch.app
     ```
   On macOS 13–14, right-clicking the app → “Open” works too.
4. The app asks for access to keystrokes. Click “Open System Settings” and enable ShiftSwitch under **Input Monitoring**. If macOS offers to quit and reopen the app, agree.
5. Press and release ⇧⌘ — the layout switches. Until access is granted, the menu bar icon carries a ⚠ and the menu offers “Разрешить…” (“Allow…”).

### From source

You need the Xcode command line tools (`xcode-select --install`). Clone the repository and run, inside its folder:

```sh
./build.sh
open ShiftSwitch.app
```

`build.sh` runs the logic tests, builds `ShiftSwitch.app` next to itself, signs it (ad-hoc) and registers it with the system. Step 4 above is still needed.

## The menu

Click the menu bar icon:

| Item | What it does |
| --- | --- |
| Layout list | Switches to the chosen layout. The current one is check-marked |
| Доступ к клавишам | Whether the Input Monitoring permission is granted |
| Разрешить… | Only shown without access: requests the permission and opens the right System Settings pane |
| Защищённый ввод | Shown while secure input is on somewhere in the system — a password field in focus, for instance. The shortcut does not work meanwhile |
| Индикатор у курсора | Turns the pointer badge on and off |
| Сочетание клавиш | Records a new shortcut. Press and release it; Esc cancels. Unavailable while the app gets no keyboard events |
| Запускать при входе | Launch at login. On from the first launch |
| Обновление… | Checks the newest release on GitHub and offers to install it |
| Завершить ShiftSwitch | Quit |

## Updates

- The menu has an “Обновление…” item: it asks the GitHub API for the newest release and, when it is newer than the installed version, offers to install it. At launch the check runs silently, at most once a day; when an update is out, the item turns into “Установить ShiftSwitch <version>…”.
- Installing: the release archive is downloaded, unpacked into a temporary folder and replaces the running bundle, after which the app relaunches. The bundle path and identifier do not change, so the Input Monitoring permission and the login item survive the update.
- Installing begins only once you confirm it in the dialog; the check itself downloads nothing.
- Before anything is replaced, the downloaded bundle's signature is checked: it has to be intact and to carry the app's identifier. A damaged or foreign archive is refused and the installed app stays as it was.
- The previous version is hidden in a folder next to the new one and put back by itself if the new one does not start.
- Links from the GitHub response are followed only on GitHub's own domains.
- What the check does not prove is who built the update: the app is signed ad-hoc, with no developer certificate. Trust stays with the GitHub account the release comes from.
- An archive downloaded through the API gets no quarantine attribute — no Gatekeeper window appears.
- `ShiftSwitch --check-updates` prints the installed and the newest version and exits — a way to check without the menu.

## Limitations

- A shortcut needs at least two modifiers: a lone ⌘ or ⇧ is pressed far too often to switch layouts.
- Combinations with a regular key — ⌃Space, ⌥Space — macOS binds on its own: System Settings → Keyboard → Keyboard Shortcuts → Input Sources.
- While secure input is on somewhere in the system — a password field in focus, for instance — macOS withholds keyboard events from event taps, so the shortcut does nothing. The menu reports it with the “Защищённый ввод” line.
- Left and right modifiers are not told apart.
- Caps Lock is not supported as a shortcut.
- The interface is in Russian only.

## How it works

- A listen-only `CGEventTap` watches the keyboard: the app sees the events but neither changes nor swallows them.
- The shortcut counts as “pressed on its own” when all of its keys were pressed and released with no other key, mouse button or modifier touched in between.
- The layout is switched through the system `TIS` API. The menu bar icon follows a system notification, so it tracks every way of switching.
- macOS ties the Input Monitoring permission to the app identifier pinned in the signature, so an update never asks for it again.

## Privacy

- The tap hands the app the state of the modifier keys only. The code of a regular key is read solely to recognise Esc while a new shortcut is being recorded.
- Keystrokes are never stored or sent anywhere. Networking is only for updates: a GitHub API request for the newest release — at launch, at most once a day, and it cannot be turned off yet — and the archive download when you agree to an update. A public address, no authorization; as with any request, GitHub sees the IP address.
- Layout names and a few status lines go to the unified log:
  ```sh
  /usr/bin/log stream --info --predicate 'subsystem == "com.vinnineo.ShiftSwitch"'
  ```
  Without `--info` neither `log stream` nor `log show` displays them — the lines are logged at info level.
- The settings — the shortcut and the badge — live in `~/Library/Preferences/com.vinnineo.ShiftSwitch.plist`.

## Development

```sh
./build.sh                    # logic tests and the ShiftSwitch.app build
./scripts/release.sh          # the same plus dist/ShiftSwitch-<version>-macOS.zip
swift scripts/make-icon.swift # redraw the icon into Resources/
```

`ShiftSwitch.app/Contents/MacOS/ShiftSwitch --next` switches the layout once and exits — a way to try switching without the event tap or its permission.

`ShiftSwitch.app/Contents/MacOS/ShiftSwitch --check-updates` prints the installed and the newest version and exits — an update check without the menu.

The archive in a release is built on GitHub and differs from a local one byte for byte: every build gets its own `SHA256SUMS.txt`, and each file covers only its own archive.

| File | Responsibility |
| --- | --- |
| `src/ComboTracker.swift` | Shortcut and recorder logic. No AppKit, covered by tests |
| `src/ShiftSwitch.swift` | Entry point, event tap, layout switching |
| `src/SwitchController+Menu.swift` | Menu bar icon, menu, launch at login |
| `src/LayoutBadge.swift` | The cursor badge |
| `src/InputSources.swift` | Layout list and switching through TIS |
| `src/Settings.swift` | Settings |
| `src/UpdateChecker.swift` | Update checks against GitHub and installation |
| `tests/main.swift` | Logic tests |

The version lives in `Info.plist`. To cut a release, update it and `CHANGELOG.md`, then either push a `v<version>` tag or start the Release workflow by hand — **Actions → Release → Run workflow**. GitHub Actions builds the archive, creates the tag if it is missing, and publishes a release with both.

## License

[MIT](LICENSE)
