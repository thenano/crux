import Domain
import Foundation
import Testing

@testable import Platform

struct OnDeviceAdvisorTests {
    let context = PlanContext(
        slots: [.init(id: "hang", name: "Max hangs", alternatives: [])], minuteChoices: [60], minutes: 60,
        days: [.tuesday], order: [.strength, .climbing], place: "Gym", equipment: [], week: [])

    @Test func theModelsReplyGoesThroughTheGate() async throws {
        let advisor = OnDeviceAdvisor(
            model: .init(
                available: { true },
                generate: { prompt in
                    #expect(prompt.contains("max hangs are too much") && prompt.contains("\"op\": \"sets\""))
                    return
                        #"{"edits":[{"op":"remove","slot":"hang"},{"op":"remove","slot":"nope"},{"op":"sets","sets":-1}],"unsupported":[]}"#
                }))
        #expect(advisor.isAvailable)
        let advice = try await advisor.advise("max hangs are too much", context: context)
        #expect(advice.edits == [.remove(slot: "hang"), .sets(-1)] && advice.rejected == 1)
        let broken = OnDeviceAdvisor(model: .init(available: { false }, generate: { _ in "no" }))
        #expect(!broken.isAvailable)
        await #expect(throws: PlanAdvice.Failure.self) { try await broken.advise("x", context: context) }
    }
}
