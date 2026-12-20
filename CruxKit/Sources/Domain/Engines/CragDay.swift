/// A day at the crag: the climbing is the session, so strength is a short fixed warm-up from the crag's portable kit:
/// moving mobility, band shoulder work and light hangs, then the day's climbing. Care work stays as prescribed (it only
/// lands here when the crag can run it). No core, legs, floor work or held stretches: moving, not static, before
/// climbing (Behm 2016). The picks, doses and the light hangs are assumptions; no study tests a climbing warm-up.
public enum CragDay {
    static let exercises: [Exercise] = [
        Exercise(
            id: "crag-arm-circles", name: "Arm circles", regions: [.shoulders], demand: .mobility, mode: .reps,
            cues: ["Small to big circles, both ways", "Keep it easy and loose"]),
        Exercise(
            id: "crag-leg-swings", name: "Leg swings", regions: [.hips], demand: .mobility, mode: .reps, sided: true,
            cues: ["Hold the rock or a tree", "Front to back, then side to side"]),
        Exercise(
            id: "crag-band-pull-apart", name: "Band pull-apart", regions: [.shoulders, .pull], demand: .strength,
            mode: .reps, variants: [Variant(equipment: ["band"], load: .band)],
            cues: ["Arms straight at shoulder height", "Squeeze shoulder blades together"]),
        Exercise(
            id: "crag-band-external-rotation", name: "Band external rotation", regions: [.shoulders], demand: .strength,
            mode: .reps, variants: [Variant(equipment: ["band"], load: .band)], sided: true,
            cues: ["Elbow at your side, bent 90°", "Rotate out slowly"]),
        Exercise(
            id: "crag-warm-up-hangs", name: "Warm-up hangs", regions: [.fingers], demand: .endurance, mode: .timed,
            variants: [
                Variant(equipment: ["portable-hangboard"], load: .edge),
                Variant(equipment: ["lifting-edge"], load: .edgeLift),
            ],
            cues: ["Big edge, feet on the ground to keep it light", "Each set a little harder, never a max"]),
    ]

    static let library = Dictionary(uniqueKeysWithValues: exercises.map { ($0.id, $0) })

    /// The warm-up in order, with its dose.
    static let template: [Prescription] = [
        dose("crag-arm-circles", sets: 1, .reps(10), rpe: 2, rest: 0),
        dose("crag-leg-swings", sets: 1, .reps(10), rpe: 2, rest: 0),
        dose("crag-band-pull-apart", sets: 2, .reps(15), rpe: 4, rest: 30, load: .band),
        dose("crag-band-external-rotation", sets: 2, .reps(12), rpe: 4, rest: 30, load: .band),
        dose("crag-warm-up-hangs", sets: 3, .time(.seconds(10)), rpe: 6, rest: 60, load: .edge(mm: 20, kg: 0)),
    ]

    static func dose(
        _ id: Exercise.ID, sets: Int, _ dose: Dose, rpe: Double, rest: Int, load: Load = .bodyweight
    ) -> Prescription {
        Prescription(
            exerciseID: id, sets: sets, dose: dose, load: load, rest: .seconds(rest),
            targetRPE: RPE(rpe), rotates: false)
    }

    /// The day's care work, then the template parts `equipment` can run; no hangs when `fingers` is false (finger
    /// gate).
    public static func warmUp(_ items: [Prescription], equipment: Set<Equipment>, fingers: Bool) -> [Prescription] {
        items.filter(\.care)
            + template.filter { item in
                let exercise = library[item.exerciseID]!
                return exercise.variant(with: equipment) != nil && (fingers || !exercise.regions.contains(.fingers))
            }
    }
}
