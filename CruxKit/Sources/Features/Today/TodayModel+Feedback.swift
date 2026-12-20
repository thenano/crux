import Domain
import Foundation

/// Plan feedback's preview, and the day edits it leaves on the Plan tab.
extension TodayModel {
    /// The days `edits` touch in the shown week, each change under the day it changes (one it changes nowhere this
    /// week sits under "Rest of the plan"), with minutes before and with the `picked` ones applied.
    public func preview(_ edits: [PlanEdit], picked: Set<Int>) -> [DayChange] {
        let context = adviceContext(health: true)
        let before = days(applying: [])
        let after = days(applying: edits.indices.filter(picked.contains).map { edits[$0] })
        var lines: [Weekday: [DayChange.Line]] = [:]
        var elsewhere: [DayChange.Line] = []
        for (index, edit) in edits.enumerated() {
            let alone = days(applying: [edit])
            let line = DayChange.Line(edit: index, text: FeedbackFlow.describe(edit, in: context))
            let changed = Set(before.keys).union(alone.keys).filter { before[$0] != alone[$0] }
            if changed.isEmpty { elsewhere.append(line) }
            for day in changed { lines[day, default: []].append(line) }
        }
        let shown = lines.keys.sorted().map { day in
            DayChange(
                title: before[day]?.title ?? day.name, before: before[day]?.minutes,
                after: after[day]?.minutes, lines: lines[day]!)
        }
        let rest = DayChange(title: "Rest of the plan", before: nil, after: nil, lines: elsewhere)
        return shown + (elsewhere.isEmpty ? [] : [rest])
    }

    /// A day of the shown week as the plan would run it: its name, exercises and minutes.
    struct Day: Equatable {
        let title: String
        let names: [String]
        let minutes: Int
    }

    /// The shown week's days with `edits` applied, the model left as it was.
    func days(applying edits: [PlanEdit]) -> [Weekday: Day] {
        var changed = setup
        edits.forEach { changed.apply($0) }
        let saved = (setup, plan, library, title, tradeoffs)
        defer { (setup, plan, library, title, tradeoffs) = saved }
        setup = changed
        reschedule()
        guard let index = week?.index, plan.weeks.indices.contains(index) else { return [:] }
        var days: [Weekday: Day] = [:]
        for session in plan.weeks[index].sessions {
            if let shown = shown(session) {
                let crag = setup.location(for: session)?.isCrag == true
                days[session.day] = Day(
                    title: session.day.name + (crag ? " · crag warm-up" : ""), names: shown.rows.map(\.name),
                    minutes: shown.minutes)
            }
        }
        return days
    }

    /// Slots removed or swapped on some days only, by name, to restore from the Plan tab.
    public var dayRemoved: [(edit: DayEdit, name: String)] {
        setup.dayEdits.map { edit in
            let days = edit.scope.days.sorted().map(\.short).joined(separator: ", ")
            let name = Self.name(edit.slot, in: programs)
            return (edit, edit.to.map { "\(name) → \(Self.name($0, in: programs)) · \(days)" } ?? "\(name) · \(days)")
        }
    }

    /// Takes a day edit back.
    public func restore(_ edit: DayEdit) async {
        await commit(.exerciseRestored) { $0.dayEdits.removeAll { $0 == edit } }
    }
}
