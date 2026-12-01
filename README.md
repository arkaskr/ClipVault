# ClipVault

A fast, lightweight, native macOS clipboard manager built with **Swift**, **SwiftUI**, **AppKit**, and **SQLite**.

ClipVault runs quietly in your menu bar, captures everything you copy—both **plain text** and **images** (including screenshots and image files copied in Finder)—persists your history locally in SQLite, and lets you search and paste items right where you're typing with **`⌥⇧V`**.

[![macOS](https://img.shields.io/badge/macOS-12.0%2B-blue.svg)](https://github.com/arkaskr/ClipVault/releases)
[![Architecture](https://img.shields.io/badge/Arch-Universal%20(Apple%20Silicon%20%2B%20Intel)-lightgrey.svg)](https://github.com/arkaskr/ClipVault/releases)
[![Latest Release](https://img.shields.io/github/v/release/arkaskr/ClipVault)](https://github.com/arkaskr/ClipVault/releases)

---

## Screenshots

### Menu Bar Popover (`Text` & `Images`)

| Text History | Image History |
| :---: | :---: |
| ![ClipVault Menu Bar Popover - Text History](./image1.png) | ![ClipVault Menu Bar Popover - Image History](./image2.png) |

### Floating Cursor Popup (`⌥⇧V` at Active Input)

| Floating Popup — Text | Floating Popup — Images |
| :---: | :---: |
| ![ClipVault Floating Cursor Popup - Text](./image3.png) | ![ClipVault Floating Cursor Popup - Images](./image4.png) |

---

## Features

- **Menu Bar + Floating Cursor Popup (`⌥⇧V`)**: Click the menu bar icon anytime, or press `⌥⇧V` in any app to open ClipVault right below your active text caret or input box.
- **Text & Image History**:
  - Captures all copied plain text (URLs, snippets, OTPs, tokens, code).
  - Captures copied images from screenshots (`⌘⌃⇧4`), browser *Copy Image*, and image files copied directly in **Finder** (`PNG`, `JPEG`, `HEIC`, `GIF`, `TIFF`, etc.).
- **Dedicated `Text | Images` Toggle & Instant Search**: Filter saved text or images instantaneously as you type.
- **Click or Shortcut to Paste**: Clicking any item (or pressing `⌘1`–`⌘9` / `↑` `↓` `↩`) copies it back to the clipboard, promotes it to the top of its section, closes the popup, and pastes directly into the app you were using.
- **Star / Pin to Top**: Pin frequently used snippets or images so they always stay at the top of your history.
- **Fully Customizable Shortcuts**: Rebind **every** shortcut in Settings—including the global popup trigger (`⌥⇧V`), Paste Item `1`–`9`, tab switching, Settings, Clear History, and Quit—with optional global quick-paste mode.
- **5 Built-in Themes**: Switch between **System**, **Midnight**, **Graphite**, **Paper**, and **Ocean** in Settings.
- **Permanent Local SQLite Storage + Space Management**:
  - Stored locally at `~/Library/Application Support/ClipVault/clipboard.sqlite` (WAL mode) and `images/`.
  - Live storage size badge in the header and Settings, **Show in Finder**, bulk **Delete by Time Range** (`15m`, `1h`, `24h`, `7d`, or custom date/time range), and **Clear All History** (with `VACUUM` space reclamation).
- **Native GitHub Self-Updater**: Automatically checks [GitHub Releases](https://github.com/arkaskr/ClipVault/releases) on launch and every time you open ClipVault (using `ETag` conditional requests), displaying an inline **Update** button when a newer version is available, verifying SHA-256 + code signature, and restarting into the new version.
- **Universal macOS Compatibility**: Runs natively on **macOS 12.0 (Monterey)+** on both **Apple Silicon (`arm64`)** and **Intel (`x86_64`)** Macs.

---

## Installation

1. Download the latest `.zip` archive from [**GitHub Releases**](https://github.com/arkaskr/ClipVault/releases).
2. Unzip and drag **`ClipVault.app`** into your **`/Applications`** folder.
3. Launch **ClipVault** — a clipboard icon will appear in your macOS menu bar.
4. *(For auto-paste & caret positioning)* When prompted on your first paste, grant permission in **System Settings → Privacy & Security → Accessibility** for **ClipVault**.

---

## Default Keyboard Shortcuts

All shortcuts below can be modified or cleared in **Settings → Shortcuts**:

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
- No third-party package managers or external dependencies required (uses native `SwiftUI`, `AppKit`, `Carbon`, `CryptoKit`, and `SQLite3`)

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

ClipVault stores all history locally on your Mac and never sends clipboard data anywhere:
- **Database**: `~/Library/Application Support/ClipVault/clipboard.sqlite`
- **Copied Images**: `~/Library/Application Support/ClipVault/images/`

To uninstall completely:
1. Click **Clear All History** in Settings (or click **Show in Finder** to locate the data folder).
2. Quit ClipVault and move `ClipVault.app` to the Trash.
3. Remove `~/Library/Application Support/ClipVault` if desired.
