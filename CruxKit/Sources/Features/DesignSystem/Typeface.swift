import SwiftUI

/// The logo's typeface, Avenir Next. All its digits are one width, so timers hold still. Scales with Dynamic Type.
public enum Face: String, CaseIterable, Sendable {
    case medium = "AvenirNext-Medium"
    case demi = "AvenirNext-DemiBold"
    case bold = "AvenirNext-Bold"
}

extension Font {
    public static func crux(_ style: TextStyle, _ face: Face = .medium) -> Font {
        crux(size: size(style), face, relativeTo: style)
    }

    /// Timers and the wordmark, larger than any text style.
    public static func crux(size: CGFloat, _ face: Face = .medium, relativeTo style: TextStyle = .largeTitle) -> Font {
        .custom(face.rawValue, size: size, relativeTo: style)
    }

    /// The system's sizes; the title is a little larger, to lead the screen.
    static func size(_ style: TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 30
        case .title2: 23
        case .title3: 20
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
    }
}

extension View {
    /// Everything Crux draws starts from this: its typeface, lime controls, dark. Set once at the root; the workout,
    /// sheets and covers inherit it.
    public func cruxStyle() -> some View {
        font(.crux(.body)).tint(Palette.accent).foregroundStyle(Palette.text).preferredColorScheme(.dark)
    }

    /// The screen's title: large, light and lowercase like the wordmark. Only what's shown is lowercase; exercise
    /// names, sentences and the user's words stay as written: those are `verbatim`.
    func screenTitle(verbatim: Bool = false) -> some View {
        font(.crux(.title)).textCase(verbatim ? nil : .lowercase).foregroundStyle(Palette.text).accessibilityAddTraits(
            .isHeader)
    }

    /// A group's title inside a screen.
    func heading(verbatim: Bool = false) -> some View {
        font(.crux(.headline, .demi)).textCase(verbatim ? nil : .lowercase).foregroundStyle(Palette.text)
            .accessibilityAddTraits(.isHeader)
    }
}
