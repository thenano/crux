/// Body region an exercise loads. The interleaver pairs sets with disjoint regions.
public enum Region: String, CaseIterable, Codable, Sendable {
    case fingers, elbows, shoulders, pull, push, core, hips, legs
}
