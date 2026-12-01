# ClipVault

A fast, lightweight, native macOS clipboard manager built with **Swift**, **SwiftUI**, **AppKit**, and **SQLite**.

ClipVault runs quietly in your menu bar, saves copied **text** and **images** locally, and lets you search and paste anything right where you're typing with **`⌥⇧V`**.

[![macOS](https://img.shields.io/badge/macOS-12.0%2B-blue.svg)](https://github.com/arkaskr/ClipVault/releases)
[![Architecture](https://img.shields.io/badge/Arch-Universal%20(Apple%20Silicon%20%2B%20Intel)-lightgrey.svg)](https://github.com/arkaskr/ClipVault/releases)
[![Latest Release](https://img.shields.io/github/v/release/arkaskr/ClipVault)](https://github.com/arkaskr/ClipVault/releases)

---

## Screenshots

### Menu Bar Popover (`Text` & `Images`)

| Text History | Image History |
| :---: | :---: |
| ![ClipVault Menu Bar Popover - Text History](./docs/screenshots/menubar-text.png) | ![ClipVault Menu Bar Popover - Image History](./docs/screenshots/menubar-images.png) |

### Floating Cursor Popup (`⌥⇧V` at Active Input)

| Floating Popup — Text | Floating Popup — Images |
| :---: | :---: |
| ![ClipVault Floating Cursor Popup - Text](./docs/screenshots/popup-text.png) | ![ClipVault Floating Cursor Popup - Images](./docs/screenshots/popup-images.png) |

### Settings, Themes & Custom Shortcuts

<p align="center">
  <img src="./docs/screenshots/settings.png" alt="ClipVault Settings, Themes, and Shortcuts" width="420" />
</p>

---

## Features

- **Menu bar & cursor popup** — Open ClipVault from the menu bar or press `⌥⇧V` anywhere to pop it up right where you're typing.
- **Saves text and images** — Captures copied text, screenshots, browser images, and image files copied in Finder.
- **Separate Text & Images tabs** — Quickly switch between copied text and images with live search filtering.
- **Click or shortcut to paste** — Click any item (or press `⌘1`–`⌘9` / `↑` `↓` `↩`) to paste it straight into your active app.
- **Star / Pin to top** — Star important items so they always stay pinned at the top.
- **Customizable shortcuts** — Change every shortcut in Settings, including the popup shortcut and paste slots `1`–`9`.
- **5 built-in themes** — Switch between System, Midnight, Graphite, Paper, and Ocean.
- **Local SQLite storage** — All data stays on your Mac with storage size tracking, time-range delete, and Clear All.
- **Auto-updates via GitHub** — Checks GitHub Releases automatically when opened and installs updates with one click.
- **Works on older Macs** — Universal build (`Apple Silicon` + `Intel`) supporting macOS 12.0 and newer.

---

## Installation

1. Download the latest `.zip` archive from [**GitHub Releases**](https://github.com/arkaskr/ClipVault/releases).
2. Unzip and drag **`ClipVault.app`** into **`/Applications`**.
3. Launch **ClipVault** — a clipboard icon will appear in your macOS menu bar.
4. When prompted on first paste, enable **ClipVault** under **System Settings → Privacy & Security → Accessibility** so auto-paste and cursor positioning work.

---

## Default Keyboard Shortcuts

Every shortcut can be customized or cleared in **Settings → Shortcuts**:

| Action | Default Shortcut | Scope |
| :--- | :---: | :--- |
| Open Popup at Cursor | `⌥⇧V` | Global |
| Paste Item 1 – 9 | `⌘1` – `⌘9` | When popup is open *(optional global toggle in Settings)* |
| Navigate Items | `↑` / `↓` and `↩` | When popup is open |
| Switch `Text` / `Images` | `⌘T` | When popup is open |
| Open / Close Settings | `⌘,` | When popup is open |
| Clear All History | `⌥⌘⌫` | When popup is open |
| Quit ClipVault | `⌘Q` | When popup is open |
| Dismiss Popup | `⎋` (Escape) | When popup is open |

---

## Building from Source

### Requirements
- macOS with Xcode installed (`MACOSX_DEPLOYMENT_TARGET = 12.0`)
- Zero third-party dependencies (built with native `SwiftUI`, `AppKit`, `Carbon`, `CryptoKit`, and `SQLite3`)

### Build in Xcode
1. Clone the repository:
   ```bash
   git clone https://github.com/arkaskr/ClipVault.git
   cd ClipVault
   ```
2. Open `ClipVault.xcodeproj` in Xcode.
3. Select the **ClipVault** scheme and destination **My Mac** (or **Any Mac (Apple Silicon, Intel)** for a Universal archive).
4. Press **`⌘R`** to run, or **`Product → Archive`** to build a Release `.app`.

### Build via Command Line
```bash
xcodebuild \
  -project ClipVault.xcodeproj \
  -scheme ClipVault \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  build
```

---

## Project Structure

```text
ClipVault/
├── App/
│   ├── ClipVaultApp.swift          # @main AppKit entry point (.accessory utility)
│   └── AppDelegate.swift           # Lifecycle wiring for monitor, updater, theme, shortcuts
├── Clipboard/
│   ├── ClipboardMonitor.swift      # NSPasteboard polling (text, screenshots, Finder image files)
│   ├── ClipboardManager.swift      # History state, tab/search filtering, pin & paste coordination
│   ├── CursorPositionService.swift # Accessibility caret/input-box positioning with mouse fallback
│   └── PasteService.swift          # Target app reactivation and CGEvent Cmd+V paste
├── Database/
│   ├── ClipboardEntry.swift        # Text/image entry model
│   └── DatabaseManager.swift       # Thread-safe off-main-thread SQLite WAL + image file storage
├── MenuBar/
│   └── StatusBarController.swift   # NSStatusItem, NSPopover, and floating CursorPopupPanel
├── Shortcuts/
│   ├── AppShortcut.swift           # Shortcut model and UserDefaults-backed ShortcutStore
│   └── HotKeyManager.swift         # Global Carbon RegisterEventHotKey manager
├── Updater/
│   └── AppUpdater.swift            # Native GitHub Releases checker, SHA-256 verifier, self-installer
└── Views/
    ├── AppTheme.swift              # Themes (System, Midnight, Graphite, Paper, Ocean)
    ├── PopoverContentView.swift    # Shared UI for menu bar popover and floating cursor popup
    ├── SearchBarView.swift         # Auto-focused instant search field
    ├── ClipboardListView.swift     # Scrollable list with keyboard selection and empty states
    ├── ClipboardRowView.swift      # Text/image row with shortcut badge, Star/Pin, and Delete
    ├── SettingsView.swift          # Themes, shortcuts, storage info, time-range delete, updates
    └── ShortcutRecorderRow.swift   # Interactive key combination recorder
```

---

## Data Storage & Uninstalling

ClipVault stores all history locally on your Mac:
- **Database**: `~/Library/Application Support/ClipVault/clipboard.sqlite`
- **Copied Images**: `~/Library/Application Support/ClipVault/images/`

To uninstall completely:
1. Click **Clear All History** in Settings (or **Show in Finder** to open the data folder).
2. Quit ClipVault and move `ClipVault.app` to the Trash.
3. Delete `~/Library/Application Support/ClipVault` if desired.
