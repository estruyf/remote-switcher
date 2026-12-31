<p align="center">
  <img src="docs/icon.png" width="160" alt="Remote Switcher icon">
</p>

<h1 align="center">Remote Switcher</h1>

<p align="center">
  One place for all your Screen Sharing sessions on macOS.<br>
  A glass bar lists your remote Macs; click one, or press ⌃⌥ and its number, and it's in front.
</p>

<p align="center">
  <img src="docs/screenshots/stacked.png" alt="Remote Switcher: the bar on the left lists four remotes; the active one, Studio, sits next to it with a purple ring around its window">
</p>

---

macOS Screen Sharing opens every remote Mac in its own window. With a few of them
open, you spend your day hunting for the right one. Remote Switcher puts a bar on
the edge of your display and keeps every Screen Sharing window in the space next
to it: stacked like tabs, or side by side in a grid. Switching is one click.

It doesn't replace Screen Sharing or speak any remote-desktop protocol. Apple's
app still makes every connection (High Performance mode included); Remote
Switcher only moves, sizes and raises its windows, and watches them.

## What it looks like

**Stacked**, above: one remote in front with its accent ring, the rest behind it
like tabs. In the bar, *Build box* has new activity, *Mac mini* is available to
connect and *Old iMac* is offline.

**Side by side** (⌃⌥0): every open remote in a grid, the one you're typing into
ringed in its colour.

![Three remotes side by side in a grid next to the bar; the active one, build-box, has an orange ring](docs/screenshots/side-by-side.png)

**Switcher** (⌃⌥Space): every connected remote as a large live preview,
Exposé-style. Click one or press its number and it zooms into place; remotes that
aren't connected wait at the bottom to connect.

![The switcher: three large previews of remote windows with numbers and names, Studio highlighted with a purple glow, and a chip to connect Old iMac](docs/screenshots/switcher.png)

**Bar at the top**: the same remotes in a strip. The bar docks to any edge.

