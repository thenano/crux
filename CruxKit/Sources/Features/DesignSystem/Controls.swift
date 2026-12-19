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
}

/// A full-width button: `fill` behind `text`, at least `height` tall.
struct FillStyle: ButtonStyle {
    var fill: Color
    var text: Color
    var height: CGFloat = Target.standard

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(text).background(fill, in: RoundedRectangle(cornerRadius: Radius.m))
    }
}

extension ButtonStyle where Self == FillStyle {
    /// The screen's primary action.
    static var primary: FillStyle { FillStyle(fill: Palette.accent, text: Palette.bg) }
    /// Its alternatives.
    static var secondary: FillStyle { FillStyle(fill: Palette.surface2, text: Palette.text) }
}

/// Small spaced capitals above a title: "TODAY", "ADJUST PLAN".
struct Eyebrow: View {
    let text: String
    var tint = Palette.accent

    var body: some View {
        Text(text).font(.caption.weight(.semibold)).tracking(1.2).textCase(.uppercase).foregroundStyle(tint)
    }
}
