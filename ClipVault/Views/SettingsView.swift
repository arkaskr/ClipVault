import SwiftUI

/// In-popover settings view showing theme options, customizable shortcuts, storage, time-range deletion, updates, and Clear All.
struct SettingsView: View {
    private enum TimeRangePreset: String, CaseIterable, Identifiable {
        case last15Minutes = "15m"
        case lastHour = "1h"
        case last24Hours = "24h"
        case last7Days = "7d"
        case custom = "Custom"

        var id: String { rawValue }

        func resolvedRange(now: Date, customStart: Date, customEnd: Date) -> (Date, Date) {
            switch self {
            case .last15Minutes:
                return (now.addingTimeInterval(-15 * 60), now)
            case .lastHour:
                return (now.addingTimeInterval(-60 * 60), now)
            case .last24Hours:
                return (now.addingTimeInterval(-24 * 60 * 60), now)
            case .last7Days:
                return (now.addingTimeInterval(-7 * 24 * 60 * 60), now)
            case .custom:
                return (min(customStart, customEnd), max(customStart, customEnd))
            }
        }
    }

    @ObservedObject var clipboardManager: ClipboardManager
    @ObservedObject var syncCoordinator: SyncCoordinator
    @ObservedObject var appUpdater: AppUpdater
    @ObservedObject var themeStore: ThemeStore
    @ObservedObject var shortcutStore: ShortcutStore
    let hotKeyManager: HotKeyManager
    @ObservedObject var uiState: PopoverUIState

    @State private var selectedPreset: TimeRangePreset = .lastHour
    @State private var customStartDate = Date().addingTimeInterval(-60 * 60)
    @State private var customEndDate = Date()
    @State private var isConfirmingClearAll = false
    @State private var isShowingPairingQR = false

    private var activeTheme: AppTheme {
        themeStore.selectedTheme
    }

    private var activeRange: (start: Date, end: Date) {
        selectedPreset.resolvedRange(
            now: Date(),
            customStart: customStartDate,
            customEnd: customEndDate
        )
    }

