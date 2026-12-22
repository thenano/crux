import Foundation
import Testing

@testable import Domain

struct AgendaTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    /// Monday 5 Jan 1970.
    let monday = Date(timeIntervalSince1970: 4 * 86_400)
    let gym = Location(id: UUID(), name: "Gym", equipment: ["hangboard"])
    let crag = Location(id: UUID(), name: Location.crag, equipment: [])

    var agenda: Agenda { Agenda(calendar: calendar, locale: Locale(identifier: "en_GB")) }

    func at(_ day: Int, _ hour: Double) -> Date { monday.addingTimeInterval(Double(day) * 86_400 + hour * 3_600) }

    func setup() -> Setup {
        var s = Setup(
            profile: Profile(
                ageBand: .adult, experience: .intermediate, days: [.monday, .wednesday, .saturday],
                minutesPerSession: 90, locations: [gym, crag]),
            goals: [], locationID: gym.id, start: monday)
        s.places[.saturday] = crag.id
        s.profile.starts = [.wednesday: 7 * 60]
        return s
    }

    func plan(weeks: Int = 3) -> Plan {
        let week = Week(sessions: [.monday, .wednesday, .saturday].map { Session(id: UUID(), day: $0, items: []) })
        return Plan(start: monday, blocks: [Block(name: "b", type: .base, weeks: Array(repeating: week, count: weeks))])
            .keyed()
    }

    @Test func slotsCoverTheNextTwoWeeksAtEachDaysStart() {
        var s = setup()
        let p = plan()
        let done = p.weeks[0].sessions[0].id
        s.sessionStarts[p.weeks[0].sessions[1].id] = 19 * 60
        let slots = agenda.slots(p, setup: s, done: [done], length: { _ in 75 }, from: at(0, 12))
        #expect(slots.count == 5)
        #expect(slots[0].start == at(2, 19) && slots[0].end == at(2, 20.25) && slots[0].place == "Gym")
        #expect(slots[1].allDay && slots[1].start == at(5, 18) && slots[1].end == slots[1].start)
        #expect(slots[2].start == at(7, 18) && slots[3].start == at(9, 7))
        var away = s
        away.profile.locations = []
        let later = agenda.slots(p, setup: away, done: [], length: { _ in 60 }, from: at(14, 0))
        #expect(later.map(\.place) == ["", "", ""])
    }

    @Test func aClashOffersTheNearestFreeStartThatDay() {
        let slot = Slot(id: UUID(), start: at(2, 18), end: at(2, 19.5), allDay: false, place: "Gym")
        let dinner = Busy(DateInterval(start: at(2, 19), end: at(2, 21)), title: "Dinner")
        let early = Busy(DateInterval(start: at(2, 16), end: at(2, 17)), title: "Work")
        #expect(agenda.clash(slot, busy: [early, dinner]) == dinner)
        #expect(agenda.free(for: slot, busy: [early, dinner]) == at(2, 17.5))
        let allDay = Slot(id: UUID(), start: at(5, 18), end: at(5, 18), allDay: true, place: "Crag")
        #expect(agenda.clash(allDay, busy: [Busy(DateInterval(start: at(5, 0), end: at(6, 0)), title: "x")]) == nil)
        let full = Busy(DateInterval(start: at(2, 0), end: at(3, 0)), title: "Away")
        #expect(agenda.free(for: slot, busy: [full]) == nil)
    }

    @Test func remindersAreGenericAndStayInTheWindow() {
        let slots = [
            Slot(id: UUID(), start: at(0, 18), end: at(0, 19.5), allDay: false, place: "Gym"),
            Slot(id: UUID(), start: at(5, 18), end: at(5, 18), allDay: true, place: "Crag"),
        ]
        let all = agenda.reminders(slots, alerts: Alerts(), followUp: at(2, 3), now: at(0, 12))
        #expect(all.map(\.kind) == [.session, .followUp, .session, .recap, .recap])
        #expect(all[0].at == at(0, 17) && all[0].title == "Training at 18:00" && all[0].body == "1 h 30 at Gym")
        #expect(all[1].at == at(2, 9) && all[1].id == "followUp-\(Int(at(2, 9).timeIntervalSinceReferenceDate))")
        #expect(all[2].title == "Crag day" && all[2].body == "Crag")
        #expect(all[3].at == at(6, 19) && all[4].at == at(13, 19))
        #expect(
            agenda.reminders(slots, alerts: Alerts(), followUp: nil, now: at(0, 18)).map(\.kind) == [
                .session, .recap, .recap,
            ])
        var none = Alerts()
        none.sessions = false
        none.followUps = false
        none.recap = false
        #expect(agenda.reminders(slots, alerts: none, followUp: at(1, 12), now: at(0, 12)).isEmpty)
        #expect(agenda.waking(at(1, 12)) == at(1, 12) && agenda.waking(at(1, 22)) == at(2, 9))
        #expect(Agenda(calendar: calendar).time(at(0, 18)).isEmpty == false)
    }

    @Test func aDuePeriodRemindsPastTheWindowWithoutNamingIt() throws {
        let cycle = Cycle(hormonal: false, periods: [.init(start: at(0, 8))])
        let all = agenda.reminders([], alerts: Alerts(), followUp: nil, cycle: cycle, now: at(0, 12))
        let period = all.filter { $0.kind == .period }
        #expect(period.map(\.at) == [at(28, 9), at(29, 9), at(31, 9), at(35, 9)])
        #expect(period.allSatisfy { $0.title == "Did it come?" && $0.body == "Tap to log it." })
        // Saved before the switch existed: on. Off: none.
        let old = #"{"sessions":false,"followUps":false,"recap":false,"calendar":false}"#
        var alerts = try JSONDecoder().decode(Alerts.self, from: Data(old.utf8))
        #expect(agenda.reminders([], alerts: alerts, followUp: nil, cycle: cycle, now: at(29, 12)).count == 2)
        alerts.period = false
        #expect(agenda.reminders([], alerts: alerts, followUp: nil, cycle: cycle, now: at(0, 12)).isEmpty)
    }

    @Test func theCalendarChangesOnlyWhatMoved() {
        let kept = Slot(id: UUID(), start: at(0, 18), end: at(0, 19), allDay: false, place: "Gym")
        var moved = Slot(id: UUID(), start: at(1, 18), end: at(1, 19), allDay: false, place: "Gym")
        let gone = Slot(id: UUID(), start: at(2, 18), end: at(2, 19), allDay: false, place: "Gym")
        let have = [kept, moved, gone]
        moved.start = at(1, 19)
        let new = Slot(id: UUID(), start: at(3, 18), end: at(3, 19), allDay: false, place: "Gym")
        let changes = Agenda.changes([kept, moved, new], have: have)
        #expect(changes.save == [moved, new] && changes.delete == [gone.id])
        #expect(agenda.window(from: at(0, 12)) == DateInterval(start: at(0, 0), end: at(14, 0)))
    }

    @Test func anAllDayEntryIsNotRewrittenForReadingBackAtMidnight() {
        let id = UUID()
        let want = Slot(id: id, start: at(5, 18), end: at(5, 18), allDay: true, place: "Crag")
        let back = Slot(id: id, start: at(5, 0), end: at(6, 0), allDay: true, place: "Crag")
        #expect(Agenda.changes([want], have: [back]).save.isEmpty)
        let moved = Slot(id: id, start: at(5, 0), end: at(6, 0), allDay: true, place: "Fontainebleau")
        #expect(Agenda.changes([want], have: [moved]).save == [want])
    }

    @Test func aPlanKeepsItsDaysInAnotherTimeZone() {
        let p = plan()
        var west = calendar
        west.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        var east = calendar
        east.timeZone = TimeZone(identifier: "Pacific/Auckland")!
        for zone in [west, east] {
            let monday = p.date(week: 1, day: .monday, calendar: zone)
            #expect(Weekday(monday, calendar: zone) == .monday)
            #expect(zone.component(.day, from: monday) == 12)
            #expect(p.position(at: monday, calendar: zone)?.index == 1)
        }
        let midweek = Plan.firstDay(at(2, 9), calendar: calendar)
        #expect(midweek == at(2, 0))
    }

    @Test func alertsDecodeFromOlderSetups() throws {
        var s = setup()
        s.alerts.calendar = true
        #expect(try Fixture.roundTrip(s).alerts.calendar)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
        json["alerts"] = nil
        json["sessionStarts"] = nil
        let old = try JSONDecoder().decode(Setup.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.alerts == Alerts() && old.sessionStarts.isEmpty && !old.alerts.calendar)
    }
}
