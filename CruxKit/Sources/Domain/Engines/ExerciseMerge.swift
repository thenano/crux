extension Planner {
    /// One library for all Programs, given in priority order: the same movement keeps the highest role's exercise
    /// (its id, cues, variants) with every merged contraindication. Seeds reuse an id for the same exercise, so an
    /// equal id sharing a region is the same movement; one with no region in common is renamed `id-2`, `id-3`….
    /// Each Program's exercises and items are re-pointed to match.
    static func merge(_ programs: [PlannedProgram]) -> ([Exercise.ID: Exercise], [PlannedProgram]) {
        var library: [Exercise.ID: Exercise] = [:]
        var order: [Exercise.ID] = []
        let merged = programs.map { planned in
            var rename: [Exercise.ID: Exercise.ID] = [:]
            for exercise in planned.program.exercises {
                if let match = order.first(where: { id in
                    let taken = library[id]!
                    return id == exercise.id && !taken.regions.isDisjoint(with: exercise.regions)
                        || sameMovement(taken, exercise)
                }) {
                    library[match]!.contraindications.formUnion(exercise.contraindications)
                    rename[exercise.id] = match
                    continue
                }
                var id = exercise.id
                var n = 1
                while library[id] != nil {
                    n += 1
                    id = "\(exercise.id)-\(n)"
                }
                var stored = exercise
                stored.id = id
                library[id] = stored
                order.append(id)
                rename[exercise.id] = id
            }
            var program = planned.program
            for k in program.exercises.indices {
                program.exercises[k].id = rename[program.exercises[k].id]!
            }
            program.editItems { item in
                item.exerciseID = rename[item.exerciseID] ?? item.exerciseID
                item.alternatives = item.alternatives.map { rename[$0] ?? $0 }.uniqued()
                    .filter { $0 != item.exerciseID }
            }
            return PlannedProgram(program: program, role: planned.role, stage: planned.stage)
        }
        return (library, merged)
    }

    /// Same regions, demand and mode, and names sharing at least half their words ("max hangs" ~ "half-crimp max
    /// hang"). Conservative: a near-miss stays two exercises, which only costs time.
    static func sameMovement(_ a: Exercise, _ b: Exercise) -> Bool {
        guard a.regions == b.regions, a.demand == b.demand, a.mode == b.mode else { return false }
        return a.name.words(stemmed: true).jaccard(b.name.words(stemmed: true)) >= 0.5
    }
}
