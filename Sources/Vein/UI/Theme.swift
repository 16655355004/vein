import SwiftUI
import AppKit

/// Refined Monochrome Obsidian (Dark) & Alabaster (Light) design tokens for Vein.
enum VeinTheme {
    // MARK: - Dynamic NSColor Tokens (also bridged to SwiftUI Color)

    private static func dynamic(dark: NSColor, light: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? dark : light
        }
    }

    // P1-5: 3-pane luminance hierarchy (Sidebar -> MidPane -> Canvas)
    static let nsSidebar = dynamic(
        dark: NSColor(srgbRed: 0.052, green: 0.056, blue: 0.068, alpha: 1),
        light: NSColor(srgbRed: 0.935, green: 0.940, blue: 0.952, alpha: 1)
    )

    static let nsMidPane = dynamic(
        dark: NSColor(srgbRed: 0.072, green: 0.077, blue: 0.093, alpha: 1),
        light: NSColor(srgbRed: 0.962, green: 0.965, blue: 0.974, alpha: 1)
    )

    static let nsCanvas = dynamic(
        dark: NSColor(srgbRed: 0.092, green: 0.098, blue: 0.116, alpha: 1),
        light: NSColor(srgbRed: 0.996, green: 0.997, blue: 1.000, alpha: 1)
    )

    static let nsElevated = dynamic(
        dark: NSColor(srgbRed: 0.132, green: 0.141, blue: 0.166, alpha: 1),
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1)
    )

    static let nsHover = dynamic(
        dark: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.055),
        light: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.045)
    )

    static let nsSelectedRow = dynamic(
        dark: NSColor(srgbRed: 0.45, green: 0.50, blue: 0.96, alpha: 0.17),
        light: NSColor(srgbRed: 0.31, green: 0.27, blue: 0.90, alpha: 0.11)
    )

    static let nsHairline = dynamic(
        dark: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.115),
        light: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.110)
    )

    static let nsTextPrimary = dynamic(
        dark: NSColor(srgbRed: 0.92, green: 0.93, blue: 0.96, alpha: 1),
        light: NSColor(srgbRed: 0.10, green: 0.11, blue: 0.14, alpha: 1)
    )

    static let nsTextSecondary = dynamic(
        dark: NSColor(srgbRed: 0.60, green: 0.63, blue: 0.70, alpha: 1),
        light: NSColor(srgbRed: 0.38, green: 0.41, blue: 0.48, alpha: 1)
    )

    static let nsTextMuted = dynamic(
        dark: NSColor(srgbRed: 0.42, green: 0.45, blue: 0.52, alpha: 1),
        light: NSColor(srgbRed: 0.54, green: 0.57, blue: 0.64, alpha: 1)
    )

    static let nsAccent = dynamic(
        dark: NSColor(srgbRed: 0.52, green: 0.58, blue: 0.98, alpha: 1),
        light: NSColor(srgbRed: 0.31, green: 0.27, blue: 0.90, alpha: 1)
    )

    // Semantic Git Accents
    static let nsAddText = dynamic(
        dark: NSColor(srgbRed: 0.30, green: 0.85, blue: 0.58, alpha: 1),
        light: NSColor(srgbRed: 0.08, green: 0.56, blue: 0.32, alpha: 1)
    )

    static let nsAddBg = dynamic(
        dark: NSColor(srgbRed: 0.18, green: 0.78, blue: 0.48, alpha: 0.11),
        light: NSColor(srgbRed: 0.10, green: 0.72, blue: 0.38, alpha: 0.11)
    )

    static let nsAddGutterBg = dynamic(
        dark: NSColor(srgbRed: 0.18, green: 0.78, blue: 0.48, alpha: 0.17),
        light: NSColor(srgbRed: 0.10, green: 0.72, blue: 0.38, alpha: 0.17)
    )

    static let nsAddIntraBg = dynamic(
        dark: NSColor(srgbRed: 0.22, green: 0.84, blue: 0.52, alpha: 0.29),
        light: NSColor(srgbRed: 0.10, green: 0.72, blue: 0.38, alpha: 0.28)
    )

    static let nsDelText = dynamic(
        dark: NSColor(srgbRed: 0.96, green: 0.47, blue: 0.49, alpha: 1),
        light: NSColor(srgbRed: 0.78, green: 0.18, blue: 0.22, alpha: 1)
    )

    static let nsDelBg = dynamic(
        dark: NSColor(srgbRed: 0.95, green: 0.38, blue: 0.42, alpha: 0.11),
        light: NSColor(srgbRed: 0.90, green: 0.22, blue: 0.26, alpha: 0.10)
    )

    static let nsDelGutterBg = dynamic(
        dark: NSColor(srgbRed: 0.95, green: 0.38, blue: 0.42, alpha: 0.17),
        light: NSColor(srgbRed: 0.90, green: 0.22, blue: 0.26, alpha: 0.16)
    )

    static let nsDelIntraBg = dynamic(
        dark: NSColor(srgbRed: 0.96, green: 0.40, blue: 0.44, alpha: 0.30),
        light: NSColor(srgbRed: 0.90, green: 0.22, blue: 0.26, alpha: 0.26)
    )

    static let nsModText = dynamic(
        dark: NSColor(srgbRed: 0.96, green: 0.75, blue: 0.34, alpha: 1),
        light: NSColor(srgbRed: 0.74, green: 0.48, blue: 0.04, alpha: 1)
    )

    static let nsHunkHeaderBg = dynamic(
        dark: NSColor(srgbRed: 0.125, green: 0.138, blue: 0.172, alpha: 1),
        light: NSColor(srgbRed: 0.935, green: 0.945, blue: 0.97, alpha: 1)
    )

    static let nsSelectedLineBg = dynamic(
        dark: NSColor(srgbRed: 0.49, green: 0.55, blue: 0.98, alpha: 0.22),
        light: NSColor(srgbRed: 0.31, green: 0.27, blue: 0.90, alpha: 0.14)
    )

    // Graph swimlane palette (6 refined jewel tones)
    static let graphLaneColors: [NSColor] = [
        NSColor(srgbRed: 0.48, green: 0.58, blue: 0.98, alpha: 1), // Indigo
        NSColor(srgbRed: 0.28, green: 0.82, blue: 0.62, alpha: 1), // Emerald
        NSColor(srgbRed: 0.94, green: 0.62, blue: 0.36, alpha: 1), // Amber
        NSColor(srgbRed: 0.84, green: 0.46, blue: 0.88, alpha: 1), // Orchid
        NSColor(srgbRed: 0.36, green: 0.76, blue: 0.94, alpha: 1), // Sky
        NSColor(srgbRed: 0.95, green: 0.47, blue: 0.55, alpha: 1)  // Coral
    ]

    // MARK: - SwiftUI Color Bridges

    static let canvas = Color(nsColor: nsCanvas)
    static let midPane = Color(nsColor: nsMidPane)
    static let sidebar = Color(nsColor: nsSidebar)
    static let elevated = Color(nsColor: nsElevated)
    static let hover = Color(nsColor: nsHover)
    static let selectedRow = Color(nsColor: nsSelectedRow)
    static let hairline = Color(nsColor: nsHairline)
    static let textPrimary = Color(nsColor: nsTextPrimary)
    static let textSecondary = Color(nsColor: nsTextSecondary)
    static let textMuted = Color(nsColor: nsTextMuted)
    static let accent = Color(nsColor: nsAccent)
    static let addText = Color(nsColor: nsAddText)
    static let delText = Color(nsColor: nsDelText)
    static let modText = Color(nsColor: nsModText)

    static func statusColor(for kind: ChangeKind) -> Color {
        switch kind {
        case .added, .untracked: return addText
        case .deleted: return delText
        case .modified, .typeChanged: return modText
        case .renamed, .copied: return accent
        case .unmerged: return delText
        }
    }
}

/// P1-5: 激活面板顶部 1.5pt 极细焦点指示条
struct PaneFocusIndicatorBar: View {
    let isActive: Bool

    var body: some View {
        Rectangle()
            .fill(isActive ? VeinTheme.accent.opacity(0.85) : Color.clear)
            .frame(height: 1.5)
            .animation(.easeOut(duration: 0.16), value: isActive)
    }
}

// MARK: - Global Font Scale Environment Key

private struct VeinFontScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.0
}

extension EnvironmentValues {
    var veinFontScale: CGFloat {
        get { self[VeinFontScaleKey.self] }
        set { self[VeinFontScaleKey.self] = newValue }
    }
}

struct FontScalePreset: Identifiable {
    let id: String
    let label: String
    let scale: CGFloat

    static let presets: [FontScalePreset] = [
        FontScalePreset(id: "compact", label: "紧凑", scale: 0.90),
        FontScalePreset(id: "default", label: "标准", scale: 1.00),
        FontScalePreset(id: "comfortable", label: "舒适", scale: 1.15),
        FontScalePreset(id: "large", label: "大号", scale: 1.30),
        FontScalePreset(id: "xlarge", label: "超大", scale: 1.40)
    ]
}
