import SwiftUI

/// Runs an async action from a button.
@MainActor func run(_ action: @escaping @MainActor () async -> Void) -> () -> Void {
    { Task { await action() } }
}

extension View {
    /// At least a standard tap target each way.
    func target() -> some View {
        frame(minWidth: Target.standard, minHeight: Target.standard)
    }

    /// A raised panel on the screen background.
    func surface() -> some View {
        background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
    }

    /// A text field's padding, height and fill.
    func field() -> some View {
        padding(Space.m).frame(minHeight: Target.standard)
            .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.s)).foregroundStyle(Palette.text)
    }
}

/// A full-width button: `fill` behind `text`, at least `height` tall.
struct FillStyle: ButtonStyle {
    var fill: Color
    var text: Color
    var height: CGFloat = Target.standard
    var radius: CGFloat = Radius.m

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(text).background(fill, in: RoundedRectangle(cornerRadius: radius))
    }
}

extension ButtonStyle where Self == FillStyle {
    /// The screen's primary action.
    static var primary: FillStyle { FillStyle(fill: Palette.accent, text: Palette.bg) }
    /// Its alternatives.
    static var secondary: FillStyle { FillStyle(fill: Palette.surface2, text: Palette.text) }
    /// A workout-sized primary action, greyed until `enabled`.
    static func large(enabled: Bool) -> FillStyle {
        FillStyle(fill: enabled ? Palette.accent : Palette.ghost, text: Palette.bg, height: Target.workout)
    }
}

/// Small spaced capitals above a title: "TODAY", "ADJUST PLAN".
struct Eyebrow: View {
    let text: String
    var tint = Palette.accent

    var body: some View {
        Text(text).font(.caption.weight(.semibold)).tracking(1.2).textCase(.uppercase).foregroundStyle(tint)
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

/// An icon-only button whose whole target takes taps; `title` is for VoiceOver.
@MainActor func iconButton(
    _ title: String, _ icon: String, size: CGFloat = Target.standard, run: @escaping () -> Void
) -> some View {
    Button(action: run) {
        Label(title, systemImage: icon).labelStyle(.iconOnly).frame(minWidth: size, minHeight: size).contentShape(
            Rectangle())
    }
}

/// Shown until a save works again.
public struct SaveFailed: View {
    public init() {}

    public var body: some View {
        Label("Couldn't save. Try again.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Palette.alert)
    }
}

/// Muted guidance text.
func note(_ text: String) -> Text {
    Text(text).foregroundStyle(Palette.muted)
}
