import SwiftUI

/// Root SwiftUI view displayed inside the ClipVault menu bar popover.
struct PopoverContentView: View {
    @State private var searchText = ""

    var body: some View {
        VStack(spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

            searchPlaceholder
                .padding(.horizontal, 14)
                .padding(.bottom, 12)

            Divider()

            emptyStateSection
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 24)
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

    private var searchPlaceholder: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("Search clipboard history...", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var emptyStateSection: some View {
        VStack(spacing: 10) {
            Image(systemName: "clipboard")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 2)

            Text("No Clipboard History")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)

            Text("Your copied text, links, and snippets will appear here.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview("Light") {
    PopoverContentView()
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    PopoverContentView()
        .preferredColorScheme(.dark)
}
