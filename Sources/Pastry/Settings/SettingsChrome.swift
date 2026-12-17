import SwiftUI
import AppKit

enum AppAppearance: String, CaseIterable {
    case automatic, light, dark

    @MainActor
    func apply() {
        switch self {
        case .automatic: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

// MARK: - Design color tokens + shared settings card chrome

/// App-wide color tokens. Prefer these over inline `Color(red:)` literals.
enum PastryPalette {
    enum SoftwareUpdate {
        static let window = Color(red: 0.965, green: 0.960, blue: 0.985)
        static let border = Color(red: 0.60, green: 0.56, blue: 0.72).opacity(0.20)
        static let accent = Color(red: 0.42, green: 0.38, blue: 0.82)
        static let success = Color(red: 0.18, green: 0.58, blue: 0.43)
        static let primaryText = Color(red: 0.12, green: 0.115, blue: 0.16)
        static let secondaryText = Color(red: 0.39, green: 0.37, blue: 0.47)
        static let mutedText = Color(red: 0.56, green: 0.53, blue: 0.62)
    }

    // Settings surface
    private static func adaptive(_ light: Color, _ dark: Color) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }

    static let settingsPane = adaptive(.white, Color(white: 0.11))
    static let settingsGroup = adaptive(Color(white: 0.965), Color(white: 0.16))
    static let controlSurface = adaptive(.white, Color(white: 0.30))
    static let lightInk = Color(red: 0.122, green: 0.145, blue: 0.161)
    static let ink = adaptive(lightInk, Color(white: 0.94))
    static let bodyText = adaptive(Color(white: 0.25), Color(white: 0.84))
    static let supportingText = adaptive(Color(white: 0.42), Color(white: 0.68))
    static let muted = adaptive(Color(red: 0.31, green: 0.35, blue: 0.38), Color(white: 0.76))
    static let cream = Color(red: 0.949, green: 0.933, blue: 0.886)
    /// 深色 chrome：设置侧栏 / Overlay·Filter 着色底（原 overlaySurface 并入）
    static let sidebar = Color(red: 0.20, green: 0.23, blue: 0.24)
    static let cardFill = adaptive(.white.opacity(0.56), Color(white: 0.16))
    static let cardFillSoft = adaptive(.white.opacity(0.42), Color(white: 0.18))
    static let keycapBase = adaptive(cream, Color(white: 0.23))
    static let hairline = ink.opacity(UIConstants.Settings.hairlineOpacity)

    // Brand / warm
    static let warmAccent = Color.pastryWarmAccent
    static let primaryActionFill = Color(red: 0.630, green: 0.394, blue: 0.156)
    /// AppKit twin of `warmAccent` for NSView drawing.
    static let warmAccentNS = NSColor.pastryWarmAccent
    static let warmInk = Color(red: 0.23, green: 0.15, blue: 0.06)
    static let warmGold = Color(red: 0.86, green: 0.62, blue: 0.28)
    static let warmGoldSoft = Color(red: 0.90, green: 0.70, blue: 0.40)
    static let warmBorder = Color(red: 0.718, green: 0.451, blue: 0.153)

    // Semantic
    static let danger = Color(red: 0.724, green: 0.267, blue: 0.247)
    static let dangerBorder = Color(red: 0.620, green: 0.194, blue: 0.176)
    static let dangerStrong = Color(red: 0.84, green: 0.12, blue: 0.10)
    static let dangerGlow = Color(red: 1.0, green: 0.36, blue: 0.34)
    static let success = Color(red: 0.188, green: 0.82, blue: 0.345)
    static let successDeep = Color(red: 0.180, green: 0.498, blue: 0.333)

    // Settings controls
    static let selectedSegmentFill = adaptive(.white, .black)
    static let selectedSegmentText = adaptive(lightInk, .white)
    static let switchOn = adaptive(warmAccent, Color(white: 0.80))
    static let switchOnThumb = adaptive(.white, Color(white: 0.18))
    static let switchOff = adaptive(Color(red: 0.780, green: 0.765, blue: 0.730), Color(white: 0.37))
    static let dangerText = adaptive(danger, Color(nsColor: .systemRed))
    static let successText = adaptive(successDeep, Color(nsColor: .systemGreen))
}

/// Compatibility alias — prefer `PastryPalette` in new code.
typealias SettingsPalette = PastryPalette

extension View {
    /// Single fill + hairline (+ optional clip). Prefer this over per-call-site shape stacks.
    @ViewBuilder
    func settingsCardChrome(
        cornerRadius: CGFloat = UIConstants.Radius.panel,
        fill: Color = PastryPalette.cardFill,
        clip: Bool = false
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let styled = background(
            shape
                .fill(fill)
                .overlay(shape.stroke(PastryPalette.hairline, lineWidth: UIConstants.Stroke.hairline))
        )
        if clip {
            styled.clipShape(shape)
        } else {
            styled
        }
    }
}
