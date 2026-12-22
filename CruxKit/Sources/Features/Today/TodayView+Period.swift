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

    /// "Period started" until tapped, asking once it's due; then its day, heavy or not, and undo.
    @ViewBuilder var periodRow: some View {
        if let period = model.period {
            VStack(alignment: .leading, spacing: Space.s) {
                DatePicker(
                    selection: Binding(get: { period.start }, set: move), in: model.periodRange,
                    displayedComponents: .date
                ) {
                    Label("Period started", systemImage: "drop.fill").foregroundStyle(Palette.cycle)
                }
                .tint(Palette.cycle).target()
                HStack(spacing: Space.s) {
                    Toggle("Heavy", isOn: Binding(get: { period.heavy }, set: heavy)).toggleStyle(.button)
                        .buttonStyle(.bordered)
                        .tint(Palette.cycle).frame(minHeight: Target.standard)
                    Spacer(minLength: 0)
                    Button(action: undoPeriod) { Text("Undo").target().contentShape(Rectangle()) }
                        .foregroundStyle(Palette.muted)
                }
            }
            .padding(Space.l)
            .surface()
        } else if model.periodDue {
            card("Did your period come?", icon: "drop") {
                Button("Yes", action: periodStarted).buttonStyle(FillStyle(fill: Palette.cycle, text: Palette.bg))
                Button("Not yet", action: periodNotYet).buttonStyle(.secondary)
            }
        } else {
            Button(action: periodStarted) {
                VStack(spacing: Space.xs) {
                    Label("Period started", systemImage: "drop")
                    if let dates = model.periodDates { note(Self.text(dates)).font(.footnote) }
                }
                .padding(.vertical, Space.s)
                .frame(maxWidth: .infinity, minHeight: Target.standard)
                .contentShape(Rectangle())
            }
            .foregroundStyle(Palette.cycle)
            .overlay(RoundedRectangle(cornerRadius: Radius.m).stroke(Palette.line))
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
                Text(Self.text(choice, weak)).font(.subheadline).foregroundStyle(Palette.muted)
                Spacer(minLength: 0)
                Button(action: stopCycleChoice) { Text("Stop").target().contentShape(Rectangle()) }
                    .foregroundStyle(Palette.muted)
            }
        }
        if let strong = model.strongStretch {
            Text("You usually feel strong in \(strong.text).").font(.subheadline).foregroundStyle(Palette.muted)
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
