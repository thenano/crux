import Domain
import SwiftUI

/// The calendar screen (design 14): the next two weeks at their times; with the Crux calendar on, a clash offers the
/// nearest free start that day, or keeping it.
public struct CalendarView: View {
    let model: TodayModel
    let keeper: AgendaKeeper
    let close: () -> Void

    public init(model: TodayModel, keeper: AgendaKeeper, close: @escaping () -> Void) {
        self.model = model
        self.keeper = keeper
        self.close = close
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    Text("Next two weeks").font(.title.bold()).foregroundStyle(Palette.text)
                    Spacer()
                    Button("Done", action: close).foregroundStyle(Palette.text).target()
                }
                ForEach(keeper.slots, id: \.id, content: row)
                footer
            }
            .padding(Space.xl)
        }
        .background(Palette.bg)
    }

    /// Off: what the calendar does and the add button. On: removing it.
    @ViewBuilder var footer: some View {
        if model.setup.alerts.calendar {
            Button("Remove Crux calendar", action: remove).buttonStyle(.secondary)
        } else {
            Text("Writes to a “Crux” calendar only. Reads your other calendars on this phone to spot clashes.")
                .font(.footnote).foregroundStyle(Palette.muted)
            Button("Add \(keeper.slots.count) to Calendar", action: add).buttonStyle(.primary)
        }
    }

    func row(_ slot: Slot) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text(Self.when(slot)).foregroundStyle(Palette.text)
                Spacer()
                Text(slot.place).foregroundStyle(Palette.muted)
            }
            if let clash = keeper.clash(slot), !model.kept.contains(slot.id) {
                Text("Clashes with “\(clash.title)”").font(.subheadline).foregroundStyle(Palette.alert)
                HStack(spacing: Space.s) {
                    if let free = keeper.free(for: slot) {
                        Button(
                            "Move to \(free.formatted(date: .omitted, time: .shortened))", action: move(slot, to: free)
                        )
                        .buttonStyle(.secondary)
                    }
                    Button("Keep", action: keep(slot)).buttonStyle(.secondary)
                }
            }
        }
        .padding(Space.m)
        .surface()
        .accessibilityElement(children: .contain)
    }

    /// "Mon 18:00–19:30", or "Sat, all day" for a crag day.
    static func when(_ slot: Slot) -> String {
        let day = slot.start.formatted(.dateTime.weekday(.abbreviated))
        return slot.allDay
            ? "\(day), all day"
            : "\(day) \(slot.start.formatted(date: .omitted, time: .shortened))–\(slot.end.formatted(date: .omitted, time: .shortened))"
    }

    var add: () -> Void { { Task { await model.addCalendar() } } }
    var remove: () -> Void { { Task { await model.removeCalendar() } } }
    func move(_ slot: Slot, to start: Date) -> () -> Void { { Task { await model.move(slot, to: start) } } }
    func keep(_ slot: Slot) -> () -> Void { { model.keep(slot) } }
}

/// Settings' reminders and calendar switches.
struct AlertsView: View {
    let model: TodayModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Reminders").font(.headline).foregroundStyle(Palette.text).padding(.top, Space.m)
            toggle("Training days", \.sessions)
            toggle("Follow-up questions", \.followUps)
            toggle("Weekly recap", \.recap)
            if model.tracksCycle { toggle("Period check-in", \.period) }
            Toggle("Crux calendar", isOn: Binding(get: { model.setup.alerts.calendar }, set: calendar))
                .tint(Palette.accent).foregroundStyle(Palette.text).target()
        }
    }

    func toggle(_ title: String, _ alert: WritableKeyPath<Alerts, Bool> & Sendable) -> some View {
        Toggle(title, isOn: Binding(get: { model.setup.alerts[keyPath: alert] }, set: flip(alert)))
            .tint(Palette.accent).foregroundStyle(Palette.text).target()
    }

    func flip(_ alert: WritableKeyPath<Alerts, Bool> & Sendable) -> @Sendable (Bool) -> Void {
        { _ in Task { await model.toggle(alert: alert) } }
    }
    var calendar: @Sendable (Bool) -> Void {
        { on in Task { on ? await model.addCalendar() : await model.removeCalendar() } }
    }
}
