import SwiftUI

/// Colour tokens. Source of truth: design/screens.html.
public enum Palette {
    public static let bg = Color(hex: 0x0B0C0E)
    public static let surface = Color(hex: 0x16181C)
    public static let surface2 = Color(hex: 0x1F2227)
    public static let line = Color(hex: 0x2A2E35)
    public static let text = Color(hex: 0xF4F3EE)
    public static let muted = Color(hex: 0x8B9099)
    public static let accent = Color(hex: 0xC8FF3D)
    public static let ghost = Color(hex: 0x4A4F57)
    public static let rest = Color(hex: 0x5AC8FA)
    public static let rehab = Color(hex: 0x3DD6C6)
    public static let alert = Color(hex: 0xFF6B4A)
    public static let cycle = Color(hex: 0xC58BFF)
    /// How much of a tint sits behind its own text.
    static let wash = 0.18
}

public enum Space {
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
}

public enum Radius {
    public static let s: CGFloat = 10
    public static let m: CGFloat = 16
    public static let l: CGFloat = 28
}

/// Minimum touch targets.
public enum Target {
    public static let standard: CGFloat = 44
    public static let workout: CGFloat = 64
    /// Full-width buttons.
    public static let action: CGFloat = 56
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
