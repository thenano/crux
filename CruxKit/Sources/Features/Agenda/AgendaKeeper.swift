import Domain
import Foundation
import Observation

/// Keeps reminders and the Crux calendar in step with the plan: run after every refresh.
@MainActor @Observable
public final class AgendaKeeper {
    let notifier: any Notifier
    let calendars: any CalendarStore
    let agenda: Agenda
    let now: () -> Date
    /// The sessions ahead, as last kept, and the busy times around them (calendar on only).
    public private(set) var slots: [Slot] = []
    public private(set) var busy: [Busy] = []

    public init(notifier: any Notifier, calendars: any CalendarStore, calendar: Calendar, now: @escaping () -> Date) {
        self.notifier = notifier
        self.calendars = calendars
        agenda = Agenda(calendar: calendar)
        self.now = now
    }

    /// One update at a time, in order: two at once could leave a reminder of the older plan behind.
    func update(_ model: TodayModel) async {
        await inTurn { [weak self, weak model] in if let model { await self?.keep(model) } }
    }

    /// Everything was erased: no reminder, no Crux calendar.
    func clear() async {
        await inTurn { [weak self, notifier, calendars] in
            await notifier.replace([])
            await calendars.remove()
            self?.forget()
        }
    }

    var last: Task<Void, Never>?

    func inTurn(_ work: @escaping @MainActor () async -> Void) async {
        let task = Task { [last] in
            await last?.value
            await work()
        }
        last = task
        await task.value
    }

    func forget() {
        slots = []
        busy = []
    }

    func keep(_ model: TodayModel) async {
        let setup = model.setup
        slots = agenda.slots(
            model.plan, setup: setup, done: model.done, length: { setup.profile.minutes(on: $0.day) }, from: now())
        await notifier.replace(
            agenda.reminders(
                slots, alerts: setup.alerts, followUp: model.followUpDue,
                cycle: setup.profile.cycle, now: now()))
        guard setup.alerts.calendar else {
            busy = []
            return
        }
        let window = agenda.window(from: now())
        busy = await calendars.busy(in: window)
        let changes = Agenda.changes(slots, have: await calendars.entries(in: window))
        for slot in changes.save { await calendars.save(slot) }
        for id in changes.delete { await calendars.delete(id) }
    }

    public func clash(_ slot: Slot) -> Busy? { agenda.clash(slot, busy: busy) }
    public func free(for slot: Slot) -> Date? { agenda.free(for: slot, busy: busy) }
}
