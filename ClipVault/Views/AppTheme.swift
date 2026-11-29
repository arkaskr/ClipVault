import AppKit
import Combine
import SwiftUI

/// Visual themes selectable from ClipVault Settings.
enum AppTheme: String, CaseIterable, Identifiable {
    case system
    case midnight
    case graphite
    case paper
    case ocean

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "System"
        case .midnight: return "Midnight"
        case .graphite: return "Graphite"
        case .paper: return "Paper"
        case .ocean: return "Ocean"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system:
            return nil
        case .midnight, .graphite, .ocean:
            return .dark
        case .paper:
            return .light
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system:
            return nil
        case .midnight, .graphite, .ocean:
            return NSAppearance(named: .darkAqua)
        case .paper:
            return NSAppearance(named: .aqua)
        }
    }

    var accentColor: Color {
        switch self {
        case .system:
            return .accentColor
        case .midnight:
            return Color(red: 0.25, green: 0.62, blue: 1.0)
        case .graphite:
            return Color(red: 0.56, green: 0.52, blue: 0.98)
        case .paper:
            return Color(red: 0.85, green: 0.42, blue: 0.16)
        case .ocean:
            return Color(red: 0.12, green: 0.74, blue: 0.72)
        }
    }

    var backgroundTint: Color {
        switch self {
        case .system:
            return .clear
        case .midnight:
            return Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.65)
        case .graphite:
            return Color(red: 0.10, green: 0.10, blue: 0.12).opacity(0.65)
        case .paper:
            return Color(red: 0.98, green: 0.96, blue: 0.92).opacity(0.75)
        case .ocean:
            return Color(red: 0.04, green: 0.13, blue: 0.17).opacity(0.68)
        }
    }

    var swatchBackground: Color {
        switch self {
        case .system:
            return Color.gray.opacity(0.35)
        case .midnight:
            return Color(red: 0.09, green: 0.13, blue: 0.24)
        case .graphite:
            return Color(red: 0.16, green: 0.16, blue: 0.19)
        case .paper:
            return Color(red: 0.96, green: 0.93, blue: 0.87)
        case .ocean:
            return Color(red: 0.06, green: 0.19, blue: 0.24)
        }
    }
}

/// Persists the user's selected popover theme across app launches.
final class ThemeStore: ObservableObject {
    private static let storageKey = "clipvault.selectedTheme"

    @Published var selectedTheme: AppTheme {
        didSet {
            UserDefaults.standard.set(selectedTheme.rawValue, forKey: Self.storageKey)
        }
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.storageKey)
        self.selectedTheme = saved.flatMap(AppTheme.init(rawValue:)) ?? .system
    }
}
