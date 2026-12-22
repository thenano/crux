import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

@MainActor
struct AgendaKeeperTests {
    let base = TodayModelTests()
    let notifier = FakeNotifier()
    let calendars = FakeCalendars()

    func model(_ setup: Setup) async -> TodayModel {
        let m = TodayModel(
            setup: setup, programs: [TodayModelTests.program], store: base.store, logs: base.logs, usage: base.usage,
            now: { [monday = base.monday] in monday }, calendar: TodayModelTests.calendar)
        m.keeper = AgendaKeeper(
            notifier: notifier, calendars: calendars, calendar: TodayModelTests.calendar,
            now: { [monday = base.monday] in monday })
        await m.refresh()
        return m
    }

    @Test func remindersFollowThePlanAndTheSwitches() async throws {
        let m = await model(base.atGym())
        let keeper = try #require(m.keeper)
        #expect(keeper.slots.count == 4 && keeper.slots[0].place == "Gym")
        #expect(await notifier.pending.contains { $0.kind == .session })
        #expect(await calendars.events.isEmpty)
        await m.toggle(alert: \.sessions)
        let reminded = await notifier.pending.contains { $0.kind == .session }
        #expect(!m.setup.alerts.sessions && !reminded)
        #expect(await base.usage.events.contains(.alertToggled))
    }

    @Test func theCalendarIsKeptOnceAllowedAndOffersFreeStarts() async throws {
        await calendars.set(allow: false)
        let m = await model(base.atGym())
        await m.addCalendar()
        let denied = await base.usage.events.contains(.calendarDenied)
        #expect(!m.setup.alerts.calendar && denied)
        await calendars.set(allow: true)
        let keeper = try #require(m.keeper)
        let first = keeper.slots[0]
        await calendars.set(busy: [Busy(DateInterval(start: first.start, duration: 3_600), title: "Dinner")])
        await m.addCalendar()
        let count = await calendars.events.count
        #expect(m.setup.alerts.calendar && count == 4)
        #expect(keeper.clash(first)?.title == "Dinner")
        let free = try #require(keeper.free(for: first))
        let view = CalendarView(model: m, keeper: keeper, close: {})
        #expect(ImageRenderer(content: view.footer).cgImage != nil)
        #expect(ImageRenderer(content: view.frame(width: 390, height: 1200)).cgImage != nil)
        view.move(first, to: free)()
        await wait { await !calendars.events.contains { $0.start == free } }
        let saved = await calendars.events.contains { $0.start == free }
        #expect(keeper.slots[0].start == free && saved)
        view.keep(keeper.slots[1])()
        #expect(m.kept.contains(keeper.slots[1].id))
        await calendars.set(busy: [Busy(DateInterval(start: .distantPast, end: .distantFuture), title: "Away")])
        await m.refresh()
        #expect(keeper.free(for: keeper.slots[2]) == nil)
        #expect(ImageRenderer(content: view.frame(width: 390, height: 1200)).cgImage != nil)
        view.remove()
        await wait { await !calendars.removed }
        #expect(!m.setup.alerts.calendar)
        #expect(keeper.busy.isEmpty)
        #expect(ImageRenderer(content: view.footer).cgImage != nil)
        view.add()
        await wait { !m.setup.alerts.calendar }
        #expect(
            CalendarView.when(Slot(id: UUID(), start: .now, end: .now, allDay: true, place: "")).hasSuffix("all day"))
    }

    @Test func settingsHoldTheSwitches() async {
        var tracked = base.atGym()
        tracked.profile.cycle = Cycle(hormonal: false)
        let m = await model(tracked)
        let settings = DataSettings(
            setups: base.store, logs: base.logs, programs: FakePrograms(), usage: base.usage, keys: FakeKeys(),
            erased: {})
        #expect(
            ImageRenderer(content: SettingsView(settings: settings, today: m).frame(width: 390, height: 1400)).cgImage
                != nil)
        let view = AlertsView(model: m)
        view.flip(\.recap)(false)
        await wait { m.setup.alerts.recap }
        view.calendar(true)
        await wait { !m.setup.alerts.calendar }
        view.calendar(false)
        await wait { m.setup.alerts.calendar }
    }

    @Test func noKeeperNoCalendar() async {
        let m = await base.model(base.atGym())
        await m.addCalendar()
        #expect(!m.setup.alerts.calendar)
    }
}
