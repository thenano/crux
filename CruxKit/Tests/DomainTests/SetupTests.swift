import Foundation
import Testing

@testable import Domain

struct SetupTests {
    let home = Location(id: UUID(), name: "Home", equipment: ["hangboard"])
    let gym = Location(id: UUID(), name: "Gym", equipment: ["hangboard", "weight-belt", "campus-board"])

    func setup(_ locationID: Location.ID?) -> Setup {
        Setup(
            profile: Profile(
                ageBand: .adult, experience: .intermediate, grades: [], days: [.monday, .thursday],
                minutesPerSession: 60, locations: [home, gym]),
            goals: [], locationID: locationID, start: Date(timeIntervalSince1970: 0))
    }

    @Test func lackingAnItemTakesItFromTheCurrentPlaceOnly() {
        var s = setup(gym.id)
        s.lacks("campus-board")
        #expect(s.location?.equipment == ["hangboard", "weight-belt"])
        #expect(s.profile.locations[0].equipment == ["hangboard"])
        var none = setup(nil)
        none.profile.locations = []
        none.lacks("hangboard")
        #expect(none.profile.locations.isEmpty)
    }

    @Test func locationIsStickyAndFallsBackToTheFirst() {
        #expect(setup(gym.id).location == gym)
        #expect(setup(nil).location == home)
        var s = setup(nil)
        s.use(gym.id)
        #expect(s.location == gym)
    }

    @Test func aSessionTrainsAtItsOwnPlaceThenItsDaysThenTheMain() {
        var s = setup(gym.id)
        let tue = Session(id: UUID(), day: .tuesday, items: [])
        #expect(s.location(for: tue) == gym)
        s.places[.tuesday] = home.id
        #expect(s.location(for: tue) == home)
        s.sessionPlaces[tue.id] = gym.id
        #expect(s.location(for: tue) == gym)
        s.places[.tuesday] = UUID()
        s.sessionPlaces = [:]
        #expect(s.location(for: tue) == gym)
    }

    @Test func aPlaceEditMovesTheDayOrReturnsItToTheMainPlace() {
        var s = setup(gym.id)
        s.apply(.place(.monday, "Home"))
        #expect(s.places == [.monday: home.id])
        s.apply(.place(.monday, "Gym"))
        s.apply(.place(.thursday, "Barn"))
        #expect(s.places.isEmpty)
    }

    @Test func cragDaysAreTrainingDaysAtACrag() {
        var s = setup(gym.id)
        #expect(s.cragDays.isEmpty)
        s.profile.days = [.monday, .saturday, .sunday]
        s.weekendsAtTheCrag(makeID: UUID.init)
        #expect(s.cragDays == [.saturday, .sunday])
    }

    @Test func weekendsGoToTheCrag() {
        var s = setup(gym.id)
        s.weekendsAtTheCrag { UUID() }
        #expect(s.places.isEmpty && s.profile.locations.count == 2)
        s.profile.days = [.monday, .saturday, .sunday]
        let id = UUID()
        s.weekendsAtTheCrag { id }
        #expect(s.profile.locations.last?.isCrag == true && s.profile.locations.last?.id == id)
        #expect(s.places == [.saturday: id, .sunday: id] && !gym.isCrag)
        s.weekendsAtTheCrag { UUID() }
        #expect(s.profile.locations.count == 3 && s.places[.sunday] == id)
    }

    @Test func painPastTheOKLineAsksOncePerRegionUntilChecked() {
        var s = setup(home.id)
        let hang = Exercise(id: "hang", name: "Hang", regions: [.fingers, .elbows], demand: .strength, mode: .timed)
        let day = s.start.addingTimeInterval(86_400)
        func log(_ pain: Int, at date: Date) -> SessionLog {
            SessionLog(
                id: UUID(), sessionID: UUID(), date: date,
                sets: [SetLog(exerciseID: "hang", load: .bodyweight, dose: .reps(1), pain: Pain(pain))])
        }
        let ex = ["hang": hang]
        #expect(s.newPains(in: [log(3, at: day)], exercises: ex).isEmpty)
        #expect(s.newPains(in: [log(4, at: day)], exercises: ex) == [.fingers, .elbows])
        #expect(s.newPains(in: [log(4, at: day)], exercises: [:]).isEmpty)
        s.painChecked[.fingers] = day
        s.conditions = [Condition(id: UUID(), region: .elbows, side: .left, pain: Pain(4))]
        #expect(s.newPains(in: [log(4, at: day)], exercises: ex).isEmpty)
        #expect(s.newPains(in: [log(5, at: day.addingTimeInterval(60))], exercises: ex) == [.fingers])
    }

