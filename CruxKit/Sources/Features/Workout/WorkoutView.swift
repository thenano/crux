import Domain
import SwiftUI

/// The workout screen (design 3a/3b): current step, one big control, nothing to tap mid-set.
public struct WorkoutView: View {
    let runner: WorkoutRunner

    public init(runner: WorkoutRunner) {
        self.runner = runner
    }

    public var body: some View {
        TimelineView(.animation) { context in
            content(runner.screen(at: context.date))
        }
        .padding(Space.xl)
        .background(Palette.bg)
        .sensoryFeedback(.impact, trigger: runner.workout.index)
        .task(runner.run)
    }

    func content(_ screen: WorkoutScreen) -> some View {
        VStack(spacing: Space.l) {
            Text(screen.eyebrow.uppercased())
                .font(.caption.weight(.semibold)).tracking(1.2)
                .foregroundStyle(Self.tint(screen))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(screen.title).font(.title2.bold()).foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Dial(screen: screen, tint: Self.tint(screen))
            if screen.side != .both {
                Text(WorkoutRunner.hand(screen.side))
                    .font(.headline).foregroundStyle(Palette.text)
                    .padding(.horizontal, Space.l).padding(.vertical, Space.s)
                    .background(Palette.surface2, in: Capsule())
            }
            if let next = screen.next {
                Card(label: next.label, value: next.name)
            }
            if let bar = screen.recovery {
                RecoveryView(bar: bar)
            }
            Spacer(minLength: 0)
            Controls(primary: screen.primary, finished: screen.phase == .finished, runner: runner)
        }
    }

    static func tint(_ screen: WorkoutScreen) -> Color {
        screen.resting || screen.phase == .filler ? Palette.rest : Palette.accent
    }
}

/// Ring with the current hold, pause or rest; label and big number centred inside.
struct Dial: View {
    let screen: WorkoutScreen
    let tint: Color

    var body: some View {
        ZStack {
            Circle().stroke(Palette.surface2, lineWidth: 14)
            Circle().trim(from: 0, to: screen.progress)
                .stroke(tint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: Space.xs) {
                Text(screen.label.uppercased()).font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(tint)
                Text(screen.big).font(.system(size: 64, weight: .bold).monospacedDigit())
                    .foregroundStyle(Palette.text).contentTransition(.numericText())
                Text(screen.detail).font(.subheadline).foregroundStyle(Palette.muted)
            }
        }
        .frame(width: 220, height: 220)
        .accessibilityElement(children: .combine)
    }
}

struct Card: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(label.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(Palette.muted)
            Text(value).font(.headline).foregroundStyle(Palette.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.m)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
    }
}

struct RecoveryView: View {
    let bar: RecoveryBar

    var body: some View {
        VStack(spacing: Space.s) {
            HStack {
                Text(bar.label).foregroundStyle(Palette.muted)
                Spacer()
                Text(bar.left).font(.body.monospaced().bold()).foregroundStyle(Palette.text)
            }
            ProgressView(value: bar.fraction).tint(Palette.rest)
        }
        .padding(Space.m)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
        .accessibilityElement(children: .combine)
    }
}

struct Controls: View {
    let primary: WorkoutScreen.Primary
    let finished: Bool
    let runner: WorkoutRunner

    var body: some View {
        HStack(spacing: Space.xl) {
            ControlButton(symbol: "backward.fill", label: "Back", size: Target.workout, action: runner.back)
            ControlButton(
                symbol: Self.symbol(primary), label: Self.label(primary), size: Target.workout * 1.4,
                prominent: true, action: runner.primary)
            ControlButton(symbol: "forward.fill", label: "Skip", size: Target.workout, action: runner.skip)
        }
        .disabled(finished)
    }

    static func symbol(_ p: WorkoutScreen.Primary) -> String {
        switch p {
        case .pause: "pause.fill"
        case .resume: "play.fill"
        case .done: "checkmark"
        case .skip: "forward.end.fill"
        }
    }

    static func label(_ p: WorkoutScreen.Primary) -> String {
        switch p {
        case .pause: "Pause"
        case .resume: "Resume"
        case .done: "Done"
        case .skip: "Skip rest"
        }
    }
}

struct ControlButton: View {
    let symbol: String
    let label: String
    let size: CGFloat
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title2.weight(.bold))
                .frame(width: size, height: size)
                .foregroundStyle(prominent ? Palette.bg : Palette.text)
                .background(prominent ? Palette.accent : Palette.surface2, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
