import Combine
import SwiftUI

/// Tracks ephemeral popover and cursor popup navigation state.
final class PopoverUIState: ObservableObject {
    @Published var isShowingSettings = false
    @Published var isRecordingShortcut = false
    @Published var selectedIndex = 0
    @Published var focusTrigger = 0

    func requestSearchFocus() {
        focusTrigger &+= 1
    }
}

/// Root SwiftUI view displayed inside both the ClipVault menu bar popover and cursor popup.
struct PopoverContentView: View {
    @ObservedObject var clipboardManager: ClipboardManager
    @ObservedObject var syncCoordinator: SyncCoordinator
    @ObservedObject var appUpdater: AppUpdater
    @ObservedObject var themeStore: ThemeStore
    @ObservedObject var shortcutStore: ShortcutStore
    let hotKeyManager: HotKeyManager
    @ObservedObject var uiState: PopoverUIState
    var onSelectEntry: (ClipboardEntry) -> Void = { _ in }
    var onQuitApp: () -> Void = {}

    private var activeTheme: AppTheme {
        themeStore.selectedTheme
    }

    var body: some View {
        VStack(spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

            if !uiState.isShowingSettings {
                SearchBarView(
                    text: $clipboardManager.searchQuery,
                    focusTrigger: uiState.focusTrigger
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 8)

                tabSelector
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }

            Divider()

            if let errorMessage = activeErrorMessage {
                errorBanner(errorMessage)
            }

            if uiState.isShowingSettings {
                SettingsView(
                    clipboardManager: clipboardManager,
                    syncCoordinator: syncCoordinator,
                    appUpdater: appUpdater,
                    themeStore: themeStore,
                    shortcutStore: shortcutStore,
                    hotKeyManager: hotKeyManager,
                    uiState: uiState
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ClipboardListView(
                    entries: clipboardManager.filteredEntries,
                    totalInTabCount: clipboardManager.selectedTab == .text
                        ? clipboardManager.textEntriesCount
                        : clipboardManager.imageEntriesCount,
                    selectedTab: clipboardManager.selectedTab,
                    searchQuery: clipboardManager.searchQuery,
                    selectedIndex: uiState.selectedIndex,
                    accentColor: activeTheme.accentColor,
                    shortcutForSlot: { slotIndex in
                        let actions = ShortcutAction.pasteSlotActions
                        guard slotIndex >= 0, slotIndex < actions.count else { return nil }
                        return shortcutStore.shortcut(for: actions[slotIndex])?.displayString
                    },
                    imageProvider: { entry in
                        clipboardManager.image(for: entry)
                    },
                    onSelectEntry: onSelectEntry,
                    onTogglePin: { entry in
                        clipboardManager.togglePin(entry)
                    },
                    onDeleteEntry: { entry in
                        clipboardManager.deleteEntry(entry)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                footerBar
            }
        }
        .frame(width: 420, height: 520)
        .background(activeTheme.backgroundTint)
        .tint(activeTheme.accentColor)
        .preferredColorScheme(activeTheme.preferredColorScheme)
        .onChange(of: clipboardManager.searchQuery) { _ in
            uiState.selectedIndex = 0
        }
        .onChange(of: clipboardManager.selectedTab) { _ in
            uiState.selectedIndex = 0
        }
    }

    private var activeErrorMessage: String? {
        if let dbError = clipboardManager.lastErrorMessage {
            return dbError
        }
        if case .failed(let updateError) = appUpdater.status {
            return updateError
        }
        return nil
    }

    private var headerSection: some View {
        HStack(spacing: 6) {
            if uiState.isShowingSettings {
                Button {
                    uiState.isShowingSettings = false
                    uiState.requestSearchFocus()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Settings")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Image(systemName: "clipboard.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(activeTheme.accentColor)
                    )

                Text("ClipVault")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)

                if let popupShortcut = shortcutStore.shortcut(for: .openPopup) {
                    Text(popupShortcut.displayString)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
            }

            Spacer(minLength: 6)

            if syncCoordinator.isPhoneConnected {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                    Image(systemName: "iphone")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .help(syncCoordinator.statusSummary)
            }

            updateHeaderControl

            Text(clipboardManager.formattedStorageSize)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .help("Database and image storage used")

            Button {
                uiState.isShowingSettings.toggle()
                if !uiState.isShowingSettings {
                    uiState.requestSearchFocus()
                }
            } label: {
                Image(systemName: uiState.isShowingSettings ? "gearshape.fill" : "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(uiState.isShowingSettings ? activeTheme.accentColor : .secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(uiState.isShowingSettings ? "Close Settings" : "Settings")
            .accessibilityLabel("Settings")
        }
    }

    private var tabSelector: some View {
        HStack(spacing: 4) {
            ForEach(ClipboardFilterTab.allCases) { tab in
                let isSelected = clipboardManager.selectedTab == tab
                let count = tab == .text ? clipboardManager.textEntriesCount : clipboardManager.imageEntriesCount
                Button {
                    clipboardManager.selectedTab = tab
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab == .text ? "doc.text" : "photo")
                            .font(.system(size: 11, weight: .medium))
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        Text("(\(count))")
                            .font(.system(size: 10.5, weight: .medium))
                            .monospacedDigit()
                            .opacity(isSelected ? 0.9 : 0.65)
                    }
                    .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.85))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? activeTheme.accentColor : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.07))
        )
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            footerActionButton(
                title: "Clear",
                shortcut: shortcutStore.shortcut(for: .clearHistory)?.displayString,
                isDisabled: clipboardManager.entries.isEmpty
            ) {
                clipboardManager.clearAllEntries()
            }

            footerActionButton(
                title: "Settings",
                shortcut: shortcutStore.shortcut(for: .openSettings)?.displayString,
                isDisabled: false
            ) {
                uiState.isShowingSettings = true
            }

            Spacer(minLength: 0)

            footerActionButton(
                title: "Quit",
                shortcut: shortcutStore.shortcut(for: .quitApp)?.displayString,
                isDisabled: false,
                action: onQuitApp
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    private func footerActionButton(
        title: String,
        shortcut: String?,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .opacity(0.7)
                }
            }
            .foregroundStyle(isDisabled ? Color.secondary.opacity(0.5) : Color.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }

    @ViewBuilder
    private var updateHeaderControl: some View {
        switch appUpdater.status {
        case .updateAvailable(let release):
            Button {
                Task {
                    await appUpdater.installAvailableUpdate()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Update")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(activeTheme.accentColor)
                )
            }
            .buttonStyle(.plain)
            .help("Install ClipVault \(release.versionString) and restart")
            .accessibilityLabel("Update to \(release.versionString)")

        case .installing:
            HStack(spacing: 4) {
                ProgressView()
                    .controlSize(.mini)
                Text("Updating")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )

        default:
            EmptyView()
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)

            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.08))
    }
}

#Preview("Light") {
    let shortcuts = ShortcutStore()
    let manager = ClipboardManager()
    PopoverContentView(
        clipboardManager: manager,
        syncCoordinator: SyncCoordinator(clipboardManager: manager),
        appUpdater: AppUpdater(),
        themeStore: ThemeStore(),
        shortcutStore: shortcuts,
        hotKeyManager: HotKeyManager(shortcutStore: shortcuts),
        uiState: PopoverUIState()
    )
    .preferredColorScheme(.light)
}

#Preview("Dark") {
    let shortcuts = ShortcutStore()
    let manager = ClipboardManager()
    PopoverContentView(
        clipboardManager: manager,
        syncCoordinator: SyncCoordinator(clipboardManager: manager),
        appUpdater: AppUpdater(),
        themeStore: ThemeStore(),
        shortcutStore: shortcuts,
        hotKeyManager: HotKeyManager(shortcutStore: shortcuts),
        uiState: PopoverUIState()
    )
    .preferredColorScheme(.dark)
}