    @Test func swapsRoundTripAndOlderSetupsDecodeWithoutThem() throws {
        var s = setup(home.id)
        s.swaps = ["pull-up": "inverted-row"]
        s.removed = ["dead-bug"]
        s.order = [.climbing, .strength]
        s.fits = [UUID(): .trim]
        s.peak = s.start.addingTimeInterval(12 * 7 * 86_400 + 3_600)
        s.places = [.saturday: home.id]
        s.sessionPlaces = [UUID(): gym.id]
        s.painChecked = [.elbows: s.start]
        #expect(s.weeks == 13)
        let data = try JSONEncoder().encode(s)
        #expect(try JSONDecoder().decode(Setup.self, from: data) == s)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["swaps"] = nil
        json["removed"] = nil
        json["order"] = nil
        json["fits"] = nil
        json["peak"] = nil
        json["places"] = nil
        json["sessionPlaces"] = nil
        json["conditions"] = nil
        json["painChecked"] = nil
        var old = try JSONDecoder().decode(Setup.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.swaps.isEmpty && old.removed.isEmpty && old.locationID == home.id)
        #expect(old.order == [.strength, .climbing] && old.fits.isEmpty && old.peak == nil && old.weeks == nil)
        #expect(old.places.isEmpty && old.sessionPlaces.isEmpty && old.conditions.isEmpty)
        #expect(old.painChecked.isEmpty)
        old.peak = old.start
        #expect(old.weeks == 4)
        old.peak = old.start.addingTimeInterval(400 * 86_400)
        #expect(old.weeks == 52)
    }

    @Test func researchIsAskedWithoutHealthDataAndAdoptedIntoTheGoal() {
        let goal = Goal(id: UUID(), text: "surf pop-up", role: .primary)
        var s = setup(home.id)
        s.goals = [goal]
        let request = s.researchRequest(for: goal)
        #expect(request.goal == "surf pop-up" && request.conditions.isEmpty && request.experience == .intermediate)
        #expect(request.equipment == ["hangboard", "weight-belt", "campus-board"])
        let rehab = Program(
            id: UUID(), goal: "Knee", exercises: [], phases: [], claims: [], sources: [])
        s.adopt(rehab, for: goal.id)
        s.adopt(rehab, for: UUID())
        #expect(s.goals.map(\.programID) == [rehab.id] && s.goals[0].role == .primary)
    }

    @Test func injuredRegionsComeFromRehabGoalsOnly() {
        let rehab = Exercise(
            id: "r", name: "Pulley isometric", regions: [.fingers], demand: .rehab, mode: .timed,
            variants: [Variant(equipment: [], load: .bodyweight)])
        let pull = Exercise(
            id: "p", name: "Pull-up", regions: [.pull], demand: .strength, mode: .reps,
            variants: [Variant(equipment: [], load: .bodyweight)])
        let a2 = Program(id: UUID(), goal: "A2", exercises: [rehab, pull], phases: [], claims: [], sources: [])
        let other = Program(id: UUID(), goal: "B", exercises: [rehab], phases: [], claims: [], sources: [])
        var s = setup(nil)
        s.goals = [
            Goal(id: UUID(), text: "A2", role: .rehab, programID: a2.id),
            Goal(id: UUID(), text: "B", role: .primary, programID: other.id),
        ]
        #expect(s.injuredRegions(in: [a2, other]) == [.fingers])
    }

    @Test func aFlaringChronicConditionRunsItsCareAsRehab() throws {
        let knee = Exercise(
            id: "k", name: "Knee extension", regions: [.legs], demand: .rehab, mode: .reps,
            variants: [Variant(equipment: [], load: .bodyweight)])
        let pull = Exercise(
            id: "p", name: "Pull-up", regions: [.pull], demand: .strength, mode: .reps,
            variants: [Variant(equipment: [], load: .bodyweight)])
        let care = Program(id: UUID(), goal: "Knee OA", exercises: [knee], phases: [], claims: [], sources: [])
        var s = setup(nil)
        let goal = Goal(id: UUID(), text: "Knee OA", role: .maintenance, programID: care.id)
        let other = Goal(id: UUID(), text: "Back", role: .maintenance)
        s.goals = [goal, other]
        let start = Date(timeIntervalSince1970: 100)
        s.conditions = [
            Condition(
                id: UUID(), region: .legs, side: .both, pain: Pain(0), goalID: goal.id, chronic: true, since: start)
        ]
        #expect(s.planned == s.goals && !s.limited && s.injuredRegions(in: [care]).isEmpty)
        #expect(s.ailments.map(\.impact) == [.chronic, .improve] && s.ailments[0].region == .legs)

        let exercises = ["k": knee, "p": pull]
        func log(_ id: Exercise.ID, pain: Int?, at t: Double) -> SessionLog {
            SessionLog(
                id: UUID(), sessionID: UUID(), date: Date(timeIntervalSince1970: t),
                sets: [SetLog(exerciseID: id, load: .bodyweight, dose: .reps(5), pain: pain.map(Pain.init))])
        }
        #expect(
            s.flareUps(
                in: [
                    log("k", pain: 4, at: 50), log("p", pain: 4, at: 200), log("k", pain: nil, at: 200),
                    log("k", pain: 0, at: 200), log("x", pain: 4, at: 200),
                ], exercises: exercises
            ).isEmpty)
        #expect(s.flareUps(in: [log("k", pain: 2, at: 200)], exercises: exercises) == s.conditions)

