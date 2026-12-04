import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

/// Design tokens, mirrored from design/tokens/*.css.
enum Theme {
    // Surfaces
    static let ink = Color(hex: 0x0E1116)
    static let ink2 = Color(hex: 0x141922)
    static let ink3 = Color(hex: 0x1B212B)
    static let ink4 = Color(hex: 0x252C38)
    static let signalSurface = Color(hex: 0x0F1319)

    // Text
    static let paper = Color(hex: 0xF5F3EE)
    static let slate = Color(hex: 0x8A93A3)
    static let slate2 = Color(hex: 0x5E6676)

    // Accents
    /// The current mode's colours. `mint` and `cyan` keep their original names from the design tokens,
    /// but now follow the mode: mint/cyan for Practice, yellow/amber for Learn, red/orange for Rebuild.
    static var accent = Accent.practice
    static var mint: Color { accent.primary }
    static var cyan: Color { accent.secondary }
    static let amber = Color(hex: 0xFFB84D)
    static let rose = Color(hex: 0xFF6B7A)

    // Lines and glass
    static let line = Color(hex: 0xF5F3EE, alpha: 0.10)
    static let line2 = Color(hex: 0xF5F3EE, alpha: 0.16)
    static let glass = Color(hex: 0x141922, alpha: 0.74)
    static let glassStrong = Color(hex: 0x0E1116, alpha: 0.88)

    static var glow: LinearGradient { LinearGradient(colors: [mint, cyan], startPoint: .leading, endPoint: .trailing) }
    static var glowDiagonal: LinearGradient {
        LinearGradient(colors: [mint, cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// --ease-calm: cubic-bezier(.2,.7,.2,1)
    static func calm(_ duration: Double) -> Animation {
        .timingCurve(0.2, 0.7, 0.2, 1, duration: duration)
    }

    private static let hasInter = NSFont(name: "Inter", size: 12) != nil
    private static let hasJetBrains = NSFont(name: "JetBrains Mono", size: 12) != nil

    /// Inter when installed, otherwise the system font.
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        hasInter ? Font.custom("Inter", fixedSize: size).weight(weight) : .system(size: size, weight: weight)
    }

    /// JetBrains Mono when installed, otherwise SF Mono.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        hasJetBrains
            ? Font.custom("JetBrains Mono", fixedSize: size).weight(weight)
            : .system(size: size, weight: weight, design: .monospaced)
    }
}
