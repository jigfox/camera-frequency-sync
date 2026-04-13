# Camera Frequency Sync

A macOS menu bar app that automatically sets the powerline frequency (anti-flicker) on connected USB cameras to match your local electrical grid.

This prevents the visible banding/flickering that occurs when a camera's anti-flicker setting doesn't match the local AC mains frequency (50Hz or 60Hz).

## Features

- **Automatic frequency detection** -- determines 50Hz or 60Hz from your macOS region setting
- **Applies on connect** -- monitors the USB bus and configures new cameras as soon as they're plugged in
- **Menu bar UI** -- see connected cameras, their current frequency, and change settings from the menu bar
- **Headless mode** -- run as a background daemon without the menu bar icon
- **Launch at Login** -- toggle from the menu bar, powered by `SMAppService`
- **UVC Auto mode** -- optionally let cameras that support it handle flicker detection themselves

## Screenshot

```
 ┌──────────────────────────────────┐
 │ Camera Frequency Sync            │
 │──────────────────────────────────│
 │ Cameras                          │
 │  ✓ HD Pro Webcam C920 — 50Hz    │
 │──────────────────────────────────│
 │ Frequency                        │
 │  ✓ Detect (50Hz)                │
 │    50Hz                          │
 │    60Hz                          │
 │    Auto                          │
 │──────────────────────────────────│
 │ Rescan Cameras              ⌘R  │
 │──────────────────────────────────│
 │ Launch at Login                  │
 │──────────────────────────────────│
 │ Quit                        ⌘Q  │
 └──────────────────────────────────┘
```

## Installation

### Download

Download the latest `Camera-Frequency-Sync.zip` from the [Releases](../../releases) page, then run:

```bash
xattr -cr "Camera Frequency Sync.app"
```

This removes the macOS quarantine flag that blocks unsigned apps downloaded from the internet. Then move `Camera Frequency Sync.app` to `/Applications`.

### Build from source

Requires macOS 13+ and Xcode (Swift 6.2+).

```bash
# Build and install to /Applications
./install.sh

# Or manually
swift build -c release
```

### Uninstall

```bash
./uninstall.sh
```

## Usage

### Menu bar app (default)

```bash
camera-frequency-sync
```

Launches as a menu bar app with no Dock icon. Click the camera icon to see connected cameras and change settings.

### Headless daemon

```bash
camera-frequency-sync --headless
```

Runs as a background process without any UI. Useful for servers or automation.

### CLI options

```
--frequency <value>   Set powerline frequency mode:
                        auto    - UVC auto-detect (camera handles it)
                        detect  - Detect from system region (default)
                        50      - Force 50Hz
                        60      - Force 60Hz
--headless            Run as a background daemon (no menu bar icon)
--help                Show help message
```

### Examples

```bash
camera-frequency-sync                              # Menu bar app, auto-detect region
camera-frequency-sync --headless                   # Headless daemon, auto-detect region
camera-frequency-sync --frequency 50               # Menu bar app, force 50Hz
camera-frequency-sync --headless --frequency auto  # Headless, UVC auto mode
```

## Development

### Tasks (via [mise](https://mise.jdx.dev))

```
mise run build          # Debug build
mise run build-release  # Release build
mise run run            # Build and run as menu bar app
mise run run:headless   # Build and run as headless daemon
mise run install        # Build release and install to /Applications
mise run uninstall      # Stop and remove
mise run clean          # Clean build artifacts
```

### Project structure

```
Sources/
├── camera-frequency-sync/
│   ├── main.swift              # Entry point, CLI parsing, mode routing
│   ├── AppDelegate.swift       # Menu bar UI (NSStatusItem)
│   ├── UVCControl.swift        # IOKit USB / UVC camera control
│   ├── USBMonitor.swift        # USB hot-plug monitoring
│   └── PowerlineDetection.swift # Locale-based 50/60Hz detection
└── CIOUSBKit/
    ├── include/CIOUSBKit.h     # IOKit USB header bridge
    └── CIOUSBKit.c             # UUID accessor functions for Swift
```

### How it works

1. Enumerates USB devices via IOKit, filtering for UVC cameras (USB Video Class `0x0E` interfaces)
2. Sends standard UVC Processing Unit control requests (`SET_CUR` / `GET_CUR` on `PU_POWER_LINE_FREQUENCY_CONTROL`) to set the anti-flicker frequency
3. Monitors the IOKit USB notification port for new device connections and applies settings automatically
4. Detects the correct frequency by mapping the macOS system region to known 50Hz/60Hz countries

### Releases

Releases are automated via [semantic-release](https://semantic-release.gitbook.io/) on every push to `main`. Version numbers and changelogs are generated from [conventional commits](https://www.conventionalcommits.org/):

| Commit prefix | Version bump |
|---|---|
| `fix:` | Patch (1.0.0 -> 1.0.1) |
| `feat:` | Minor (1.0.0 -> 1.1.0) |
| `feat!:` or `BREAKING CHANGE:` | Major (1.0.0 -> 2.0.0) |

## License

[MIT](LICENSE) -- Copyright (c) 2026 Jens Fahnenbruck