        s.answer(s.conditions[0].id, flaring: true, now: Date(timeIntervalSince1970: 300))
        s.answer(UUID(), flaring: false, now: .now)
        #expect(s.conditions[0].flaring && s.conditions[0].since == Date(timeIntervalSince1970: 300))
        #expect(s.planned.map(\.role) == [.rehab, .maintenance] && s.limited)
        #expect(s.injuredRegions(in: [care]) == [.legs])
        #expect(s.flareUps(in: [log("k", pain: 2, at: 400)], exercises: exercises).isEmpty)

        let back = try JSONDecoder().decode(Setup.self, from: JSONEncoder().encode(s))
        #expect(back.conditions == s.conditions)
    }

    @Test func anActiveConditionAloneLimitsItsRegion() {
        var s = setup(nil)
        s.conditions = [Condition(id: UUID(), region: .shoulders, side: .left, pain: Pain(3))]
        #expect(s.limited && s.injuredRegions(in: []) == [.shoulders])
        s.goals = [Goal(id: UUID(), text: "Elbow", role: .rehab)]
        #expect(s.ailments.map(\.impact) == [.limits] && s.ailments[0].region == nil)
    }

    @Test func nextSessionIsTodayOrTheNextPlannedDay() {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let monday = Date(timeIntervalSince1970: 4 * 86_400)  // 1970-01-05
        let s = { (day: Weekday) in Session(id: UUID(), day: day, items: []) }
        let w1 = [s(.monday), s(.thursday)]
        let w2 = [s(.tuesday)]
        let plan = Plan(
            start: monday, blocks: [Block(name: "A", type: .base, weeks: [Week(sessions: w1), Week(sessions: w2)])])
        let day = { (n: Double) in monday.addingTimeInterval(n * 86_400 + 3_600) }
        #expect(plan.next(from: day(0), calendar: calendar)?.session == w1[0])
        #expect(plan.next(from: day(1), calendar: calendar)?.session == w1[1])
        #expect(plan.next(from: day(1), calendar: calendar)?.date == calendar.startOfDay(for: day(3)))
        #expect(plan.next(from: day(4), calendar: calendar)?.session == w2[0])
        #expect(plan.next(from: day(9), calendar: calendar) == nil)
        #expect(plan.next(from: day(-3), calendar: calendar)?.session == w1[0])
    }
}

struct PlanWeekTests {
    @Test func findsTheBlockAndWeekForADate() {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let monday = Date(timeIntervalSince1970: 4 * 86_400)
        let week = Week(sessions: [])
        let plan = Plan(
            start: monday,
            blocks: [
                Block(name: "Base", type: .base, weeks: [week, week]),
                Block(name: "Deload", type: .base, deload: true, weeks: [week]),
            ])
        let at = { (days: Double) in plan.position(at: monday.addingTimeInterval(days * 86_400), calendar: calendar) }
        #expect(at(0) == Plan.Position(block: 0, week: 0, index: 0))
        #expect(at(13) == Plan.Position(block: 0, week: 1, index: 1))
        #expect(at(14) == Plan.Position(block: 1, week: 0, index: 2))
        #expect(at(-5) == Plan.Position(block: 0, week: 0, index: 0))
        #expect(at(21) == nil)
    }

    @Test func sessionIDsComeFromTheirDate() {
        let s = { (day: Weekday) in Session(id: UUID(), day: day, items: []) }
        let start = Date(timeIntervalSinceReferenceDate: 7 * 86_400)
        let plan = Plan(
            start: start,
            blocks: [
                Block(
                    name: "A", type: .base,
                    weeks: [Week(sessions: [s(.monday), s(.friday)]), Week(sessions: [s(.monday)])])
            ])
        let keyed = plan.keyed()
        let again = Plan(start: start, blocks: [Block(name: "B", type: .base, weeks: [Week(sessions: [s(.friday)])])])
            .keyed()
        #expect(keyed.weeks[0].sessions[1].id == again.weeks[0].sessions[0].id)
        #expect(Set(keyed.weeks.flatMap(\.sessions).map(\.id)).count == 3)
        let later = Plan(start: start.addingTimeInterval(7 * 86_400), blocks: plan.blocks).keyed()
        #expect(later.weeks[0].sessions[0].id != keyed.weeks[0].sessions[0].id)
        #expect(later.weeks[0].sessions[0].id == keyed.weeks[1].sessions[0].id)
        #expect(keyed.weeks[0].sessions[0].id == UUID(uuidString: "00000007-0000-0000-0000-000000000000"))
        #expect(keyed.weeks[0].sessions[1].id == UUID(uuidString: "0000000B-0000-0000-0000-000000000000"))
    }

    @Test func plansStartOnTheMondayOfTheirWeek() {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let monday = Date(timeIntervalSince1970: 4 * 86_400)
        #expect(Plan.monday(of: monday.addingTimeInterval(4.5 * 86_400), calendar: calendar) == monday)
        #expect(Plan.monday(of: monday.addingTimeInterval(6.9 * 86_400), calendar: calendar) == monday)
        #expect(Plan.monday(of: monday, calendar: calendar) == monday)
    }
}
