import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

@MainActor
struct ProgramListTests {
    static let hang = Exercise(
        id: "hang", name: "Max hang", regions: [.fingers], demand: .neural, mode: .timed,
        variants: [
            Variant(equipment: ["hangboard"], load: .edge), Variant(equipment: ["lifting-edge"], load: .edgeLift),
        ])
    static let program = Program(
        id: UUID(), goal: "Finger strength", exercises: [hang],
        phases: [
            ProgramPhase(
                name: "Base", weeks: 4, sessionsPerWeek: 2,
                items: [
                    Prescription(
                        exerciseID: "hang", sets: 2, dose: .time(.seconds(10)), load: .edge(mm: 20, kg: 0),
                        rest: .seconds(120), targetRPE: RPE(8))
                ])
        ], claims: [], sources: [])

    @Test func firstSessionUsesThePreferredVariant() throws {
        let start = try QuickStart(program: Self.program)
        #expect(start.steps.map(\.load) == [.edge(mm: 20, kg: 0), .edge(mm: 20, kg: 0)])
        #expect(start.names == ["hang": "Max hang"])
    }

    @Test func rendersTheList() {
        let view = ProgramListView(programs: [Self.program], start: { _ in })
        #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
    }

    @Test func tappingARowStartsThatProgram() {
        var started: [String] = []
        ProgramListView(programs: [Self.program], start: { started.append($0.goal) }).action(Self.program)()
        #expect(started == ["Finger strength"])
    }
}
