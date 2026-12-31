<p align="center">
  <img src="assets/icon.png" width="128" alt="Shorty icon">
</p>

<h1 align="center">Shorty</h1>

<p align="center">
  <b>A keyboard launcher for your Mac that keeps everything on your Mac.</b><br>
  Command box, instant answers, clipboard history, snippets and window snapping in one small menu bar app.<br>
  No account. No cloud. Open source.
</p>

<p align="center">
  <img src="assets/screenshots/desktop.jpg" width="900" alt="The Shorty command box open over the desktop">
</p>

## Why Shorty

- **Private by default.** No account, no sign-in, no telemetry. Your clipboard history stays in a file on your Mac, and copies that password managers mark as secret are never stored. The one feature that goes online, link previews, is off until you turn it on.
- **Small and readable.** One Swift app with no third-party services, so anyone, including your security team, can read all of it.
- **Works the moment it starts.** No setup and no config needed: press `option+space`.
- **Keyboard first.** Everything has a key, every key can be changed, and anything you don't want can be switched off.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/cmlad/shorty/main/install.sh | bash
```

Then allow Shorty in **System Settings → Privacy & Security → Accessibility** when macOS asks, and look for the cup in the menu bar. Runs on macOS 13 or later, Apple Silicon and Intel.

To update, run the same command again. To uninstall, quit Shorty from the menu and delete `Shorty.app` and `~/.shorty`.

Use the command rather than downloading the zip from the Releases page: macOS blocks apps downloaded in a browser unless they are notarized by Apple, and Shorty is not.

## Tour

### `option+space`: the command box

Open an app, find a file, move a window, or start the clipboard history. Type a few letters and search reaches into every list, so `ca` finds Calculator, Calendar and `Window › Cascade Windows` alike.

<table>
  <tr>
    <td><img src="assets/screenshots/command-box.png" alt="The command box"></td>
    <td><img src="assets/screenshots/search.png" alt="Searching for ca across apps and commands"></td>
  </tr>
</table>

### Answers as you type

Type or paste a sum, a unit, a size, a date, a time in another city or a timestamp, and the answer appears before you finish. `return` copies it.

<table>
  <tr>
    <td><img src="assets/screenshots/answer-units.png" alt="70 kg × 9.5 m/s² is 665 N"></td>
    <td><img src="assets/screenshots/answer-time-zone.png" alt="tomorrow at 10am in sf, shown in your zone"></td>
  </tr>
</table>

A few to try: `15% off 80`, `3pm pst in rome`, `days until dec 25`, `1.5 GB / 10 MB/s`, `255 in hex`, `1765432100`.

### World clocks

`Time ›` in the command box lists your cities on a world map. Add your team's cities in the config.

<p align="center">
  <img src="assets/screenshots/time-map.png" width="720" alt="World clocks on a map">
</p>

### `cmd+shift+v`: clipboard history and snippets

Everything you copy, searchable: text, links, images (found by the words in them), and files. Your snippets sit on top, and the keys are in the footer.

<p align="center">
  <img src="assets/screenshots/clipboard.png" width="720" alt="Clipboard history with snippets, pinned items and an image preview">
</p>

### `ctrl+option+arrows`: window snapping

Halves, quarters, thirds, center, maximize and moving between monitors. `Window ›` in the command box lists every command with its key.

<p align="center">
  <img src="assets/screenshots/window-commands.png" width="720" alt="Window commands with their hotkeys">
</p>

### Window switcher (off by default)

A `cmd+tab` that switches between windows instead of apps. It is off so `cmd+tab` keeps working the way macOS does. To turn it on, add this to `~/.shorty/config.yaml`:

```yaml
hotkeys:
  window-switcher:
    all-windows: cmd+tab      # every window
    current-app: cmd+grave    # windows of the app you are in
```

### Caffeinate: keep the Mac awake

Leaving a coding agent working through a long session? Turn on `Caffeinate` from the menu bar or the command box and the Mac won't sleep halfway through; the screen still turns off as usual. It stays on until you turn it off, or for as long as you say: pick 1, 4 or 8 hours in the menu, or type `caffeinate 2h30m` in the command box. The cup in the menu bar tells you which it is.

<table align="center">
  <tr>
    <td align="center"><img src="assets/screenshots/cup-off.png" width="80" alt="Empty cup: Caffeinate off"></td>
    <td align="center"><img src="assets/screenshots/cup-on.png" width="80" alt="Full, steaming cup: Caffeinate on"></td>
  </tr>
  <tr>
    <td align="center">Off: the Mac sleeps as usual</td>
    <td align="center">On: the Mac stays awake</td>
  </tr>
</table>

### And a few more

- **Scratch pad**: a plain-text page to clean up text before it goes anywhere. Open it from the command box, or send a clipboard entry to it with `cmd+e`.
- **App shortcuts**: one key per app, or per window, such as one project in your editor.
- **Reversed mouse wheel** (off by default): keep natural scrolling on the trackpad and the classic direction on the mouse, with [`Invert Mouse Scrolling`](docs/reference.md#mouse) in the menu bar.

## Make It Yours

Shorty reads `~/.shorty/config.yaml` and reloads it whenever you save. With no file at all, everything above already works except the window switcher. This is a good first config: change the apps to yours and delete what you don't want.

```yaml
# One key per app: brings it to the front.
shortcuts:
  browser:
    hotkey: cmd+option+1
    bundle-id: com.google.Chrome
  slack:
    hotkey: cmd+option+2
    bundle-id: com.tinyspeck.slackmacgap

# Text you paste often. A name with a list under it becomes a folder.
snippets:
  Email: me@example.com
  Replies:
    Thanks: Thanks, I'll take a look today.

# Your team's cities in the Time list.
command-box:
  timezones:
    - New York
    - London
    - Tokyo
```

- **Find an app's `bundle-id`** with `Show Windows` in the menu bar, or ask macOS: `osascript -e 'id of app "Slack"'`.
- **Every option, with its default,** is in `~/.shorty/config.sample.yaml`. If the file has a mistake, the menu says what is wrong and Shorty keeps running with what last loaded.

## FAQ

**Nothing happens when I press a window key, or app shortcuts do nothing.**
Shorty needs Accessibility access. Open it from the menu bar (`Open Accessibility Settings`) and make sure Shorty is switched on. If it already is, remove Shorty from the list with **−** and run the install command again. App shortcuts only bring forward an app that is already running; to start one, type its name in the command box.

**`option+space` opens Raycast or Alfred instead.**
Only one app can have a key. Change the other app's key, or give Shorty another one:
```yaml
hotkeys:
  command-box: cmd+space   # after you free it in System Settings → Keyboard → Keyboard Shortcuts → Spotlight
```

**macOS says Shorty "cannot be opened" or "is damaged".**
The zip was downloaded in a browser. Install with the command under [Install](#install) instead.

**Where is my clipboard history, and how do I clear it?**
In `~/Library/Application Support/Shorty/` on your Mac, and nowhere else. It keeps 30 days or 1 GB, whichever comes first. Delete an entry with `shift+backspace` in the picker.

**How do I turn a feature off?**
Set its key to `off` under `hotkeys`. With no key, the feature does not run at all.

## More

- [Reference](docs/reference.md): every feature, key and option.
- [Contributing](CONTRIBUTING.md): building Shorty, local Dev builds, signing and releases.
