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

    /// A raised panel holding a card's content.
    func panel() -> some View {
        padding(Space.l).frame(maxWidth: .infinity, alignment: .leading).surface()
    }

    /// The screen's action, pinned above the tab bar; what scrolls behind it fades out.
    func bottomBar(@ViewBuilder _ action: () -> some View) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            action().padding(.horizontal, Space.xl).padding(.top, Space.xl).padding(.bottom, Space.m)
                .frame(maxWidth: .infinity)
                .background {
                    LinearGradient(
                        stops: [
                            .init(color: Palette.bg.opacity(0), location: 0), .init(color: Palette.bg, location: 0.3),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    .ignoresSafeArea()
                }
        }
    }

    /// A text field's padding, height and fill.
    func field() -> some View {
        padding(Space.m).frame(minHeight: Target.standard)
            .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.m)).foregroundStyle(Palette.text)
    }
}

/// Small spaced words above a title: "today", "adjust plan".
struct Eyebrow: View {
    let text: String
    var tint = Palette.accent

    var body: some View {
        Text(text).font(.crux(.caption, .demi)).tracking(1.2).textCase(.lowercase).foregroundStyle(tint)
            // Its "t" starts a hair left of the text, and list rows clip there.
            .padding(.leading, 2)
    }
}

/// A short fact, tinted: "55 min".
struct Pill: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text).font(.crux(.footnote, .demi)).foregroundStyle(tint)
            .padding(.horizontal, Space.m).padding(.vertical, Space.xs)
            .background(tint.opacity(Palette.wash), in: Capsule())
    }
}

/// A question or note on Today: a tinted icon, its text, then its answers, side by side or stacked when they don't fit.
struct QuestionCard<Buttons: View>: View {
    let text: String
    let icon: String
    let tint: Color
    @ViewBuilder let answers: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Label {
                Text(text)
            } icon: {
                Image(systemName: icon).foregroundStyle(tint)
            }
            Answers { answers }
        }
        .panel()
    }
}

/// Answers side by side, stacked when they don't fit.
struct Answers<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s) { content }
            VStack(alignment: .leading, spacing: Space.s) { content }
        }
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
