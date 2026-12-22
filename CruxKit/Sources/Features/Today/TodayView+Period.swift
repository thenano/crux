import Domain
import SwiftUI

/// Period tracking on Today, training day or not.
extension TodayView {
    @ViewBuilder var cycle: some View {
        if model.tracksCycle {
            periodRow
            cycleNotes
        }
    }

    func flipHeavy() { heavy(model.period?.heavy == false) }

    /// "Period started" until tapped, asking once it's due; then its day, heavy or not, and undo.
    @ViewBuilder var periodRow: some View {
        if let period = model.period {
            VStack(alignment: .leading, spacing: Space.s) {
                DatePicker(
                    selection: Binding(get: { period.start }, set: move), in: model.periodRange,
                    displayedComponents: .date
                ) {
                    Label("Period started", systemImage: "drop.fill").font(.crux(.body, .demi)).textCase(.lowercase)
                        .foregroundStyle(Palette.cycle)
                }
                .tint(Palette.cycle).target()
                HStack(spacing: Space.s) {
                    Button("Heavy", action: flipHeavy)
                        .buttonStyle(PillStyle.choice(period.heavy, tint: Palette.cycle))
                        .accessibilityAddTraits(period.heavy ? .isSelected : [])
                    Spacer(minLength: 0)
                    Button("Undo", action: undoPeriod).buttonStyle(.plainPill)
                }
            }
            .panel()
        } else if model.periodDue {
            QuestionCard(text: "Did your period come?", icon: "drop", tint: Palette.cycle) {
                Button("Yes", action: periodStarted).buttonStyle(.pill(Palette.cycle))
                Button("Not yet", action: periodNotYet).buttonStyle(.plainPill)
            }
        } else {
            Button(action: periodStarted) {
                HStack(spacing: Space.m) {
                    Image(systemName: "drop").foregroundStyle(Palette.cycle)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Period started").font(.crux(.body, .demi)).textCase(.lowercase)
                        if let dates = model.periodDates { note(Self.text(dates)).font(.crux(.footnote)) }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "plus").foregroundStyle(Palette.cycle)
                }
                .panel().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// "Last 5 Dec · next around 2 Jan".
    static func text(_ dates: (last: Date, next: Date?)) -> String {
        func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }
        return "Last \(day(dates.last))" + (dates.next.map { " · next around \(day($0))" } ?? "")
    }

    func move(to start: Date) { Task { await model.movePeriod(to: start) } }
    func periodNotYet() { Task { await model.periodNotYet() } }
    func periodStarted() { Task { await model.periodStarted() } }
    func undoPeriod() { Task { await model.undoPeriod() } }
    func answerFlags() { Task { await model.answerCycleFlags() } }
    func stopCycleChoice() { Task { await model.stopCycleChoice() } }
    func choose(_ choice: Cycle.Choice?) -> () -> Void { { Task { await model.choose(choice) } } }

    /// What her cycle pattern changes, and her strong stretch, shown under the period row.
    @ViewBuilder var cycleNotes: some View {
        if let cycle = model.setup.profile.cycle, let choice = cycle.choice, let weak = cycle.weak {
            HStack(spacing: Space.s) {
                Text(Self.text(choice, weak)).font(.crux(.subheadline)).foregroundStyle(Palette.muted)
                Spacer(minLength: 0)
                Button("Stop", action: stopCycleChoice).buttonStyle(.plainPill)
            }
        }
        if let strong = model.strongStretch {
            Text("You usually feel strong in \(strong.text).").font(.crux(.subheadline)).foregroundStyle(Palette.muted)
        }
    }

    static func text(_ choice: Cycle.Choice, _ weak: Stretch) -> String {
        switch choice {
        case .deload: "Deloads move to \(weak.text)."
        case .ease: "Lighter in \(weak.text)."
        }
    }

    func heavy(_ heavy: Bool) {
        Task { await model.period(heavy: heavy) }
    }
}
