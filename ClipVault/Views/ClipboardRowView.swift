import AppKit
import SwiftUI

/// Displays a single saved text or image clipboard entry with its shortcut badge, Star/Pin, and Delete actions.
struct ClipboardRowView: View {
    let entry: ClipboardEntry
    let previewImage: NSImage?
    let shortcutLabel: String?
    let isSelected: Bool
    let accentColor: Color
    let onSelect: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var isPinHovered = false
    @State private var isDeleteHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: onSelect) {
                contentBody
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 3) {
                if entry.source == .android {
                    Image(systemName: "iphone")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(accentColor)
                        .help(entry.deviceName.map { "Synced from \($0)" } ?? "Synced from Android")
                        .accessibilityLabel("Synced from phone")
                }

                if let shortcutLabel {
                    Text(shortcutLabel)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(isSelected ? accentColor : .secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }

                Button(action: onTogglePin) {
                    Image(systemName: entry.isPinned ? "star.fill" : "star")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(pinForegroundColor)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isPinHovered ? Color.yellow.opacity(0.14) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isPinHovered = hovering
                }
                .help(entry.isPinned ? "Unpin from top" : "Pin to top")
                .accessibilityLabel(entry.isPinned ? "Unpin entry" : "Pin entry")

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isDeleteHovered ? Color.red : Color.secondary)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isDeleteHovered ? Color.red.opacity(0.12) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isDeleteHovered = hovering
                }
                .help("Delete entry")
                .accessibilityLabel("Delete entry")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(rowBackgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(rowBorderColor, lineWidth: isSelected ? 1.3 : 1)
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        switch entry.kind {
        case .text:
            Text(entry.content)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)

        case .image:
            HStack(spacing: 10) {
                if let previewImage {
                    Image(nsImage: previewImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 135, maxHeight: 78)
                        .background(Color.primary.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                        )
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(.secondary)
                        .frame(width: 64, height: 48)
                        .background(Color.primary.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.dimensionsLabel ?? "Copied Image")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)

                    Text("Click to paste")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private var pinForegroundColor: Color {
        if entry.isPinned {
            return Color.orange
        }
        return isPinHovered ? Color.orange.opacity(0.85) : Color.secondary
    }

    private var rowBackgroundColor: Color {
        if isSelected {
            return accentColor.opacity(0.15)
        }
        if entry.isPinned {
            return accentColor.opacity(isHovered ? 0.12 : 0.08)
        }
        return Color.primary.opacity(isHovered ? 0.08 : 0.04)
    }

    private var rowBorderColor: Color {
        if isSelected {
            return accentColor.opacity(0.55)
        }
        if entry.isPinned {
            return accentColor.opacity(isHovered ? 0.35 : 0.22)
        }
        return Color.primary.opacity(isHovered ? 0.12 : 0.07)
    }
}
