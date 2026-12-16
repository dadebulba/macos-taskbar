# Taskbar

A Windows-style taskbar for macOS. One button per window, so clicking it brings forward **only that window**. The Dock raises every window of the app, including the ones on your other monitors.

## Install

1. Download **Taskbar.dmg** from the [latest release](https://github.com/dadebulba/macos-taskbar/releases/latest).
2. Open it and drag **Taskbar** onto **Applications**.
3. Open Taskbar from Applications. Because the app isn't signed with an Apple Developer ID, macOS says it *could not verify* it. Click **Done**, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.
4. When Taskbar asks for **Accessibility** access, allow it in **System Settings → Privacy & Security → Accessibility**. Taskbar needs it to list, raise and minimize other apps' windows.

Works on Apple Silicon and Intel Macs running macOS 14 or later.

While Taskbar runs it hides the Dock. Quitting Taskbar (right-click any button → *Quit Taskbar*) brings the Dock back.

## Features

- One bar at the bottom of the main screen. It lists the windows on all monitors.
- Each window gets a button with its app icon and title. Click a button to raise and focus that window. Click the focused window's button to minimize it.
- Pin apps from the right-click menu → *Pin to Taskbar*. A pinned app shows as an icon only. Clicking it launches the app, or cycles through its windows.
- Unread badges (the red number or dot an app puts on its Dock icon, for example Slack's) show on its button, even though the Dock is hidden.
- Hovering a button shows a label with the full title. Media apps (Spotify, Music, Podcasts, TV, VLC, IINA, QuickTime) also get prev / play-pause / next buttons. These send the system media keys, so they control whichever app is currently playing.
- Maximized or tiled windows on the main screen are shrunk so they end above the bar.
- The Dock is hidden while the bar runs. It is turned back on when you quit Taskbar normally.
- Right-click → *Launch at Login*.

## Build from source

Requires macOS 14 or later and Swift 5.9 or later. The Command Line Tools are enough; Xcode is not needed.

```bash
./build.sh
open ~/Applications/Taskbar.app
```

`build.sh` does the following:

1. Builds a universal binary (Apple Silicon + Intel).
2. Assembles `build/Taskbar.app` and signs it. It asks for the signing keychain's password (see below).
3. Creates `build/Taskbar.dmg`, the file attached to GitHub releases.
4. Quits the running instance and installs the app to `~/Applications`.

### Signing certificate (one-time)

macOS ties the Accessibility grant to the app's code signature. With ad-hoc signing, the signature changes on every rebuild, so the permission would be lost each time. `build.sh` therefore signs with a self-signed certificate named **Taskbar Local Signing**, plus an explicit designated requirement pinned to that certificate's SHA-1.

The private key sits in its own keychain, `~/Library/Keychains/taskbar-signing.keychain-db`, protected by a password you choose. It is not in the login keychain: anything that can sign with this key gets Taskbar's Accessibility permission. `build.sh` asks for that password, unlocks the keychain only while signing, then locks it again. The keychain also locks itself after 5 minutes and when the Mac sleeps.

To set this up on a new machine:

```bash
./setup-signing.sh
```

It asks you to choose the keychain password. `build.sh` reads the certificate's SHA-1 from that keychain. After the first build, reset the old grant (below) and allow Taskbar again.

If the bar is empty and shows the Accessibility warning after a rebuild, reset the permission, relaunch, and grant it again:

```bash
tccutil reset Accessibility io.github.dadebulba.taskbar
```

## Layout

| File | Purpose |
| --- | --- |
| `Sources/Taskbar/main.swift` | App delegate: creates the bar panel and hides or restores the Dock. |
| `Sources/Taskbar/Windows.swift` | `WindowModel`: lists windows through the Accessibility API; focus, minimize and close; pins; Dock badges; fitting windows above the bar. |
| `Sources/Taskbar/TaskbarView.swift` | SwiftUI bar: pinned buttons, window buttons, context menus. |
| `Sources/Taskbar/Tooltip.swift` | Hover popup, and the mouse tracking for the non-activating panel. |
| `Sources/Taskbar/Media.swift` | Sends system media keys. |

## Known limitations

- macOS can't reserve screen space for the bar. Only windows that are maximized or tiled on the main screen are shrunk; windows you place by hand can still go under the bar.
- Windows on other Spaces show up only when you switch to that Space.
- The Dock is restored only on a normal quit, not after a crash or a force-quit. To restore it by hand:

  ```bash
  defaults write com.apple.dock autohide -bool false && defaults delete com.apple.dock autohide-delay && killall Dock
  ```

## License

[MIT](LICENSE)
