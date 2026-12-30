<img src="docs/slop-seal.png" width="130" align="right" alt="PiSlop seal: 100% certified slop, open source">
<img src="docs/icon.png" width="128" alt="Big Brother icon">

# Big Brother

A macOS menu bar eye that shows which apps used the camera, blocks the camera, and cuts off apps you disallow.

> [!WARNING]
> **This is software, not a hardware switch.** Big Brother doesn't cut the camera's power or cover its lens. A bug, a macOS update, a
> crash of the helper or other software on the Mac can bring the camera back, and the icon may not show it.
> Block only covers the camera, not the microphone. When it really matters, cover the lens or unplug the camera.

| Icon | Meaning |
|---|---|
| Open eye | Camera idle |
| Filled eye | Camera in use |
| Closed eye | Camera blocked |

The gear menu switches the icon between monochrome (the default) and color: orange when idle, red in use, green when blocked.

`scripts/build.sh` builds the app, moves it to `~/Applications`, and starts it on first install or if it was running.
Needs macOS 26 or later and only the Command Line Tools. With [just](https://github.com/casey/just), `just install` does the
same, and `just` lists the other commands.

The blocking helper is installed from the app (gear menu, or the first time you block). It runs as root, so macOS asks for your
password. After rebuilding, the app says so if the helper needs reinstalling.

`scripts/uninstall.sh` removes the helper and the app. Add `--history` to delete the history too.

## How it works
- **History** comes from the macOS log: Control Center logs which apps use the camera, and `tccd` logs permission
  prompts and answers. Kept for 90 days in `~/Library/Application Support/BigBrother/history.json`, and sent nowhere.
  The panel shows the latest entries; "Show All" opens a window with everything, a search field and filters.
- **Block** asks a small root helper to keep killing macOS's camera services as they restart, so apps find no camera.
  Suspending the services also stops video, but freezes every app that asks for a camera.
  The block survives restarts unless the helper can't save it. In that case the app warns you.
  If the helper stops, macOS brings the camera back.
- **The helper** accepts `block`, `unblock` and `status` (with or without the `detail` prefix), from your user only.
- **Disallow** resets the app's macOS permission (`tccutil reset Camera <app>`). If the app uses the camera again, it is
  cut off: Chromium browsers lose only their video process, other apps lose the stream, and an app is quit only if
  that fails or another app is using the camera at the same time. An app that doesn't quit by itself is forced to, and
  can then lose unsaved work.
- **Only one copy runs:** a second one closes itself. The build leaves no `BigBrother.app` in `build/`, because macOS
  could open that one at login.

## Limits
- The log messages are undocumented, so a macOS update could break history and Disallow. Block doesn't use them.
- macOS lets no app answer its permission prompt or flip the switch in System Settings. "macOS: unknown" means
  no decision has been logged since the app started keeping history.
- Disallow reacts after the camera starts. Block prevents it from starting.
- Software running as you could ask the helper to unblock. Against targeted malware, cover the lens.
- History names the browser, not the website.

## Checks
- `swift run core-checks` tests log parsing and history.
- `scripts/build.sh --no-install` leaves the app in `build/` for a look. Delete it afterwards.
- `scripts/build-probe.sh` builds `build/CameraProbe.app`, which counts camera frames:
  `open -n build/CameraProbe.app --args <seconds> <logfile>`
- `BigBrother --render-icons <png>` and `--render-panel <png> [--dark]` draw the interface to a file.
  The panel opens on screen for a moment, because Liquid Glass can't be drawn offscreen. It shows your own history, so look
  before you share the picture.

## Bugs and ideas
Open an issue. Pull requests are turned off.

## License
[MIT](LICENSE)

<p align="center"><a href="https://github.com/pislopcom"><img src="docs/pislop-banner.gif" width="468" height="60" alt="Welcome to PiSlop: free Mac apps, 100% open source, 100% slop"></a></p>
