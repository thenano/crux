import Foundation
import Testing

@testable import Domain

struct PlannerTests {
    let planner = Planner { Fixture.id }

    /// 1 set of 10 s work + 50 s rest = 60 s.
    func item(_ id: String, sets: Int = 1, dose: Dose = .time(.seconds(10))) -> Prescription {
        Prescription(exerciseID: id, sets: sets, dose: dose, load: .bodyweight, rest: .seconds(50), targetRPE: RPE(7))
    }

    func exercise(
        _ id: String, _ name: String? = nil, regions: Set<Region> = [.core], demand: Demand = .strength
    ) -> Exercise {
        Exercise(id: id, name: name ?? id, regions: regions, demand: demand, mode: .timed)
    }

    func program(_ phases: [ProgramPhase], exercises: [Exercise] = []) -> Program {
        Program(id: UUID(), goal: "g", exercises: exercises, phases: phases, claims: [], sources: [])
    }

    func phase(_ name: String, weeks: Int, sessions: Int = 1, items: [Prescription]? = nil, deload: Bool = false)
        -> ProgramPhase
    {
        ProgramPhase(
            name: name, type: .base, weeks: weeks, sessionsPerWeek: sessions, items: items ?? [item(name)],
            deload: deload)
    }

    func plan(
        _ goals: [(Program, GoalRole)], days: Set<Weekday> = [.monday], minutes: Int = 60,
        conditions: Set<Region> = [], crag: Set<Weekday> = []
    ) -> Schedule {
        planner.schedule(
            goals.map { PlannedProgram(program: $0.0, role: $0.1) }, days: days, minutesPerSession: minutes,
            start: .distantPast, conditions: conditions, cragDays: crag)
    }

    func days(_ s: Schedule) -> [Weekday] { s.plan.weeks[0].sessions.map(\.day) }

    @Test func hardSessionsAvoidCragDaysWhenTheWeekAllows() {
        let primary = program([phase("Climb", weeks: 1, sessions: 2)])
        let abs = program([phase("Abs", weeks: 1)])
        let knee = program([phase("Knee", weeks: 1)])
        let week: Set<Weekday> = [.monday, .wednesday, .saturday, .sunday]
        let s = plan(
            [(primary, .primary), (knee, .rehab), (abs, .accessory)], days: week, minutes: 3,
            crag: [.saturday, .sunday])
        #expect(days(s) == [.monday, .wednesday, .saturday, .sunday])
        #expect(ids(s) == [["Climb", "Knee"], ["Climb", "Abs"], [], []])
        let busy = plan(
            [(program([phase("Climb", weeks: 1, sessions: 3)]), .primary)], days: week, crag: [.saturday, .sunday])
        #expect(days(busy) == [.monday, .wednesday, .saturday, .sunday])
        let allOut = plan(
            [(primary, .primary), (abs, .accessory)], days: [.saturday, .sunday], minutes: 3,
            crag: [.saturday, .sunday])
        #expect(ids(allOut) == [[], []] && allOut.tradeoffs.map(\.reason) == [.days, .days, .time])
        let empty = plan([(program([phase("Climb", weeks: 1, items: [])]), .primary)], days: week, crag: [.sunday])
        #expect(empty.plan.weeks[0].sessions.isEmpty)
    }

