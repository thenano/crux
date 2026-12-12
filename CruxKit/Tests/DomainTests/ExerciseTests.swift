import Foundation
import Testing

@testable import Domain

struct ExerciseTests {
    @Test func defaults() {
        let e = Fixture.pushUp
        #expect(e.variants == [.bodyweight] && e.contraindications.isEmpty && !e.sided && e.cues.isEmpty)
        #expect(e.media == nil)
    }

    @Test func climbingIsWhatOnlyRunsOnAWallOrRock() {
        func e(_ variants: [Set<Equipment>]) -> Exercise {
            Exercise(
                id: "x", name: "x", regions: [.fingers], demand: .power, mode: .timed,
                variants: variants.map { Variant(equipment: $0, load: .bodyweight) })
        }
        #expect(e([["bouldering-wall"], ["system-board"]]).part == .climbing)
        #expect(e([["rope", "harness"], ["auto-belay"]]).part == .climbing)
        #expect(e([["hangboard"], ["bouldering-wall"]]).part == .strength)
        #expect(e([["campus-board"]]).part == .strength)
        #expect(Fixture.pushUp.part == .strength)
    }

    @Test func roundTripsThroughJSON() throws {
        #expect(try Fixture.roundTrip(Fixture.maxHang) == Fixture.maxHang)
    }

    @Test func picksMostPreferredDoableVariant() {
        let hang = Fixture.maxHang
        #expect(hang.variant(with: ["hangboard", "weight-belt"])?.load == .weightedEdge)
        #expect(hang.variant(with: ["hangboard"])?.load == .edge)
        #expect(hang.variant(with: []) == nil)
    }

    @Test func listsWhatToAskFor() {
        #expect(Fixture.maxHang.missing(from: ["weight-belt"]) == [["hangboard"], ["hangboard"]])
        #expect(Fixture.maxHang.missing(from: ["hangboard"]).isEmpty)
    }

    @Test func equipmentNormalizes() throws {
        #expect(Equipment("  Resistance Band ") == "resistance-band")
        #expect(Equipment("TRX/rings") == Equipment("trx rings"))
        #expect(Equipment("band") < "barbell")
        let decoded = try JSONDecoder().decode(Equipment.self, from: Data(#""Weight Vest""#.utf8))
        #expect(decoded.id == "weight-vest")
        #expect(try Fixture.roundTrip(decoded) == decoded)
    }

    @Test func locationKeepsEquipment() throws {
        let home = Location(id: Fixture.id, name: "Home board", equipment: ["hangboard"])
        #expect(try Fixture.roundTrip(home) == home)
        #expect(home.name == "Home board" && home.edgesMM.isEmpty)
    }
}

struct SpecificationTests {
    let all = [Fixture.maxHang, Fixture.pushUp]

    @Test func availableNeedsSomeVariant() {
        #expect(all.filter(.available(with: [])).map(\.id) == ["push-up"])
        #expect(all.filter(.available(with: ["hangboard", "mat"])).count == 2)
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
