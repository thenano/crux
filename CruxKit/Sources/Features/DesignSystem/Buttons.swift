import SwiftUI

/// The button hierarchy: one filled `primary` per screen, `secondary` for its alternatives, `quiet` to leave or
/// dismiss, `pill` for answers inside a card. All read lowercase and give under the finger.
struct FillStyle: ButtonStyle {
    var fill: Color
    var text: Color

    func makeBody(configuration: Configuration) -> some View {
        Filled(configuration: configuration, fill: fill, text: text)
    }

    /// Disabled it loses its fill, so a lime button always means go.
    struct Filled: View {
        let configuration: Configuration
        let fill: Color
        let text: Color
        @Environment(\.isEnabled) var enabled

        var body: some View {
            configuration.label.font(.crux(.headline, .bold)).multilineTextAlignment(.center)
                .padding(.horizontal, Space.l).padding(.vertical, Space.s)
                .frame(maxWidth: .infinity, minHeight: Target.action)
                .foregroundStyle(enabled ? text : Palette.muted)
                .background(enabled ? fill : Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.l))
                .pressable(configuration.isPressed)
        }
    }
}

/// An answer inside a card, sized to its words.
struct PillStyle: ButtonStyle {
    var tint: Color
    var fill: Color

    func makeBody(configuration: Configuration) -> some View {
        Pill(configuration: configuration, tint: tint, fill: fill)
    }

    struct Pill: View {
        let configuration: Configuration
        let tint: Color
        let fill: Color
        @Environment(\.dynamicTypeSize) var typeSize

        var body: some View {
            // Large text wraps rather than losing the words that tell the answers apart.
            configuration.label.font(.crux(.subheadline, .demi)).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Space.l)
                .frame(minWidth: Target.standard, minHeight: Target.standard)
                .foregroundStyle(tint).background(fill, in: Capsule())
                .pressable(configuration.isPressed)
        }
    }
}

/// Words only, full width: later, discard, start again.
struct QuietStyle: ButtonStyle {
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.crux(.body, .demi)).foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: Target.standard)
            .pressable(configuration.isPressed)
    }
}

extension ButtonStyle where Self == FillStyle {
    /// The screen's one primary action.
    static var primary: FillStyle { FillStyle(fill: Palette.accent, text: Palette.bg) }
    /// Its alternatives.
    static var secondary: FillStyle { FillStyle(fill: Palette.surface2, text: Palette.text) }
}

extension ButtonStyle where Self == PillStyle {
    /// The suggested answer.
    static func pill(_ tint: Color = Palette.accent) -> PillStyle {
        PillStyle(tint: tint, fill: tint.opacity(Palette.wash))
    }
    /// The other answers.
    static var plainPill: PillStyle { PillStyle(tint: Palette.muted, fill: Palette.surface2) }
}

extension PillStyle {
    /// An on or off answer.
    static func choice(_ on: Bool, tint: Color) -> PillStyle { on ? .pill(tint) : .plainPill }
}

extension ButtonStyle where Self == QuietStyle {
    static func quiet(_ tint: Color = Palette.muted) -> QuietStyle { QuietStyle(tint: tint) }
}

extension View {
    /// How every Crux button responds.
    func pressable(_ pressed: Bool) -> some View { modifier(Pressable(pressed: pressed)) }
}

struct Pressable: ViewModifier {
    let pressed: Bool
    @Environment(\.isEnabled) var enabled
    @Environment(\.accessibilityReduceMotion) var still

    func body(content: Content) -> some View {
        content.textCase(.lowercase).contentShape(Rectangle())
            .opacity(pressed ? 0.75 : enabled ? 1 : 0.6)
            .scaleEffect(pressed && !still ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: pressed)
    }
}

/// A full-width primary button.
@MainActor func primaryButton(_ title: String, run: @escaping () -> Void) -> some View {
    Button(title, action: run).buttonStyle(.primary)
}

/// A full-width secondary button.
@MainActor func secondaryButton(_ title: String, run: @escaping () -> Void) -> some View {
    Button(title, action: run).buttonStyle(.secondary)
}

/// A full-width button of words only.
@MainActor func quietButton(_ title: String, tint: Color = Palette.muted, run: @escaping () -> Void) -> some View {
    Button(title, action: run).buttonStyle(.quiet(tint))
}

/// An icon-only button whose whole target takes taps; `title` is for VoiceOver.
@MainActor func iconButton(
    _ title: String, _ icon: String, size: CGFloat = Target.standard, run: @escaping () -> Void
) -> some View {
    Button(action: run) {
        Label(title, systemImage: icon).labelStyle(.iconOnly).font(.title3)
            .frame(minWidth: size, minHeight: size).contentShape(Rectangle())
    }
}
