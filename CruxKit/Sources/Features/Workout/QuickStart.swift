import Domain

/// A Program's first session at a place with everything it uses. Lets a seed be tried before onboarding.
public struct QuickStart: Sendable {
    public let steps: [Step]
    public let names: [Exercise.ID: String]

    public init(program: Program) throws {
        let library = Dictionary(uniqueKeysWithValues: program.exercises.map { ($0.id, $0) })
        let equipment = Set(program.exercises.flatMap { $0.variants.flatMap(\.equipment) })
        let everything = Location(id: program.id, name: "Everything", equipment: equipment)
        steps = try SessionBuilder(library: library, location: everything).build(program.phases[0].items).steps
        names = library.mapValues(\.name)
    }
}