    @Test func careGoesToACragDayOnlyWhenTheCragsKitRunsIt() {
        func knee(_ kit: Set<Equipment>) -> Schedule {
            let exercise = Exercise(
                id: "Knee", name: "Knee", regions: [.legs], demand: .rehab, mode: .timed,
                variants: [Variant(equipment: kit, load: .bodyweight)])
            let care = program([phase("Knee", weeks: 1, sessions: 2)], exercises: [exercise])
            let climb = program([phase("Climb", weeks: 1)])
            return planner.schedule(
                [PlannedProgram(program: climb, role: .primary), PlannedProgram(program: care, role: .rehab)],
                days: [.monday, .saturday], minutesPerSession: 60,
                start: .distantPast, cragDays: [.saturday], places: [.saturday: ["rope", "band"]])
        }
        #expect(ids(knee(["band"])) == [["Climb", "Knee"], ["Knee"]] && knee(["band"]).tradeoffs.isEmpty)
        #expect(
            ids(knee(["box"])) == [["Climb", "Knee"], []] && knee(["box"]).tradeoffs.map(\.reason) == [.days])
    }

    func blocks(_ s: Schedule) -> [String] {
        s.plan.blocks.map { "\($0.name)×\($0.weeks.count)" }
    }

    func ids(_ s: Schedule, week: Int = 0) -> [[String]] {
        s.plan.weeks[week].sessions.map { $0.items.map(\.exerciseID) }
    }

    @Test func eachDayRunsWhatItsPlaceCanSwappingToAnAlternative() {
        func onWall(_ id: String, _ wall: Equipment) -> Exercise {
            Exercise(
                id: id, name: id, regions: [.fingers], demand: .endurance, mode: .timed,
                variants: [Variant(equipment: [wall], load: .bodyweight)])
        }
        var lead = item("lead")
        lead.alternatives = ["arc"]
        let rope = Exercise(
            id: "lead", name: "lead", regions: [.fingers], demand: .endurance, mode: .timed,
            variants: [Variant(equipment: ["rope", "climbing-wall"], load: .bodyweight)])
        let p = program(
            [phase("p", weeks: 1, items: [lead, item("ladder")])],
            exercises: [rope, onWall("arc", "climbing-wall"), onWall("ladder", "campus-board")])
        let gym = Equipment.implied(by: ["bouldering-wall"])
        let s = planner.schedule(
            [PlannedProgram(program: p, role: .primary)], days: [.monday], minutesPerSession: 60, start: .distantPast,
            places: [.monday: gym])
        #expect(ids(s) == [["arc"]])
        #expect(
            s.tradeoffs.map(\.reason) == [.equipment(.monday)] && s.tradeoffs[0].items.map(\.exerciseID) == ["ladder"])
        #expect(Equipment.implied(by: ["rope"]) == ["rope"])
    }

    @Test func lightDaysTakeOnlyCoreMobilityAndCareAtTheirOwnLength() {
        let hang = exercise("hang", regions: [.fingers])
        let lead = program(
            [phase("send", weeks: 1, sessions: 2, items: [item("hang")])], exercises: [hang])
        let core = program([phase("plank", weeks: 1)], exercises: [exercise("plank")])
        let pinch = exercise("pinch", regions: [.fingers])
        let extra = program(
            [phase("x", weeks: 1, items: [item("pinch"), item("bridge", sets: 40)])],
            exercises: [pinch, exercise("bridge")])
        let s = planner.schedule(
            [
                PlannedProgram(program: lead, role: .primary), PlannedProgram(program: core, role: .secondary),
                PlannedProgram(program: extra, role: .accessory),
            ], days: [.monday, .tuesday, .wednesday], minutesPerSession: 60, start: .distantPast,
            light: [.tuesday], lightMinutes: 20)
        #expect(s.plan.weeks[0].sessions.map(\.day) == [.monday, .tuesday, .wednesday])
        #expect(ids(s) == [["hang", "pinch"], ["plank"], ["hang", "bridge"]])
        let onlyLight = planner.schedule(
            [PlannedProgram(program: lead, role: .primary)], days: [.monday], minutesPerSession: 60,
            start: .distantPast, light: [.monday])
        #expect(ids(onlyLight) == [["hang"]])
    }

    @Test func aDayAtAWallAlwaysClimbs() {
        let wall = Exercise(
            id: "boulder", name: "boulder", regions: [.fingers], demand: .power, mode: .timed,
            variants: [Variant(equipment: ["bouldering-wall"], load: .bodyweight)])
        let lead = program([phase("lift", weeks: 1, items: [item("lift", sets: 60)])], exercises: [exercise("lift")])
        let climbs = program([phase("c", weeks: 1, items: [item("boulder")])], exercises: [wall])
        let s = planner.schedule(
            [PlannedProgram(program: lead, role: .primary), PlannedProgram(program: climbs, role: .secondary)],
            days: [.monday, .tuesday], minutesPerSession: 60, start: .distantPast,
            places: [.monday: ["bouldering-wall"], .tuesday: ["band"]])
        #expect(ids(s) == [["lift", "boulder"]])
        let placement = Placement(
            library: ["boulder": wall], timing: SessionTiming(), minutes: 60, crag: [], places: [.tuesday: ["band"]])
        var sessions: [Weekday: [Prescription]] = [.tuesday: []]
        placement.climbEveryWallDay(
            [.monday, .tuesday],
            from: [
                Planner.ProgramWeek(
                    PlannedProgram(program: climbs, role: .secondary),
                    Planner.WeekSpec(name: "c", type: .base, deload: false, sessions: 1, items: [item("boulder")]))
            ],
            into: &sessions)
        #expect(sessions == [.tuesday: []])
        let wallDay = Placement(
            library: [:], timing: SessionTiming(), minutes: 60, crag: [], places: [.monday: ["bouldering-wall"]])
        var empty: [Weekday: [Prescription]] = [.monday: []]
        wallDay.climbEveryWallDay([.monday], from: [], into: &empty)
        #expect(empty == [.monday: []] && wallDay.climbs(nil))
    }

    @Test func noProgramsIsEmpty() {
        let s = plan([])
        #expect(s.plan.blocks.isEmpty && s.tradeoffs.isEmpty && s.plan.start == .distantPast && s.library.isEmpty)
    }

    @Test func insertsDeloadAfterEveryThreeHardWeeksButNotAtTheEnd() {
        let s = plan([(program([phase("Base", weeks: 4), phase("Strength", weeks: 3)]), .primary)])
        #expect(blocks(s) == ["Base×3", "Deload×1", "Base×1", "Strength×2", "Deload×1", "Strength×1"])
        #expect(s.plan.blocks[1].deload && !s.plan.blocks[0].deload)
    }

    @Test func aDeloadMovesAWeekEarlyOrLateToLandOnHerWeakWeek() {
        let base = [PlannedProgram(program: program([phase("Base", weeks: 8)]), role: .primary)]
        func blocks(on weeks: Set<Int>) -> [String] {
            var p = planner
            p.deloadOn = weeks
            return self.blocks(p.schedule(base, days: [.monday], minutesPerSession: 60, start: .distantPast))
        }
        #expect(blocks(on: [2]) == ["Base×2", "Deload×1", "Base×3", "Deload×1", "Base×3"])
        #expect(blocks(on: [4]) == ["Base×4", "Deload×1", "Base×3", "Deload×1", "Base×1"])
        #expect(blocks(on: [20]) == blocks(on: []))
    }

    @Test func aPeakDateStretchesOrSqueezesThePhasesToFit() {
        let p = program([phase("Base", weeks: 4), phase("Strength", weeks: 3)])
        let weeks = { (n: Int) in
            planner.schedule(
                [PlannedProgram(program: p, role: .primary)], days: [.monday], minutesPerSession: 60,
                start: .distantPast, weeks: n
            ).plan.weeks.count
        }
        #expect(weeks(13) == 13 && weeks(5) == 5 && weeks(9) == 9 && weeks(2) == 2)
        #expect(weeks(1) == 2)
        let long = planner.fitted(p, to: 13).phases.map(\.weeks)
        #expect(long[0] >= long[1] && long[1] > 3)
        let rest = program([phase("A", weeks: 2), phase("R", weeks: 1, deload: true)])
        // A recovery week lands with the fourth hard week, so 5 can't be hit; the nearer 4 wins.
        #expect(planner.fitted(rest, to: 5).phases.map(\.weeks) == [3, 1])
    }

    @Test func programsOwnDeloadsGiveWayToTheSharedThreeToOneGrid() {
        let p = program([phase("A", weeks: 4), phase("Rest", weeks: 1, deload: true), phase("B", weeks: 5)])
        #expect(blocks(plan([(p, .primary)])) == ["A×3", "Deload×1", "A×1", "B×2", "Deload×1", "B×3"])
        let taper = program([phase("A", weeks: 3), phase("Taper", weeks: 1, deload: true)])
        #expect(blocks(plan([(taper, .primary)])) == ["A×3", "Taper×1"])
    }

    @Test func everyProgramPausesOnTheSharedDeloadAndDropsItsOwn() {
        let lead = program([phase("L", weeks: 6)])
        let side = program([
            phase("X", weeks: 2), phase("Y", weeks: 2), phase("Off", weeks: 1, deload: true), phase("Z", weeks: 2),
        ])
        let s = plan([(lead, .primary), (side, .secondary)])
        let sides = s.plan.weeks.map { $0.sessions[0].items.last! }
        #expect(sides.map(\.exerciseID) == ["X", "X", "Y", "Y", "Y", "Z", "Z"])
        #expect(sides.map(\.sets) == [1, 1, 1, 1, 1, 1, 1] && s.plan.blocks[1].deload)
        #expect(s.plan.weeks[3].sessions[0].items.first!.exerciseID == "L")
    }

    @Test func blocksCarryTheirPhaseType() {
        var hard = phase("A", weeks: 4)
        hard.type = .strength
        var also = phase("A", weeks: 1)
        also.type = .power
        let schedule = plan([(program([hard, also]), .primary)])
        #expect(schedule.plan.blocks.map(\.type) == [.strength, .deload, .strength, .power])
    }

    @Test func deloadHalvesSetsRoundingUp() {
        let week = Planner.WeekSpec(
            name: "A", type: .strength, deload: false, sessions: 2, items: [item("a", sets: 5), item("b")])
        let deload = Planner.deload(of: week)
        #expect(deload.items.map(\.sets) == [3, 1] && deload.deload && deload.sessions == 2 && deload.type == .deload)
    }

    @Test func spreadsSessionsAcrossDays() {
        let days: [Weekday] = [.monday, .wednesday, .friday, .saturday]
        #expect(Planner.spread(3, over: days) == [.monday, .wednesday, .friday])
        #expect(Planner.spread(2, over: days) == [.monday, .friday])
        #expect(Planner.spread(5, over: [.monday, .tuesday]) == [.monday, .tuesday])
        #expect(Planner.spread(2, over: []).isEmpty)
        #expect(Planner.spread(0, over: days).isEmpty)
    }

    @Test func primarySetsBlocksWhateverTheOrder() {
        let rehab = program([phase("Elbow", weeks: 1)])
        let send = program([phase("Climb", weeks: 2)])
        let s = plan([(rehab, .rehab), (send, .primary)])
        #expect(blocks(s) == ["Climb×2"])
        #expect(ids(s) == [["Climb", "Elbow"]] && ids(s, week: 1) == [["Climb", "Elbow"]])
    }

    @Test func aShorterProgramRepeatsItsLastWorkingWeek() {
        let climb = program([phase("Climb", weeks: 3)])
        let core = program([phase("Core", weeks: 1), phase("Easy", weeks: 1, deload: true)])
        let s = plan([(climb, .primary), (core, .accessory)])
        #expect(ids(s, week: 2) == [["Climb", "Core"]])
        let only = program([phase("Easy", weeks: 1, deload: true)])
        #expect(planner.week(4, of: PlannedProgram(program: only, role: .secondary))?.name == "Easy")
    }

    @Test func aContraindicatedItemRunsAsItsFirstSafeAlternative() {
        var bad = exercise("campus")
        bad.contraindications = [.fingers]
        var alsoBad = bad
        alsoBad.id = "max"
        let safe = exercise("row")
        let reps = Exercise(id: "reps", name: "reps", regions: [.core], demand: .strength, mode: .reps)
        var slot = item("campus")
        slot.alternatives = ["max", "reps", "row"]
        let p = program([phase("Climb", weeks: 1, items: [slot])], exercises: [bad, alsoBad, reps, safe])
        let s = plan([(p, .primary)], conditions: [.fingers])
        let landed = s.plan.weeks[0].sessions[0].items[0]
        #expect(landed.exerciseID == "row" && landed.slot == "campus" && s.tradeoffs.isEmpty)
        #expect(landed.alternatives == ["reps", "row"])
    }

    @Test func aWeekAlreadyTrainedKeepsItsDeload() {
        var past = planner
        let primary = PlannedProgram(program: program([phase("Climb", weeks: 5)]), role: .primary)
        past.lived = [false, true]
        let s = past.schedule([primary], days: [.monday], minutesPerSession: 60, start: .distantPast)
        #expect(s.plan.blocks.map(\.deload).prefix(2) == [false, true] && s.plan.blocks[0].weeks.count == 1)
    }

    @Test func aProgramsOwnHealingTagsBeatTheEvenSplit() {
        func run(_ tags: [RehabPhase?], _ now: RehabPhase) -> String {
            let phases = tags.enumerated().map { k, tag in
                var p = phase("\(k)", weeks: 1)
                p.healing = tag
                return p
            }
            let stage = RehabStage(phase: now, since: 0, now: 0)
            return Planner.staged(PlannedProgram(program: program(phases), role: .rehab, stage: stage), at: 0)?.name
                ?? "-"
        }
        let neck: [RehabPhase?] = [.acute, .loading, .loading, .returning]
        #expect(RehabPhase.allCases.map { run(neck, $0) } == ["0", "0", "1", "3", "3"])
        #expect(run([.protected, .protected, .loading], .acute) == "0")
        // Untagged, out of order or all alike: the even split.
        #expect(run([.acute, nil, .loading, .returning], .protected) == "1")
        #expect(run([.returning, .loading, .protected, .acute], .protected) == "1")
        #expect(run([.loading, .loading, .loading, .loading], .protected) == "1")
    }

    @Test func aProgramsExercisesAreKnownByTheirLibraryIDs() {
        func one(_ region: Region) -> Program {
            Program(
                id: UUID(), goal: "g",
                exercises: [Exercise(id: "hold", name: "Hold", regions: [region], demand: .rehab, mode: .reps)],
                phases: [phase("X", weeks: 1)], claims: [], sources: [])
        }
        let (neck, back) = (one(.neck), one(.core))
        let s = planner.schedule(
            [PlannedProgram(program: neck, role: .primary), PlannedProgram(program: back, role: .secondary)],
            days: [.monday], minutesPerSession: 60, start: .distantPast)
        #expect(s.members == [neck.id: ["hold"], back.id: ["hold-2"]])
    }

    @Test func anInjurysPhaseSetsItsWeeksAndHoldsUntilItMoves() {
        let phases = ["A", "P", "L", "R"].map { phase($0, weeks: 1) } + [phase("D", weeks: 1, deload: true)]
        let rehab = program(phases)
        let climb = program([phase("Climb", weeks: 6)])
        let names = { (stage: RehabStage) in
            (0..<5).map { week in
                Planner.staged(PlannedProgram(program: rehab, role: .rehab, stage: stage), at: week)?.name ?? "-"
            }
        }
        #expect(names(RehabStage(phase: .acute, since: 0, now: 0)) == ["A", "P", "L", "R", "R"])
        #expect(names(RehabStage(phase: .acute, since: 0, now: 2)) == ["A", "A", "A", "P", "L"])
        #expect(names(RehabStage(phase: .loading, since: 1, now: 1)) == ["P", "L", "R", "R", "R"])
        #expect(names(RehabStage(phase: .healed, since: 0, now: 0)) == ["R", "R", "R", "R", "R"])
        #expect(Planner.staged(PlannedProgram(program: rehab, role: .rehab), at: 0) == nil)
        let s = planner.schedule(
            [
                PlannedProgram(program: climb, role: .primary),
                PlannedProgram(program: rehab, role: .rehab, stage: RehabStage(phase: .loading, since: 0, now: 0)),
            ], days: [.monday], minutesPerSession: 60, start: .distantPast)
        #expect(ids(s) == [["Climb", "L"]] && ids(s, week: 1) == [["Climb", "R"]])
        let alone = planner.schedule(
            [PlannedProgram(program: rehab, role: .rehab, stage: RehabStage(phase: .returning, since: 0, now: 0))],
            days: [.monday], minutesPerSession: 60, start: .distantPast)
        #expect(ids(alone)[0] == ["R"])
    }

    @Test func withoutPrimaryTheHighestRoleLeads() {
        let s = plan([(program([phase("Core", weeks: 1)]), .accessory), (program([phase("Knee", weeks: 2)]), .rehab)])
        #expect(blocks(s) == ["Knee×2"])
    }

    @Test func othersJoinSessionsThenFreeDaysThenBecomeTradeoffs() {
        let primary = program([phase("Climb", weeks: 1, sessions: 2)])
        let elbow = program([phase("Elbow", weeks: 1, sessions: 3)])
        let knee = program([phase("Knee", weeks: 1, sessions: 2)])
        let s = plan(
            [(primary, .primary), (elbow, .secondary), (knee, .secondary)], days: [.monday, .wednesday, .friday],
            minutes: 2)
        #expect(s.plan.weeks[0].sessions.map(\.day) == [.monday, .wednesday, .friday])
        #expect(ids(s) == [["Climb", "Elbow"], ["Climb", "Elbow"], ["Elbow", "Knee"]])
        #expect(s.tradeoffs == [Tradeoff(week: 0, programID: knee.id, items: [item("Knee")], reason: .time)])
    }

    @Test func higherRolesClaimSessionTimeFirst() {
        let primary = program([phase("Climb", weeks: 1)])
        let aerobic = program([phase("Aerobic", weeks: 1)])
        let elbow = program([phase("Elbow", weeks: 1)])
        let s = plan([(primary, .primary), (aerobic, .secondary), (elbow, .rehab)], minutes: 2)
        #expect(ids(s) == [["Climb", "Elbow"]])
        #expect(s.tradeoffs.map(\.programID) == [aerobic.id])
    }

    @Test func accessoriesJoinSessionsThenFillOneFreeDay() {
        let primary = program([phase("Climb", weeks: 1)])
        let abs = program([phase("Abs", weeks: 1, sessions: 2)])
        let s = plan([(primary, .primary), (abs, .accessory)], days: [.monday, .friday])
        #expect(ids(s) == [["Climb", "Abs"]])
        #expect(s.tradeoffs.map(\.reason) == [.time])
        let full = plan([(primary, .primary), (abs, .accessory)], days: [.monday, .friday], minutes: 1)
        #expect(ids(full) == [["Climb"], ["Abs"]] && full.tradeoffs.map(\.items) == [[item("Abs")]])
    }

    @Test func accessoriesTakeTurnsItemByItemIntoTheRoomiestSessions() {
        let primary = program([phase("Climb", weeks: 1, sessions: 2)])
        let shoulders = program([phase("S", weeks: 1, items: [item("press"), item("row"), item("curl")])])
        let legs = program([phase("L", weeks: 1, items: [item("squat"), item("lunge")])])
        let mobility = program([phase("M", weeks: 1, items: [item("hips")])])
        let s = plan(
            [(primary, .primary), (shoulders, .accessory), (legs, .accessory), (mobility, .accessory)],
            days: [.monday, .wednesday, .friday], minutes: 3)
        #expect(ids(s) == [["Climb", "press", "hips"], ["Climb", "squat", "row"], ["lunge", "curl"]])
        #expect(s.tradeoffs.isEmpty)
        let tight = plan(
            [(primary, .primary), (shoulders, .accessory), (legs, .accessory)], days: [.monday, .wednesday],
            minutes: 2)
        #expect(ids(tight) == [["Climb", "press"], ["Climb", "squat"]])
        #expect(tight.tradeoffs.map(\.items) == [[item("row"), item("curl")], [item("lunge")]])
    }

    @Test func maintenanceRepeatsItsLastPhaseAndDeloadsWithThePlan() {
        let primary = program([phase("Climb", weeks: 4)])
        let back = program([phase("Intro", weeks: 1), phase("Back", weeks: 1, items: [item("Back", sets: 3)])])
        let s = plan([(primary, .primary), (back, .maintenance)])
        let backSets = s.plan.weeks.map { $0.sessions[0].items.last!.sets }
        #expect(blocks(s) == ["Climb×3", "Deload×1", "Climb×1"])
        #expect(s.plan.weeks[0].sessions[0].items.last!.exerciseID == "Intro")
        #expect(backSets == [1, 3, 3, 2, 3])
    }

    @Test func mergedExercisesAreRenamedInAlternativesToo() {
        let hang = exercise("max-hangs", "Max hangs", regions: [.fingers], demand: .neural)
        let twin = exercise("half-crimp-max-hang", "Half-crimp max hang", regions: [.fingers], demand: .neural)
        var slot = item("row")
        slot.alternatives = ["half-crimp-max-hang", "max-hangs"]
        let send = program([phase("Send", weeks: 1, items: [item("max-hangs")])], exercises: [hang])
        let other = program([phase("Row", weeks: 1, items: [slot])], exercises: [exercise("row"), twin])
        let (_, merged) = Planner.merge([
            PlannedProgram(program: send, role: .primary), PlannedProgram(program: other, role: .secondary),
        ])
        #expect(merged[1].program.phases[0].items[0].alternatives == ["max-hangs"])
    }

    @Test func sameMovementMergesAndTheHigherRoleDoseWins() {
        var hang = exercise("max-hangs", "Max hangs", regions: [.fingers], demand: .neural)
        hang.contraindications = [.shoulders]
        var hang2 = exercise("half-crimp-max-hang", "Half-crimp max hang", regions: [.fingers], demand: .neural)
        hang2.contraindications = [.fingers]
        let send = program([phase("Send", weeks: 1, items: [item("max-hangs", sets: 5)])], exercises: [hang])
        let pulley = program(
            [phase("Pulley", weeks: 1, items: [item("half-crimp-max-hang", sets: 2)])], exercises: [hang2])
        let s = plan([(send, .primary), (pulley, .rehab)])
        #expect(s.library.keys.sorted() == ["half-crimp-max-hang"])
        #expect(s.library["half-crimp-max-hang"]?.contraindications == [.fingers, .shoulders])
        #expect(s.plan.weeks[0].sessions[0].items.map(\.sets) == [2])
    }

    @Test func aReusedIDSharingARegionIsTheSameExercise() {
        let a = program(
            [phase("A", weeks: 1, items: [item("pull-up")])],
            exercises: [exercise("pull-up", "Pull-up", regions: [.pull, .elbows])])
        let b = program(
            [phase("B", weeks: 1, items: [item("pull-up")])],
            exercises: [exercise("pull-up", "Weighted pull-up", regions: [.pull], demand: .endurance)])
        let s = plan([(a, .primary), (b, .accessory)])
        #expect(s.library.keys.sorted() == ["pull-up"] && s.library["pull-up"]?.name == "Pull-up")
    }

    @Test func differentExercisesWithTheSameIDAreRenamed() {
        let a = program([phase("A", weeks: 1, items: [item("plank")])], exercises: [exercise("plank", "Plank")])
        let b = program(
            [phase("B", weeks: 1, items: [item("plank")])],
            exercises: [exercise("plank", "Copenhagen side bridge", regions: [.hips])])
        let s = plan([(a, .primary), (b, .secondary)])
        #expect(s.library.keys.sorted() == ["plank", "plank-2"])
        #expect(ids(s) == [["plank", "plank-2"]])
        #expect(s.library["plank-2"]?.name == "Copenhagen side bridge")
    }

    @Test func noRegionIsCappedTheUserDosesByFeel() {
        let fingers = exercise("hang", regions: [.fingers])
        let more = exercise("pinch", regions: [.fingers])
        let send = program([phase("Send", weeks: 1, items: [item("hang", sets: 30)])], exercises: [fingers])
        let extra = program([phase("Extra", weeks: 1, items: [item("pinch", sets: 20)])], exercises: [more])
        let s = plan([(send, .primary), (extra, .secondary)], minutes: 120)
        #expect(ids(s) == [["hang", "pinch"]] && s.tradeoffs.isEmpty)
    }

    @Test func contraindicatedWorkLeavesWhileItsRegionIsLimited() {
        var hang = exercise("hang", regions: [.fingers])
        hang.contraindications = [.fingers]
        let send = program([phase("Send", weeks: 1, items: [item("hang"), item("Send")])], exercises: [hang])
        #expect(ids(plan([(send, .primary)])) == [["hang", "Send"]])
        let s = plan([(send, .primary)], conditions: [.fingers])
        #expect(ids(s) == [["Send"]])
        #expect(s.tradeoffs.map(\.reason) == [.injury(.fingers)] && s.tradeoffs[0].items.map(\.exerciseID) == ["hang"])
    }

    @Test func hardSetsWeighByDemand() {
        let budget = RegionLoad()
        func load(_ demand: Demand) -> Double {
            budget.load(of: item("x", sets: 4), exercise: exercise("x", demand: demand))[.core] ?? 0
        }
        #expect(load(.strength) == 4 && load(.endurance) == 2 && load(.rehab) == 2 && load(.mobility) == 0)
    }

    @Test func movementsMatchOnRegionsDemandModeAndName() {
        let a = exercise("a", "Max hangs", regions: [.fingers], demand: .neural)
        #expect(Planner.sameMovement(a, exercise("b", "Half-crimp max hang", regions: [.fingers], demand: .neural)))
        #expect(!Planner.sameMovement(a, exercise("b", "Repeaters", regions: [.fingers], demand: .neural)))
        #expect(!Planner.sameMovement(a, exercise("b", "Max hangs", regions: [.fingers], demand: .endurance)))
    }

    @Test func oneHandedWorkTakesTwiceTheTime() {
        // A lift: 2 × 10 s + 50 s = 70 s, over a 1-minute session; the same as a hang fits (60 s).
        var lift = item("lift")
        lift.load = .edgeLift(mm: 20, kg: 20)
        let primary = program([phase("Climb", weeks: 1, items: [])])
        let s = plan([(primary, .primary), (program([phase("L", weeks: 1, items: [lift])]), .secondary)], minutes: 1)
        #expect(s.tradeoffs.map(\.reason) == [.time])
        #expect(
            plan([(primary, .primary), (program([phase("H", weeks: 1)]), .secondary)], minutes: 1).tradeoffs.isEmpty)
    }
}
