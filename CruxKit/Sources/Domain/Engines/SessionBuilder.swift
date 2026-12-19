/// Builds a session's runnable steps for one location: picks each exercise's most preferred variant the location
/// has, sets its working load (`Loading`), then orders sets with the Interleaver. Exercises the location can't do
/// are left out; the planner already places work where it runs.
public struct SessionBuilder: Sendable {
    public let library: [Exercise.ID: Exercise]
    public let location: Location
    public let loading: Loading
    /// Which part runs first.
    public let order: [SessionPart]
    let interleaver: Interleaver

    public init(
        library: [Exercise.ID: Exercise], location: Location, loading: Loading = Loading(),
        order: [SessionPart] = SessionPart.allCases, interleaver: Interleaver = Interleaver()
    ) {
        self.order = order
        self.library = library
        self.location = location
        self.loading = loading
        self.interleaver = interleaver
    }

    public func build(_ items: [Prescription]) throws -> [Step] {
        var ready: [Prescription] = []
        for item in items {
            guard let exercise = library[item.exerciseID] else {
                throw InterleaverError.unknownExercise(item.exerciseID)
            }
            guard let variant = exercise.variant(with: location.available) else { continue }
            ready.append(loading.load(item, exercise: exercise, variant: variant, location: location))
        }
        // Each part is interleaved on its own, so a part runs whole before the next.
        return try order.flatMap { part in
            try interleaver.steps(for: ready.filter { library[$0.exerciseID]!.part == part }, library: library)
        }
    }

    /// The prescribed load expressed for `kind`. Keeps edge size and kg where they carry over (a hang's added kg
    /// isn't a lift's); an edge snaps to the nearest available one at least as deep (easier), else the deepest.
    static func adapt(_ load: Load, to kind: LoadKind, edges: [Int]) -> Load {
        switch kind {
        case .bodyweight: return .bodyweight
        case .band: return .band
        case .weight:
            if case .weight(let kg) = load { return .weight(kg) }
            return .weight(0)
        case .addedKg, .edge, .weightedEdge, .edgeLift:
            let mm = snap(load.edgeMM ?? Load.defaultEdgeMM, to: edges)
            let kg: Double =
                switch (load, kind) {
                case (.edgeLift(_, let kg), .edgeLift): kg
                case (_, .edgeLift): 0
                default: load.addedKg
                }
            return Load(kind: kind, kg: kg, edgeMM: mm)
        }
    }

    static func snap(_ mm: Int, to edges: [Int]) -> Int {
        edges.filter { $0 >= mm }.min() ?? edges.max() ?? mm
    }
}
