import Observation
import SwiftUI

/// Tracks ephemeral popover UI navigation state.
@Observable
final class PopoverUIState {
    var isShowingSettings = false
}

/// Root SwiftUI view displayed inside the ClipVault menu bar popover.
struct PopoverContentView: View {
    @Bindable var clipboardManager: ClipboardManager
    @Bindable var appUpdater: AppUpdater
    @Bindable var uiState: PopoverUIState
    var onSelectEntry: (ClipboardEntry) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

            if !uiState.isShowingSettings {
                SearchBarView(text: $clipboardManager.searchQuery)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
            }

            Divider()

            if let errorMessage = activeErrorMessage {
                errorBanner(errorMessage)
            }

            if uiState.isShowingSettings {
                SettingsView(
                    clipboardManager: clipboardManager,
                    appUpdater: appUpdater
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ClipboardListView(
                    entries: clipboardManager.filteredEntries,
                    totalCount: clipboardManager.entries.count,
                    searchQuery: clipboardManager.searchQuery,
                    onSelectEntry: onSelectEntry,
                    onDeleteEntry: { entry in
                        clipboardManager.deleteEntry(entry)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 340, height: 400)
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
                            .fill(Color.accentColor)
                    )

                Text("ClipVault")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
            }

            Spacer(minLength: 6)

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
                .help("Database storage used")

            Button {
                uiState.isShowingSettings.toggle()
            } label: {
                Image(systemName: uiState.isShowingSettings ? "gearshape.fill" : "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(uiState.isShowingSettings ? Color.accentColor : .secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(uiState.isShowingSettings ? "Close Settings" : "Settings")
            .accessibilityLabel("Settings")
        }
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
                        .fill(Color.accentColor)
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
    PopoverContentView(
        clipboardManager: ClipboardManager(),
        appUpdater: AppUpdater(),
        uiState: PopoverUIState()
    )
    .preferredColorScheme(.light)
}

#Preview("Dark") {
    PopoverContentView(
        clipboardManager: ClipboardManager(),
        appUpdater: AppUpdater(),
        uiState: PopoverUIState()
    )
    .preferredColorScheme(.dark)
}
