import Foundation
import Testing

@testable import Domain

struct LoadSpikeTests {
    let start = Date(timeIntervalSinceReferenceDate: 100 * 86_400)
    let calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        return c
    }()
    let library = [
        "hang": Exercise(id: "hang", name: "Hang", regions: [.fingers], demand: .strength, mode: .timed),
        "stretch": Exercise(id: "stretch", name: "Stretch", regions: [.hips], demand: .mobility, mode: .timed),
    ]

    func week(_ sets: Int) -> Week {
        Week(sessions: [
            Session(
                id: UUID(), day: .monday,
                items: ["hang", "stretch", "gone"].map {
                    Prescription(
                        exerciseID: $0, sets: sets, dose: .reps(1), load: .bodyweight, rest: .seconds(60),
                        targetRPE: RPE(8))
                })
        ])
    }

    func logs(weeks: Int, setsPerWeek: Int) -> [SessionLog] {
        (1...weeks).map { w in
            SessionLog(
                id: UUID(), sessionID: UUID(), date: start.addingTimeInterval(Double(-w * 7) * 86_400),
                sets: (0..<setsPerWeek).map { _ in SetLog(exerciseID: "hang", load: .bodyweight, dose: .reps(1)) }
                    + [
                        SetLog(exerciseID: "hang", load: .bodyweight, dose: .reps(1), skipped: true),
                        SetLog(exerciseID: "gone", load: .bodyweight, dose: .reps(1)),
                    ])
        }
    }

    @Test func flagsRegionsPlannedWellAboveRecentLoad() {
        let budget = RegionBudget()
        #expect(
            budget.spikes(
                week(10), logs: logs(weeks: 1, setsPerWeek: 2), library: library, start: start, calendar: calendar
            ).isEmpty)
        let history = logs(weeks: 4, setsPerWeek: 10)
        #expect(budget.spikes(week(13), logs: history, library: library, start: start, calendar: calendar).isEmpty)
        #expect(
            budget.spikes(week(14), logs: history, library: library, start: start, calendar: calendar) == [.fingers])
        #expect(
            budget.spikes(
                week(14), logs: logs(weeks: 2, setsPerWeek: 10), library: library, start: start, calendar: calendar)
                == [.fingers]
        )
        #expect(RegionBudget.weight(.mobility) == 0 && RegionBudget.weight(.rehab) == 0.5)
    }
}
