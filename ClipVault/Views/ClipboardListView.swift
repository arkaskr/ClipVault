import SwiftUI

/// Scrollable list of clipboard history entries with empty and no-results states.
struct ClipboardListView: View {
    let entries: [ClipboardEntry]
    let totalInTabCount: Int
    let selectedTab: ClipboardFilterTab
    let searchQuery: String
    let accentColor: Color
    let imageProvider: (ClipboardEntry) -> NSImage?
    let onSelectEntry: (ClipboardEntry) -> Void
    let onTogglePin: (ClipboardEntry) -> Void
    let onDeleteEntry: (ClipboardEntry) -> Void

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        if totalInTabCount == 0 {
            emptyHistoryState
        } else if entries.isEmpty && !trimmedQuery.isEmpty {
            emptySearchState
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(entries) { entry in
                        ClipboardRowView(
                            entry: entry,
                            previewImage: entry.kind == .image ? imageProvider(entry) : nil,
                            accentColor: accentColor,
                            onSelect: { onSelectEntry(entry) },
                            onTogglePin: { onTogglePin(entry) },
                            onDelete: { onDeleteEntry(entry) }
                        )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    private var emptyHistoryState: some View {
        VStack(spacing: 10) {
            Image(systemName: selectedTab == .text ? "clipboard" : "photo.on.rectangle")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 2)

            Text(selectedTab == .text ? "No Text History" : "No Copied Images")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)

            Text(
                selectedTab == .text
                    ? "Your copied text, links, and snippets will appear here."
                    : "Screenshots and copied images will appear here."
            )
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    private var emptySearchState: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 2)

            Text("No Matching Clips")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)

            Text("No saved entries match \"\(trimmedQuery)\".")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }
}