![The bar docked along the top of the screen with four remotes, and the active remote's window below it with a teal ring](docs/screenshots/top-bar.png)

<sub>The screenshots are rendered from the app's own bar with made-up remotes;
`./Scripts/make_screenshots.sh` draws them again.</sub>

## Features

- **A bar for your remotes.** Live previews, connection status and ⌃⌥1 … ⌃⌥9
  shortcuts. Dock it left, right, top or bottom, on any display.
- **Tabs, or side by side.** Every remote window sits in the same spot, so
  switching works like changing tabs. Press ⌃⌥0 to lay them all out in a grid.
- **Exposé-style switcher.** ⌃⌥Space shows every remote as a large live
  preview; pick one and it zooms into place.
- **Accent rings.** Each remote has its own colour. A glowing outline in that
  colour surrounds the window that has your keyboard, so you always know which
  Mac you're typing into.
- **Activity alerts.** When a remote's screen changes while you're in another
  one (a build finished, an agent replied, a dialog popped up), it pulses in the
  bar and the count shows on the menu bar icon and the Dock.
- **Online status.** Remotes that aren't connected show *Available* or
  *Offline*, checked on every address they might have, Tailscale included.
- **One-click connect.** Clicking a remote that isn't connected reopens Screen
  Sharing's own saved connection for it.
- **Liquid Glass** on macOS 26 and later.
- **Organise in place.** Drag to reorder, right-click to rename or recolour.
- **Menu bar or Dock.** Lives in the menu bar; optionally in the Dock too, with
  a Dock menu of your remotes.

## Requirements

- macOS 14 Sonoma or later (Liquid Glass needs macOS 26).
- The Swift toolchain to build it: Xcode or just the Command Line Tools
  (`xcode-select --install`).

## Install

Download `Remote-Switcher-<version>.zip` from the
[latest release](https://github.com/estruyf/remote-switcher/releases/latest),
unzip it and move **Remote Switcher** to Applications.

Releases are signed with a Developer ID but not yet notarized, so the first time
macOS blocks it: open it once, then go to System Settings → Privacy & Security
and click **Open Anyway**. (Or run
`xattr -dr com.apple.quarantine "/Applications/Remote Switcher.app"`.)

### Updates

The top of the menu (the gear in the bar, or the menu bar icon) shows the version
you have. **Check for updates…** below it looks for a newer release on GitHub and,
if you choose *Install and Relaunch*, downloads it, checks that it's signed with
the same Developer ID, replaces the app and restarts it. Your remotes, settings
and permissions are kept. It only contacts GitHub when you choose it. Versions up
to 0.3.5 don't have this yet: update those by downloading the new version once.

## Build and run

```sh
./Scripts/build_app.sh --run              # build "build/Remote Switcher.app" and launch it
./Scripts/build_app.sh --install --run    # copy it to /Applications first
```

The script builds a release binary, wraps it in an app bundle with its icon, and
signs it. It signs with a certificate from your keychain when there is one
(Apple Development first, then Developer ID Application) so that macOS keeps the
app's permissions across rebuilds; an ad-hoc signature would lose them every
time. Set `CODESIGN_IDENTITY` to choose one yourself.

For a release, `--release` builds one app for Apple silicon and Intel, signs it
with the hardened runtime and zips it into `dist/`; `--notarize` also notarizes
and staples it (store the credentials first, see the top of the script).

## Permissions

On first launch, and whenever Accessibility is off, a setup window lists each
permission, whether it's on, and a button to turn it on. It updates as you flip
switches in System Settings. Open it again with *Permissions…* in the gear menu.

| Permission | Needed for | In the setup window |
|---|---|---|
| **Accessibility** | Moving, sizing and raising Screen Sharing's windows. Required. | *Allow…* shows macOS's prompt and opens the list. |
| **Screen Recording** | Live previews, the switcher's previews and activity alerts. Optional. | *Allow…* opens the list; then *Relaunch*, because macOS applies it only to a newly started app. |
| **Local Network** | Checking whether remotes on your network are online. Tailscale addresses work without it. | *Check now* triggers macOS's prompt; *Open settings* if it was blocked. |

Remote Switcher doesn't need **Files & Folders**. Version 0.2.0 and earlier
reopened Screen Sharing's own session files, which made macOS ask for access to
Screen Sharing's data; if Remote Switcher is listed there, you can switch it off.

## Using it

### Switching

- **Click a remote** in the bar, or press **⌃⌥1 … ⌃⌥9** (the bar's order).
- **⌃⌥Space** (or the switcher button in the bar) opens the **switcher**: large
  live previews of every connected remote over a dimmed screen. Click one, press
  its number, or use the arrow keys and Return; its preview zooms onto where its
  window goes and the window takes over. Remotes that aren't connected are chips
  at the bottom: click one to connect. Esc or a click on the background closes it.
- **⌃⌥0** (or the grid button in the bar) toggles **side by side**: every open
  remote gets a cell in a grid, as large as fits without going past its natural
  size. Toggle it again to stack them, with the one you used last in front.
- **⌃⌥F** toggles **focus mode**: the bar (and the strip) step aside and the
  remote in front gets the whole display, up to its natural size. Switching
  remotes keeps them full size; ⌃⌥F again (or ⌃⌥B) brings everything back.
- **Layouts** (gear menu → *Layouts*) save and restore an arrangement: which
  remotes are open, which is in front, and stacked or side by side. *Save
  current layout…* takes what's open now. Choosing a layout connects the remotes
  in it that aren't open, minimizes open ones that aren't in it (their sessions
  stay connected), and lays them out.
- The **menu bar icon** and, when shown, the **Dock icon's menu** list your
  remotes too. Clicking the Dock icon brings you back to the remote in front.

### Connecting and status

| In the bar | Meaning |
|---|---|
| Thumbnail, green dot, *Connected* | Its Screen Sharing window is open. |
| Pulsing dot, *New activity* | Its screen changed while you were elsewhere. Opening it clears this. |
| Grey dot, *Available* | Not connected; Screen Sharing on that Mac answers. Click to connect. |
| Grey ring, *Offline* | Not connected and not answering. |

Clicking a remote that isn't connected opens `vnc://` on its `host`, or on the
address that last answered the online check. Screen Sharing then asks for the
session type (Standard or High Performance) as it does for any new connection.
If you set a `document` (a `.vncloc` you saved from Screen Sharing), that file is
opened instead, with the settings saved in it.

**Add remote** (the + in the bar) connects to a new Mac by name or address.
Remote Switcher also adds Macs you connect to directly in Screen Sharing.
Browsing *All Connections*, *Network* or your own groups doesn't add remotes.

### Organising

- **Reorder**: drag a remote to a new place. The order sets the ⌃⌥ numbers and
  the order of the side-by-side grid.
- **Rename**: right-click → *Rename…*. Only the bar and menus change; the
  computer name still matches its window. Empty goes back to the computer name.
- **Colour**: right-click → *Colour*. Used for the ring and the bar's highlight.
- **Disconnect** or **Remove from list**: right-click.

### The bar

- **Auto-hide**: gear menu → *Auto-hide bar*. The bar fades to a small glass
  strip with a dot per remote, in its colour: a ring around the one you're in, a
  pulse for new activity, faded when not connected; the remote you're in is a
  longer pill. **Rest on a dot** to see a live preview with its name and status;
  **click a dot** to switch without opening the bar. Click the strip between the
  dots, push the pointer against the screen edge beside it, or press **⌃⌥B** to
  open the bar; it tucks away again when the pointer leaves. Windows keep their
  place: they leave room for the strip, and the bar opens on top of them.
- **Hide the strip**: right-click it → *Hide until a remote connects*. It comes
  back when a new remote connects; press **⌃⌥B** or choose *Show bar* in the menu
  bar icon's menu to get it back sooner.
- **Hide when nothing is connected**: gear menu, or right-click the strip →
  *Hide when no remote is connected*. The bar and the strip disappear after the
  last remote disconnects and return whenever one connects. To connect from the
  bar in the meantime, press **⌃⌥B** or choose *Show bar*.
- **⌃⌥B** shows or hides the bar (with auto-hide: opens or tucks it away).
- **Position**: gear menu → *Bar position* → Left, Right, Top or Bottom.
- **Display**: gear menu → *Display* → Display 1, 2, …, numbered from left to
  right as arranged in System Settings. Or drag the bar by its header (or its
  button column at the top or bottom) to another display. The bar remembers its
  display: when that one goes away (sleep, unplugged) it moves to another, and
  returns as soon as the display is back.

## Settings

All in the gear menu in the bar, and the menu bar icon.

| Setting | Default | What it does |
|---|---|---|
| Show all side by side | Off | Grid of all open remotes instead of a stack (⌃⌥0). |
| Bar position | Left | Which screen edge the bar docks to. |
| Display | Where your remotes are | Which display the bar and the remote windows go on. |
| Keep windows in place | On | Snap a remote window back after it's dragged away. A window you resize, or enlarge by double-clicking its title bar, keeps its new size and is only centred again (side by side, until a second remote opens); **Snap all windows now** puts every window back at its own size. Full-screen windows are left alone. |
| Fill the whole area | Off | Make windows as large as the area allows. Off keeps each at its remote's natural size, because Screen Sharing never draws a remote larger than that: a bigger window only adds a border. Turn it on with High Performance connections and Dynamic Resolution. |
| Show previews | On | Live thumbnails in the bar. |
| Accent ring around the active remote | On | The coloured outline around the window you're in. |
| Activity alerts | On | Pulse remotes whose screen changed. Uses the same captures as the previews; with both off, nothing is captured. |
| Auto-hide bar | Off | Tuck the bar away into a strip of dots at its edge (see below). |
| Hide when no remote is connected | Off | Show the bar (or its strip) only while a remote is connected or connecting. |
| Keep bar on top | On | Float the bar above other apps' windows. |
| Show in Dock | Off | Also show the app in the Dock, with a Dock menu, an activity badge and a menu bar while it's active. |

## The remotes file

Everything about your remotes is saved in
`~/Library/Application Support/RemoteSwitcher/remotes.json`, in the bar's order.
The app fills it in as it goes; *Edit remotes.json…* opens it in your code editor
and *Reload remotes.json* reads it back.

```json
{
  "remotes" : [
    {
      "name" : "studio",
      "label" : "Build box",
      "host" : "studio.tailnet.ts.net",
      "color" : "#FF9F0A",
      "windowSize" : [1920, 1132]
    }
  ]
}
```

| Key | Meaning |
|---|---|
| `name` | The computer name Screen Sharing shows in the window title. Matches windows to remotes. |
| `label` | Optional display name. |
| `host` | Optional address for connecting and the online check. Without one, `<name>.local` and `<name>` are tried. `host:port` works. |
| `color` | Accent colour, `#RRGGBB`. |
| `windowSize` | The window's natural size, toolbar included, learned when it first opens. Change it if the remote's resolution changes. |

Saved layouts are in the same file, under `layouts`: each has a `name`, its
`remotes` (computer names, the first in front) and `sideBySide`.
| `document` | Optional `file://` URL of a `.vncloc` you saved from Screen Sharing, opened to connect instead of `vnc://`. Screen Sharing's own session files (in its container) are ignored: they vanish after a session. |

## How it works

| Part | How |
|---|---|
| Finding windows | Accessibility API on Screen Sharing (`com.apple.ScreenSharing`): its standard windows, titled with the computer name. |
| Placing and switching | Setting `AXPosition`/`AXSize`, `AXRaise`, then `AXFrontmost` on the app. An `AXObserver` reports moves, resizes, new and closed windows. |
| Sizes | Screen Sharing locks a window to its remote's aspect ratio (plus the toolbar), so layouts only ask for sizes it accepts. |
| Bar | A borderless, non-activating `NSPanel` (clicks don't take focus away from Screen Sharing) with SwiftUI inside, on `NSGlassEffectView`. |
| Previews | ScreenCaptureKit screenshots of each window every 3 seconds, behind other windows too. |
| Activity | Each capture shrunk to a 64×36 grey grid, leaving out the toolbar and the remote's menu bar clock; over 1% of cells changing counts. |
| Accent ring | A transparent, click-through window just outside the active remote window, shown only while Screen Sharing is in front. |
| Online check | A TCP connection to port 5900 on every candidate address at once, closed as soon as it opens. Every 20 seconds, and right after a remote disconnects. |
| Switcher | A full-screen, non-activating panel over the bar's display; ScreenCaptureKit captures at 1400 px for its previews, and the chosen preview animates onto the window's frame before the window is raised. |
| Shortcuts | Carbon `RegisterEventHotKey`; no permission needed, and they work while Screen Sharing has the keyboard. |

## Limits

- **Remotes aren't drawn larger than their own resolution.** Screen Sharing
  scales a remote down to fit but never up. To use a large area for real, give
  the remote Mac a larger display resolution, or use a High Performance
  connection with Dynamic Resolution.
- **A window's height follows its width.** Screen Sharing keeps the remote's
  aspect ratio, so a window can't always fill both the width and the height of
  the area; it's centred instead.
- **Screen Sharing's "Locked" label is ignored.** It stays on the window title
  even when the remote is unlocked, so it isn't shown as a status.
- **⌃⌥ shortcuts win.** A remote app that uses ⌃⌥ and a digit won't get it.
- **The ring assumes 16-point window corners.** Change
  `AccentRing.windowCornerRadius` if a future macOS rounds them differently.

## Troubleshooting

- **The bar says to allow Accessibility, but it's already on.** A rebuild with
  an ad-hoc signature looks like a new app to macOS. Remove Remote Switcher from
  the list in System Settings → Privacy & Security → Accessibility and add it
  again, or build with a certificate (see *Build and run*).
- **Previews stay empty after allowing Screen Recording.** Use *Relaunch* in the
  bar; macOS only applies the permission to a newly started app.
- **Remotes on your network always show Offline.** Open *Permissions…*: if Local
  Network says *Blocked*, allow Remote Switcher in System Settings → Privacy &
  Security → Local Network.
- **"… .vncloc can't be found" when connecting.** Fixed in 0.2.1: earlier
  versions saved Screen Sharing's temporary session files and tried to reopen
  them. 0.2.1 removes them from `remotes.json` on launch.
- **A remote shows a border inside its window.** Its `windowSize` in
  `remotes.json` is larger than the remote's real size. Remove the key; it's
  learned again the next time the window opens.

## Project layout

```
Sources/RemoteSwitcher/
  AppController.swift   ties it together: state, layout, switching, menus, Dock
  ScreenSharing.swift   Screen Sharing's windows through the Accessibility API
  Sidebar.swift         the bar: panel, SwiftUI views, reordering
  Strip.swift           the dot strip the bar tucks into with auto-hide
  Peek.swift            the preview beside the strip while resting on a dot
  Permissions.swift     the setup window: permissions and buttons to allow them
  Remotes.swift         the remotes, remotes.json, colours
  Previews.swift        ScreenCaptureKit captures
  Activity.swift        change detection between captures
  AccentRing.swift      the glowing outline around the active window
  Switcher.swift        the Exposé-style switcher
  Reachability.swift    the online check
  HotKeys.swift         ⌃⌥ shortcuts
  Updater.swift         finds, checks and installs a new release
Scripts/
  build_app.sh          build, bundle, sign, install, run, release
  make-icon.swift       draws the app icon (redrawn by the build when it changes)
  make_screenshots.sh   renders the README screenshots (Screenshots/main.swift)
Resources/
  Info.plist, AppIcon.icns
```

## License

MIT. See [LICENSE](LICENSE).
