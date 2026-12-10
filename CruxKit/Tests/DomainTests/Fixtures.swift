import Foundation

@testable import Domain

enum Fixture {
    static let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    static let maxHang = Exercise(
        id: "max-hang", name: "Max hang", regions: [.fingers], demand: .neural, mode: .timed,
        variants: [
            Variant(equipment: ["hangboard", "weight belt"], load: .weightedEdge),
            Variant(equipment: ["hangboard"], load: .edge),
        ],
        contraindications: [.fingers], sided: true, cues: ["Shoulders engaged"],
        media: URL(string: "https://example.com/v")
    )
    static let pushUp = Exercise(
        id: "push-up", name: "Push-up", regions: [.push, .core], demand: .strength, mode: .reps)

    static let prescription = Prescription(
        exerciseID: maxHang.id, sets: 5, dose: .time(.seconds(10)), load: .addedKg(10), rest: .seconds(180),
        targetRPE: RPE(8)
    )

    static func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }
}
