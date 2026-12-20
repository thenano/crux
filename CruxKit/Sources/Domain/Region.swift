/// Body region an exercise loads. The interleaver pairs sets with disjoint regions.
public enum Region: String, CaseIterable, Codable, Comparable, Sendable {
    case fingers, wrists, elbows, shoulders, neck, pull, push, core, hips, legs

    /// Declaration order, for stable output.
    public static func < (a: Region, b: Region) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}
