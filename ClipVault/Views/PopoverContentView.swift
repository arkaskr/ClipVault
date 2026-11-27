import SwiftUI

/// Root SwiftUI view displayed inside the ClipVault menu bar popover.
struct PopoverContentView: View {
    @Bindable var clipboardManager: ClipboardManager
    var onSelectEntry: (ClipboardEntry) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

            SearchBarView(text: $clipboardManager.searchQuery)
                .padding(.horizontal, 14)
                .padding(.bottom, 12)

            Divider()

            if let errorMessage = clipboardManager.lastErrorMessage {
                errorBanner(errorMessage)
            }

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
        .frame(width: 340, height: 400)
    }

    private var headerSection: some View {
        HStack(spacing: 8) {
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

            Spacer()

            Button(action: {}) {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel("Settings")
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
    PopoverContentView(clipboardManager: ClipboardManager())
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    PopoverContentView(clipboardManager: ClipboardManager())
        .preferredColorScheme(.dark)
}
