# AirMov

AirMov is a native macOS menu bar screen recorder, built with Swift 6, SwiftUI and ScreenCaptureKit.

It lives in the menu bar, so you can start a recording without opening a main window: click the menu bar icon, pick what to record, and control it from a small floating bar.

## Features

- **Record a display, a window, or a selected area**
  - Full screen recording
  - Single window recording with a window picker
  - Drag-to-select area recording
- **Menu bar app**
  - Status item with live recording timer and state (idle / countdown / recording / paused)
  - Popover menu for quick actions, recent result and settings
  - Floating control bar with pause / resume and stop, plus a thumbnail preview after recording
- **Audio and capture options**
  - System audio and microphone capture
  - Frame rate, resolution and codec options (H.264 / HEVC)
  - Countdown before recording, show cursor and mouse clicks
  - Save to Movies, Desktop or a custom folder, reveal the file in Finder after stopping
- **Global hotkey and launch at login**
  - Toggle recording from a configurable global hotkey
  - Optional launch at login
- **iPhone mirroring and AirPlay**
  - iPhone mirroring window (wired / device monitoring)
  - Wireless mirroring: re-presents the system mirror window as a normal, window-capturable window
  - Built-in AirPlay receiver
- **Permissions handling**
  - Dedicated settings tabs for General, Capture, Permissions, Hotkey and About
  - Guides you to the Screen Recording and Microphone permission panes, and offers a relaunch once Screen Recording is granted
- **Diagnostics and self-tests (CLI)**
  - `--diagnose` — print bundle, macOS, permission, microphone and display info
  - `--ios-probe` — probe iOS devices
  - `--capture-test [seconds]` — record a short test clip (`--hevc`, `--no-audio`, `--keep`, `--stress`)
  - `--snapshot [output-dir]` — capture UI snapshots

## Requirements

- macOS with ScreenCaptureKit support
- Xcode with Swift 6 / SwiftUI
- Screen Recording permission (required) and Microphone permission (for mic audio)

> Note: this repository now contains both the application sources under `AirMov/` and the `AirMovKit` module sources under `AirMovKit/`. It does not include an Xcode project file yet, so it is not a complete, buildable project on its own.

## Project structure

```
AirMov/
├── AirMov/                     # App layer (menu bar, windows, views, mirroring UI)
│   ├── AirMovMain.swift        # @main entry, CLI modes (--diagnose, --ios-probe, --snapshot, --capture-test)
│   ├── AppDelegate.swift       # Menu bar status item, popover, permissions flow
│   ├── AppCoordinator.swift    # Glue between menu bar UI, recorder state and windows
│   ├── CaptureSelfTest.swift   # Short self-test recording
│   ├── Diagnostics.swift       # --diagnose output
│   ├── SnapshotTool.swift      # --snapshot UI snapshots
│   ├── AirPlayReceiver/        # AirPlay receiver
│   ├── IOSMirror/              # iPhone mirroring (device monitor, probe, mirror window)
│   ├── Support/                # Display helpers, launch at login, formatters
│   ├── Views/                  # Menu bar, settings, window picker, control bar, thumbnail
│   ├── Windows/                # Window manager, floating panel, area selection
│   └── WirelessMirror/         # Wireless mirroring session and window
└── AirMovKit/                   # Recording engine module (imported by the app)
    ├── Capture/                # Recorder, capture pipeline, audio mixer, media writer
    ├── IOSMirror/              # iOS mirror session and screen capture
    ├── Store/                  # App settings
    ├── Support/                # Localisation (L10n), logging
    └── System/                 # Permissions, global hotkey
```

## Usage

1. Launch AirMov. It appears as a menu bar icon.
2. Grant Screen Recording permission when prompted (System Settings → Privacy & Security → Screen Recording), then relaunch if asked.
3. Click the menu bar icon and choose Record Screen, Record Window or Record Area.
4. Use the floating control bar to pause / resume or stop. After stopping, a thumbnail is shown and the file can be opened or revealed in Finder.

## Author

Built by Jett (廖瑾天 / stevenjett-309) — a solo macOS project.

## License

No license file is included yet.
