import SwiftUI

/// Scrollable list of clipboard history entries with shortcut badges, keyboard selection, and empty states.
struct ClipboardListView: View {
    let entries: [ClipboardEntry]
    let totalInTabCount: Int
    let selectedTab: ClipboardFilterTab
    let searchQuery: String
    let selectedIndex: Int
    let accentColor: Color
    let shortcutForSlot: (Int) -> String?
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
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            ClipboardRowView(
                                entry: entry,
                                previewImage: entry.kind == .image ? imageProvider(entry) : nil,
                                shortcutLabel: index < 9 ? shortcutForSlot(index) : nil,
                                isSelected: index == selectedIndex,
                                accentColor: accentColor,
                                onSelect: { onSelectEntry(entry) },
                                onTogglePin: { onTogglePin(entry) },
                                onDelete: { onDeleteEntry(entry) }
                            )
                            .id(entry.id)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .onChange(of: selectedIndex) { newIndex in
                    guard newIndex >= 0, newIndex < entries.count else { return }
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(entries[newIndex].id, anchor: .center)
                    }
                }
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
                    : "Screenshots and copied image files will appear here."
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