    private var matchingEntryCount: Int {
        clipboardManager.entriesCount(from: activeRange.start, to: activeRange.end)
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                phoneSyncSection
                appearanceSection
                shortcutsSection
                storageSection
                timeRangeDeletionSection
                updatesSection
                clearAllSection
            }
            .padding(14)
            .frame(width: 420, alignment: .leading)
        }
        .frame(width: 420)
    }

    private var phoneSyncSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Phone Sync (Android)")

            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $syncCoordinator.isSyncEnabled) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Enable Local Sync Server")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.primary)
                        HStack(spacing: 5) {
                            Circle()
                                .fill(syncStatusColor)
                                .frame(width: 6, height: 6)
                            Text(syncCoordinator.statusSummary)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                if syncCoordinator.isSyncEnabled {
                    Divider()

                    Toggle(isOn: $syncCoordinator.autoCopyToClipboard) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Auto-copy Incoming Clips")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.primary)
                            Text("Place synced text or images on your clipboard for instant ⌘V")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    Divider()

                    HStack(spacing: 8) {
                        Button {
                            syncCoordinator.refreshPairingInfo()
                            isShowingPairingQR.toggle()
                        } label: {
                            Label(
                                isShowingPairingQR ? "Hide Pairing QR" : "Show Pairing QR",
                                systemImage: "qrcode"
                            )
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(activeTheme.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(activeTheme.accentColor.opacity(0.14))
                            )
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 6)

                        Button("Reset Token") {
                            syncCoordinator.unpairAndResetToken()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .help("Revokes previously paired phones and generates a new QR code")
                    }

                    if isShowingPairingQR {
                        VStack(spacing: 8) {
                            if let qrImage = syncCoordinator.pairingQRImage {
                                Image(nsImage: qrImage)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 170, height: 170)
                                    .padding(10)
                                    .background(Color.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }

                            Text("Scan this QR code in the ClipVault Android app")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)

                            if !syncCoordinator.localAddresses.isEmpty {
                                Text("IP: \(syncCoordinator.localAddresses.joined(separator: ", ")) · Port \(syncCoordinator.listeningPort)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                    }
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    private var syncStatusColor: Color {
        switch syncCoordinator.serverState {
        case .listening:
            return syncCoordinator.isPhoneConnected ? .green : .orange
        case .starting:
            return .yellow
        case .failed:
            return .red
        case .stopped:
            return .secondary
        }
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Appearance")

            HStack(spacing: 6) {
                ForEach(AppTheme.allCases) { theme in
                    let isSelected = themeStore.selectedTheme == theme
                    Button {
                        themeStore.selectedTheme = theme
                    } label: {
                        VStack(spacing: 5) {
                            ZStack {
                                Circle()
                                    .fill(theme.swatchBackground)
                                    .frame(width: 24, height: 24)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                                    )

                                Circle()
                                    .fill(theme.accentColor)
                                    .frame(width: 10, height: 10)
                            }

                            Text(theme.displayName)
                                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? activeTheme.accentColor.opacity(0.16) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(isSelected ? activeTheme.accentColor : Color.clear, lineWidth: 1.2)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    private var shortcutsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                sectionTitle("Shortcuts")
                Spacer()
                Button("Reset Defaults") {
                    shortcutStore.resetToDefaults()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(activeTheme.accentColor)
            }

            VStack(alignment: .leading, spacing: 8) {
                shortcutRow(for: .openPopup)

                Divider()

                Toggle(isOn: $shortcutStore.globalQuickPasteEnabled) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Global Quick-Paste Shortcuts")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary)
                        Text("Allow Paste Item 1–9 shortcuts even when popup is closed")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Divider()

                ForEach(ShortcutAction.pasteSlotActions) { action in
                    shortcutRow(for: action)
                }

                Divider()

                ForEach(ShortcutAction.utilityActions) { action in
                    shortcutRow(for: action)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    private func shortcutRow(for action: ShortcutAction) -> some View {
        ShortcutRecorderRow(
            action: action,
            currentShortcut: shortcutStore.shortcut(for: action),
            accentColor: activeTheme.accentColor,
            requiresModifier: true,
            onShortcutChanged: { updated in
                shortcutStore.setShortcut(updated, for: action)
            },
            onRecordingStateChanged: { recording in
                uiState.isRecordingShortcut = recording
                hotKeyManager.setPaused(recording)
            }
        )
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Storage")

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Storage Used")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)

                    Spacer(minLength: 8)

                    Text(storageSummaryText)
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Database Path")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.primary)

                        Spacer(minLength: 8)

                        Button {
                            clipboardManager.revealStorageInFinder()
                        } label: {
                            Label("Show in Finder", systemImage: "folder")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(activeTheme.accentColor)
                        }
                        .buttonStyle(.plain)
                    }

                    Text(clipboardManager.displayStoragePath)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    private var timeRangeDeletionSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Delete by Time Range")

            VStack(alignment: .leading, spacing: 10) {
                presetSelector

                if selectedPreset == .custom {
                    VStack(spacing: 6) {
                        customDateRow(title: "From", selection: $customStartDate)
                        customDateRow(title: "To", selection: $customEndDate)
                    }
                    .padding(.top, 2)
                }

                HStack(spacing: 8) {
                    Text(matchingSummaryText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    Button {
                        let range = activeRange
                        isConfirmingClearAll = false
                        clipboardManager.deleteEntries(from: range.start, to: range.end)
                    } label: {
                        Label("Delete Range", systemImage: "trash")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(matchingEntryCount > 0 ? Color.red : Color.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(matchingEntryCount > 0 ? Color.red.opacity(0.14) : Color.primary.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(matchingEntryCount == 0)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    private var presetSelector: some View {
        HStack(spacing: 3) {
            ForEach(TimeRangePreset.allCases) { preset in
                let isSelected = selectedPreset == preset
                Button {
                    selectedPreset = preset
                } label: {
                    Text(preset.rawValue)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.85))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? activeTheme.accentColor : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.07))
        )
    }

    private func customDateRow(title: String, selection: Binding<Date>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)

            DatePicker("", selection: selection, displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
                .datePickerStyle(.stepperField)
                .controlSize(.small)

            Spacer(minLength: 0)
        }
    }

    private var updatesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Updates")

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Version \(appUpdater.currentVersionString)")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)

                    Text(updateStatusSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if let release = appUpdater.availableRelease {
                    Button {
                        Task {
                            await appUpdater.installAvailableUpdate()
                        }
                    } label: {
                        Label("Install \(release.versionString)", systemImage: "arrow.down.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(activeTheme.accentColor)
                            )
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        Task {
                            await appUpdater.checkForUpdates(silent: false)
                        }
                    } label: {
                        Text(appUpdater.isInstalling ? "Installing..." : (appUpdater.isChecking ? "Checking..." : "Check Now"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(activeTheme.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(activeTheme.accentColor.opacity(0.14))
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(appUpdater.isChecking || appUpdater.isInstalling)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    private var updateStatusSubtitle: String {
        switch appUpdater.status {
        case .idle:
            return "Checks GitHub Releases automatically"
        case .checking:
            return "Checking GitHub Releases..."
        case .upToDate:
            return "You're up to date"
        case .updateAvailable(let release):
            return "v\(release.versionString) available on GitHub"
        case .installing(let version):
            return "Installing v\(version)..."
        case .failed(let message):
            return message
        }
    }

    private var clearAllSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Clear History")

            if isConfirmingClearAll {
                HStack(spacing: 8) {
                    Text("Delete all \(itemCountText(clipboardManager.entries.count))?")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Button("Cancel") {
                        isConfirmingClearAll = false
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )

                    Button("Confirm") {
                        clipboardManager.clearAllEntries()
                        isConfirmingClearAll = false
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.red)
                    )
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(cardBackground)
                .overlay(cardBorder)
            } else {
                Button {
                    isConfirmingClearAll = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash.slash")
                            .font(.system(size: 12, weight: .medium))
                        Text("Clear All History")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(clipboardManager.entries.isEmpty ? Color.secondary : Color.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(clipboardManager.entries.isEmpty ? Color.primary.opacity(0.05) : Color.red.opacity(0.14))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(clipboardManager.entries.isEmpty ? Color.primary.opacity(0.07) : Color.red.opacity(0.25), lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(clipboardManager.entries.isEmpty)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 2)
    }

    private var storageSummaryText: String {
        "\(clipboardManager.formattedStorageSize) · \(itemCountText(clipboardManager.entries.count))"
    }

    private var matchingSummaryText: String {
        "\(itemCountText(matchingEntryCount)) in range"
    }

    private func itemCountText(_ count: Int) -> String {
        count == 1 ? "1 item" : "\(count) items"
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color.primary.opacity(0.055))
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
    }
}
