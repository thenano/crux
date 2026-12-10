import Foundation
import Testing

@testable import Domain

struct ExerciseTests {
    @Test func defaultsAreEmpty() {
        let e = Fixture.pushUp
        #expect(e.equipment.isEmpty && e.contraindications.isEmpty && !e.sided && e.cues.isEmpty && e.media == nil)
    }

    @Test func roundTripsThroughJSON() throws {
        #expect(try Fixture.roundTrip(Fixture.maxHang) == Fixture.maxHang)
    }

    @Test func decodesWithOptionalKeysMissing() throws {
        let json = #"{"id":"push-up","name":"Push-up","regions":["push","core"],"demand":"strength","mode":"reps"}"#
        #expect(try JSONDecoder().decode(Exercise.self, from: Data(json.utf8)) == Fixture.pushUp)
    }

    @Test func locationKeepsEquipment() throws {
        let home = Location(id: Fixture.id, name: "Home board", equipment: [.hangboard])
        #expect(try Fixture.roundTrip(home) == home)
        #expect(home.name == "Home board" && home.edgesMM.isEmpty && !home.addsWeight)
        #expect(Location(id: Fixture.id, name: "Gym", equipment: [.dumbbells]).addsWeight)
    }
}

struct SpecificationTests {
    let all = [Fixture.maxHang, Fixture.pushUp]

    @Test func availableNeedsAllEquipment() {
        #expect(all.filter(.available(with: [])).map(\.id) == ["push-up"])
        #expect(all.filter(.available(with: [.hangboard, .mat])).count == 2)
    }

    @Test func loadsAndDemand() {
        #expect(all.filter(.loads(.core)).map(\.id) == ["push-up"])
        #expect(all.filter(.demand(.neural)).map(\.id) == ["max-hang"])
    }

    @Test func safeDropsContraindicated() {
        #expect(all.filter(.safe(with: [.fingers])).map(\.id) == ["push-up"])
        #expect(all.filter(.safe(with: [.legs])).count == 2)
    }

    @Test func composes() {
        #expect(all.filter(.loads(.fingers) && .demand(.strength)).isEmpty)
        #expect(all.filter(.loads(.fingers) || .loads(.push)).count == 2)
        #expect(all.filter(!.loads(.fingers)).map(\.id) == ["push-up"])
    }
}
