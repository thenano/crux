/// Fits a session into less time: drops one set at a time from the exercise with the most sets (the later one on a
/// tie, so the session's lead keeps its volume) until `fits` holds or every exercise is down to one set.
public enum Trimmer {
    public static func trim(_ items: [Prescription], until fits: ([Prescription]) -> Bool) -> [Prescription] {
        var items = items
        while !fits(items) {
            let most = items.map(\.sets).max() ?? 1
            guard most > 1, let k = items.indices.last(where: { items[$0].sets == most }) else { break }
            items[k].sets -= 1
        }
        return items
    }
}

/// How a session that runs over the user's length is kept, chosen per session.
public enum Fit: String, Codable, Sendable {
    case keep, trim
}
