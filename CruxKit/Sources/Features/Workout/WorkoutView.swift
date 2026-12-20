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
            if let session = runner.session, let summary = runner.summary {
                PostSessionView(runner: runner, session: session, summary: summary)
            } else {
                content(runner.screen(at: context.date))
            }
        }
        .padding(Space.xl)
        .background(Palette.bg)
        .sensoryFeedback(.impact, trigger: runner.workout.index)
        .task(runner.run)
        .sensoryFeedback(.impact(weight: .heavy), trigger: runner.cueKey)
        .sheet(item: Bindable(runner).shownHowTo, content: sheet)
    }

    /// Opens the exercise's cues and video when it has any; optional, so it never asks for a tap mid-set.
    @ViewBuilder func title(_ screen: WorkoutScreen) -> some View {
        let text = Text(screen.title).font(.title2.bold()).foregroundStyle(Palette.text)
        if screen.howTo != nil {
            Button(action: runner.openHowTo) {
                HStack(spacing: Space.s) {
                    text.multilineTextAlignment(.leading)
                    Image(systemName: "info.circle").font(.title3).foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, minHeight: Target.workout, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows how to do it")
        } else {
            text.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func sheet(_ howTo: HowTo) -> ExerciseSheet {
        ExerciseSheet(howTo: howTo, opened: runner.record)
    }

    func content(_ screen: WorkoutScreen) -> some View {
        VStack(spacing: Space.l) {
            Eyebrow(text: screen.eyebrow, tint: Self.tint(screen))
                .frame(maxWidth: .infinity, alignment: .leading)
            title(screen)
            Spacer(minLength: Space.l)
            Dial(screen: screen, tint: Self.tint(screen))
            if screen.side != .both {
                Text(WorkoutRunner.side(screen.side))
                    .font(.headline).foregroundStyle(Palette.text)
                    .padding(.horizontal, Space.l).padding(.vertical, Space.s)
                    .background(Palette.surface2, in: Capsule())
            }
            Spacer(minLength: Space.l)
            if let rating = screen.rating {
                RatingView(rating: rating, askingPain: runner.askingPain, runner: runner)
            }
            if let next = screen.next {
                Card(label: next.label, value: next.name)
            }
            if let bar = screen.recovery {
                RecoveryView(bar: bar)
            }
            Controls(primary: screen.primary, finished: screen.phase == .finished, runner: runner)
        }
    }

    static func tint(_ screen: WorkoutScreen) -> Color {
        screen.resting ? Palette.rest : Palette.accent
    }
}

/// Ring with the current hold, pause or rest; label and big number centred inside.
struct Dial: View {
    let screen: WorkoutScreen
    let tint: Color

    var body: some View {
        ZStack {
            Track(shape: Circle().rotation(.degrees(-90)), progress: screen.progress, tint: tint, lineWidth: 14)
            VStack(spacing: Space.xs) {
                Eyebrow(text: screen.label, tint: tint)
                Text(screen.big).font(.system(size: 64, weight: .bold).monospacedDigit())
                    .foregroundStyle(Palette.text).contentTransition(.numericText())
                Text(screen.detail).font(.subheadline).foregroundStyle(Palette.muted)
            }
        }
        .frame(width: 260, height: 260)
        .accessibilityElement(children: .combine)
    }
}

/// Effort (or pain) for the set whose rest is running: one tap, prefilled with what was picked.
struct RatingView: View {
    let rating: SetRating
    let askingPain: Bool
    let runner: WorkoutRunner

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text(askingPain ? "Pain in set \(rating.set)" : "Set \(rating.set) effort")
                    .font(.caption.weight(.semibold)).foregroundStyle(askingPain ? Palette.alert : Palette.muted)
                Spacer()
                Button(action: runner.togglePain) {
                    Image(systemName: askingPain ? "xmark" : "exclamationmark.triangle.fill")
                        .frame(width: Target.standard, height: Target.standard)
                        .foregroundStyle(Palette.alert)
                        .background(Palette.alert.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(askingPain ? "Cancel pain report" : "Report pain")
            }
            if askingPain {
                ChoiceRow(
                    options: ChoiceRow.numbers(1...10), selected: rating.pain?.value, tint: Palette.alert, columns: 5,
                    select: runner.reportPain(level:))
            } else {
                ChoiceRow(
                    options: ChoiceRow.numbers(5...10), selected: rating.rpe.map { Int($0.value) },
                    tint: Palette.accent,
                    columns: 6, select: runner.rate(level:))
            }
            if let load = rating.load {
                Adjuster(
                    title: "Set \(rating.set) load", value: Format.describe(load), size: Target.workout,
                    down: runner.lighter, up: runner.heavier)
            }
        }
        .padding(Space.m)
        .surface()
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
        .surface()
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
            Track(shape: Bar(width: 6), progress: bar.fraction, tint: Palette.rest, lineWidth: 6).frame(height: 6)
        }
        .padding(Space.m)
        .surface()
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

/// After the last step (design 12): how it felt and how much, then save. One primary action.
struct PostSessionView: View {
    let runner: WorkoutRunner
    let session: SessionLog
    let summary: (minutes: Int, sets: Int)

    static let feelings = ["😫", "😐", "🙂", "😄", "🤩"]
    static let amounts = ["Too much", "Right", "Want more"]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Eyebrow(text: "Done · \(summary.minutes) min")
            Text("Nice work. \(summary.sets) sets.").font(.title.bold()).foregroundStyle(Palette.text)
            Text("How was it?").font(.headline).foregroundStyle(Palette.muted)
            ChoiceRow(
                options: Self.feelings.enumerated().map { ($0.offset + 1, $0.element) }, selected: session.enjoyment,
                tint: Palette.accent, columns: 5, select: runner.feel)
            Text("Amount").font(.headline).foregroundStyle(Palette.muted)
            ChoiceRow(
                options: Self.amounts.enumerated().map { ($0.offset, $0.element) },
                selected: session.volume.flatMap { VolumeFeel.allCases.firstIndex(of: $0) }, tint: Palette.accent,
                columns: 3, select: runner.amount(index:))
            Spacer(minLength: 0)
            Button(action: runner.save) {
                Text("Save").font(.headline).frame(maxWidth: .infinity, minHeight: Target.workout)
                    .foregroundStyle(Palette.bg).background(Palette.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}
