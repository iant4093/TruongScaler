import SwiftUI

/// The same 10 color themes as `themes.ts`, for SwiftUI apps.
///
/// A theme changes colors only: the accent (`.tint`) and, where an app asks for it,
/// a faint wash of the theme's hue over the window background. Default keeps the
/// app's own tint and no wash, so the app looks as it always did.
///
/// Use:
/// - Root view: `.appTheme(defaultTint: .white)` (pass the tint the app used before),
///   or `.appTheme(windowWash: true)` on macOS to also tint the window background.
/// - Settings: `ThemePicker()` (a `Picker`, so it works in a `Form`, a `Menu` or a list).
enum AppTheme: String, CaseIterable, Identifiable {
    case standard = "default"
    case graphite, nord, midnight, ocean, forest, mocha, plum, rose, solar

    static let storageKey = "truong.theme"

    var id: Self { self }

    var name: String {
        switch self {
        case .standard: "Default"
        case .graphite: "Graphite"
        case .nord: "Nord"
        case .midnight: "Midnight"
        case .ocean: "Ocean"
        case .forest: "Forest"
        case .mocha: "Mocha"
        case .plum: "Plum"
        case .rose: "Rosé"
        case .solar: "Solar"
        }
    }

    /// Accent for buttons, switches, selection and progress. `nil` keeps the app's own tint.
    var accent: Color? {
        switch self {
        case .standard: nil
        case .graphite: Color(hex: 0x8AB4F8)
        case .nord: Color(hex: 0x88C0D0)
        case .midnight: Color(hex: 0x9AA9FF)
        case .ocean: Color(hex: 0x6FC6C8)
        case .forest: Color(hex: 0x9FD4A8)
        case .mocha: Color(hex: 0xE0BD8F)
        case .plum: Color(hex: 0xD1A7E3)
        case .rose: Color(hex: 0xEBA9B4)
        case .solar: Color(hex: 0xE2B856)
        }
    }

    /// The hue the window background leans toward. `nil` keeps it neutral.
    var wash: Color? {
        switch self {
        case .standard, .graphite: nil
        case .nord: Color(hex: 0x5E81AC)
        case .midnight: Color(hex: 0x4C5C9E)
        case .ocean: Color(hex: 0x2F7F80)
        case .forest: Color(hex: 0x3F7A4F)
        case .mocha: Color(hex: 0x8A6A4A)
        case .plum: Color(hex: 0x7E5A8E)
        case .rose: Color(hex: 0x9A5A66)
        case .solar: Color(hex: 0x2B6A80)
        }
    }

    static var current: AppTheme {
        AppTheme(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .standard
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

private struct AppThemeModifier: ViewModifier {
    @AppStorage(AppTheme.storageKey) private var themeID = AppTheme.standard.rawValue
    let defaultTint: Color?
    let windowWash: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        let theme = AppTheme(rawValue: themeID) ?? .standard
        #if os(macOS)
        if windowWash, let wash = theme.wash {
            content
                .tint(theme.accent ?? defaultTint)
                .containerBackground(wash.opacity(0.07), for: .window)
        } else {
            content.tint(theme.accent ?? defaultTint)
        }
        #else
        content.tint(theme.accent ?? defaultTint)
        #endif
    }
}

extension View {
    /// Applies the saved theme. `defaultTint` is the tint the app uses in the Default theme.
    func appTheme(defaultTint: Color? = nil, windowWash: Bool = false) -> some View {
        modifier(AppThemeModifier(defaultTint: defaultTint, windowWash: windowWash))
    }
}

/// Settings control for the theme. Each row shows the theme's accent.
struct ThemePicker: View {
    @AppStorage(AppTheme.storageKey) private var themeID = AppTheme.standard.rawValue

    var body: some View {
        Picker("Theme", selection: $themeID) {
            ForEach(AppTheme.allCases) { theme in
                Label {
                    Text(theme.name)
                } icon: {
                    Image(systemName: "circle.fill")
                        .foregroundStyle(theme.accent ?? Color.secondary)
                }
                .tag(theme.rawValue)
            }
        }
    }
}
