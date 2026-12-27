# CubeSpaces

**Switch desktops on all your displays at once – with a 3D cube, Compiz style.**

*[Deutsche Version: LIESMICH.md](LIESMICH.md)*

![CubeSpaces switching desktops with a rotating glass prism and cube](docs/cube.gif)

**New here? → [Step-by-step guide](docs/GUIDE.md)** – from the download to your first cube.

macOS switches Spaces one display at a time, and its own animation is a plain slide.
CubeSpaces is a small menu bar app that switches **all displays together**, arranges your
desktops in a **grid** and plays a **cube transition** across your monitors – one big cube
spanning side-by-side displays, or one cube per display.

It started as a replacement for the synchronized switching that TotalSpaces2 used to offer,
and for everyone who misses the desktop cube from Compiz.

> **Hobby project.** CubeSpaces relies on undocumented macOS internals (see
> [Limitations](#limitations)). A macOS update can break parts of it at any time.

## Features

- **Synchronized switching** – all included displays change desktop at the same moment
- **Desktop grid** – arrange desktops in rows and columns, move with arrow-key shortcuts
- **Transitions** – cube, flip, slide or fade; adjustable duration, zoom-out, transparency,
  glass edges and floor reflection
- **All desktops on the cube** – a cube showing the grid neighbors on every side, or a
  Compiz-style prism with all desktops in a ring (e.g. a hexagon for 6 desktops)
- **Stronger 3D** – adjustable depth, Compiz-style tilt (from above or below) when zoomed out,
  top and bottom caps (dark glass or desktop picture), swing with wind-up and overshoot
- **One big cube** across displays that sit flush side by side (e.g. a split ultrawide);
  other displays (an iPad, an offset monitor) rotate their own cube in sync
- **Calm or fast start** – capture first and then move evenly, or start moving right away
- **Instant switching** – no waiting for the macOS slide animation
- **Dock clicks and Cmd+Tab** – rotate the cube to the desktop of the app you choose
- **Trackpad** – optionally, swiping with 3/4 fingers shows the cube
- **Take windows along** – move the active window to another desktop with one shortcut
- **Overview** of all desktops with live thumbnails (menu bar and full screen)
- **Desktop names**, indicator after switching, wrap-around
- **Screen edges and hot corners** to switch or open the overview
- **Desktop management** – add/remove desktops and rows, set a count, equalize the
  number of desktops across displays when “Displays have separate Spaces” is on
- **Choose displays** – include or exclude each display (iPad/Sidecar excluded by default)
- **English and German** interface, follows the system language
- Universal app (Intel and Apple Silicon)

## Requirements

- macOS 14 Sonoma or later (developed and tested on macOS 15 Sequoia, Intel and Apple Silicon)
- Permissions: **Accessibility** and **Screen & System Audio Recording**
- For building: Xcode Command Line Tools (`xcode-select --install`)

### Why these permissions?

| Permission | Used for |
|---|---|
| Accessibility | sending the switch gesture/shortcuts, moving the active window, controlling Mission Control to add or remove desktops |
| Screen Recording | taking a snapshot of each display just before and after a switch – these images become the faces of the cube and the overview thumbnails |

Snapshots stay on your Mac (thumbnails are cached in `~/Library/Application Support/CubeSpaces`).
CubeSpaces makes no network connections.

## Installation

### From a release

1. Download `CubeSpaces-<version>.zip` from the releases page and unzip it.
2. In the unzipped folder, double-click `Installieren.command` (“install”). macOS blocks it the
   first time, because it is not notarized by Apple:
   - **macOS 15 or later:** close the warning, open System Settings → **Privacy & Security**, scroll
     down to *Security*, click **Open Anyway** and confirm.
   - **macOS 14:** right-click `Installieren.command` → **Open**.
3. The script copies CubeSpaces to *Applications*, removes the quarantine flag and starts the app.
   Its messages are in German only; when it says *Fertig* (“done”), press Enter to close it.
4. The ⧉ icon appears in the menu bar – follow
   **⧉ → Help & Setup …**.

### Build from source

Clone this repository (green **Code** button) or download it as a ZIP, then in its folder:

```bash
bash build.sh
```

`build.sh` builds a universal binary, installs it to `/Applications` and creates
`CubeSpaces-<version>.zip` for other Macs. On first run it creates a self-signed code-signing
certificate (“CubeSpaces Signierung”) in your login keychain, so macOS keeps the granted
permissions across rebuilds.

## Setup

The short version. Every step in detail: [step-by-step guide](docs/GUIDE.md).

Open **⧉ → Help & Setup …** – it shows a live status check for everything below.

1. **Permissions** – System Settings → Privacy & Security → enable CubeSpaces under
   *Accessibility* and *Screen & System Audio Recording*, then restart CubeSpaces.
2. **Mission Control shortcuts** – System Settings → Keyboard → Keyboard Shortcuts… →
   Mission Control: enable *Move left/right a space* and, for fast window moving,
   *Switch to Desktop 1 … N*.
3. **Desktop & Dock** – turn off *Automatically rearrange Spaces based on most recent use*.
   For the big cube across displays, turn off *Displays have separate Spaces*
   (CubeSpaces can switch this for you under Settings → Displays; requires logging out).
4. **Dock clicks (optional)** – turn off *When switching to an application, switch to a Space
   with open windows for the application* so CubeSpaces can show the cube instead.

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| Ctrl + Option + Cmd + ← / → | desktop left / right |
| Ctrl + Option + Cmd + ↑ / ↓ | row up / down |
| Ctrl + Option + 1 … 9 | go to desktop 1–9 (numeric keypad too) |
| Ctrl + Option + 1 0 … 1 6 | desktop 10–16 (two digits in a row) |
| Ctrl + Option + Tab | back to the last desktop |
| Ctrl + Option + 0 | overview (Esc closes) |
| Ctrl + Option + Shift + arrows / digits | take the active window along |

## Settings

**⧉ → Settings …** (Cmd+,) has five tabs:

- **Cube** – transition style, duration, start (calm/fast), zoom, transparency, reflection, one cube across displays
- **Desktops** – count, rows, grid columns, names, equalizing
- **Displays** – which displays to include, separate Spaces on/off
- **Control** – indicator, wrap-around, safe switching, Dock clicks, trackpad, screen edges, hot corners
- **General** – launch at login, shortcuts, help, log

To force a language: `defaults write de.qbert.CubeSpaces language en` (or `de`), then restart.

## Limitations

- **Private APIs.** CubeSpaces reads Spaces through the private SkyLight framework,
  switches by simulating the Dock's trackpad swipe and drives Mission Control through
  Accessibility. Apple can change any of this without notice.
- **Not notarized.** The app is signed with a self-made certificate, so macOS blocks the
  installer the first time – see [Installation](#installation).
- **macOS's own animation can't be removed**, only hidden: the cube is drawn in overlay
  windows on top while macOS switches underneath.
- With **separate Spaces**, every included display needs the same number of desktops;
  CubeSpaces can equalize them, during which Mission Control flashes briefly.
- Full-screen apps and stage manager are not specially handled.
- **Known issue:** on a Mac mini M4 a very slight stutter can remain during the animation; the
  cause is not known yet. Hints are welcome.
- Tested on two Macs only: an Intel Mac (split ultrawide plus an iPad as extra display) and a
  Mac mini M4, both with macOS 15. Reports from other setups are very welcome.

## Troubleshooting

- Log file: `~/Library/Logs/CubeSpaces.log` (Settings → General → Open log)
- Settings → General → **Test gesture** checks whether instant switching works
- The cube stutters: set Settings → Cube → **Start** to *Calm* and use the display's highest refresh rate
- Wallpaper or menu bar black after switching: turn on Settings → Control → **Safe switching**
- Permissions keep being requested although granted:
  ```bash
  tccutil reset Accessibility de.qbert.CubeSpaces
  tccutil reset ScreenCapture de.qbert.CubeSpaces
  ```
  then restart CubeSpaces and grant them again.

## Project layout

```
Sources/            Swift sources (AppKit, no Xcode project needed)
  Controller.swift    switching logic        Overlay.swift   cube & transitions
  Settings.swift      settings window        Menu.swift      menu bar
  …                   (see the header of main.swift for the full list)
AppIcon.iconset/    app icon
Info.plist
build.sh            build, sign, install, package
```

## Credits

- Inspired by **TotalSpaces2** (BinaryAge) and the **Compiz** desktop cube.
- The instant-switch technique (simulated Dock swipe gesture) follows the approach of
  **InstantSpaceSwitcher**.

## License

[MIT](LICENSE) – free to use, change and share, as long as the copyright notice stays in place.
