/// A day at the crag: the climbing is the session, so strength shrinks to a warm-up of mobility and prehab plus one
/// light fingers drill, two sets each at most. Care work stays as prescribed.
public enum CragDay {
    public static let maxSets = 2

    public static func warmUp(_ items: [Prescription], library: [Exercise.ID: Exercise]) -> [Prescription] {
        var fingers = false
        return items.compactMap { item in
            guard let exercise = library[item.exerciseID], exercise.part == .strength else { return nil }
            if item.care { return item }
            let care = [.mobility, .rehab].contains(exercise.demand)
            let drill = !care && !fingers && exercise.regions.contains(.fingers)
            guard care || drill else { return nil }
            fingers = fingers || drill
            var light = item
            light.sets = min(item.sets, maxSets)
            return light
        }
    }
}
