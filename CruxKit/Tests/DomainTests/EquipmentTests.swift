import Foundation
import Testing

@testable import Domain

struct EquipmentTests {
    @Test func synonymsMeanTheSameThing() {
        #expect(Equipment("Resistance band") == "band" && Equipment("bands") == "band")
        #expect(Equipment("dumbbells") == "dumbbell" && Equipment("weight") == "weights")
        #expect(Equipment("pull up bar") == "pull-up-bar")
    }

    @Test func everydayItemsAreEverywhere() {
        let crag = Location(id: UUID(), name: "Crag", equipment: [])
        #expect(crag.available.isSuperset(of: ["water-bottle", "door-frame", "table-edge", "floor"]))
        #expect(!crag.available.contains("hangboard"))
    }

    @Test func checklistAndPlaceDefaults() {
        #expect(Equipment.checklist.map(\.id).starts(with: ["climbing-wall", "bouldering-wall"]))
        #expect(Set(Equipment.checklist).count == Equipment.checklist.count)
        #expect(Equipment.defaults(for: "Gym") == Set(Equipment.checklist).subtracting(["portable-hangboard"]))
        #expect(Equipment.defaults(for: "Home board") == ["hangboard", "pull-up-bar", "band"])
        #expect(Equipment.defaults(for: "Travel kit") == ["portable-hangboard", "band"])
        #expect(Equipment.defaults(for: "Crag") == ["rope"])
        #expect(Equipment.defaults(for: "Garage").isEmpty)
        #expect(Equipment.label("pull-up-bar") == "Pull-up bar" && Equipment.label("band") == "Bands")
        #expect(Equipment.label("water-jug") == "Water jug" && Equipment.label("rope") == "Rope + belayer")
    }

    @Test func aPlaceOnlyListsWhatCouldBeThere() {
        #expect(Equipment.checklist(for: "Travel kit") == ["portable-hangboard", "lifting-edge", "band", "rings"])
        #expect(!Equipment.checklist(for: "Crag").contains("system-board"))
        #expect(Equipment.checklist(for: "Gym") == Equipment.checklist)
        #expect(Equipment.checklist(for: "Garage") == Equipment.checklist)
    }
}
