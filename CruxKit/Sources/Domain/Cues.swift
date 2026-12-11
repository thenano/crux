/// A timer change worth hearing with the phone out of sight: work starts, rest starts, last seconds of a rest.
public enum Cue: Equatable, Sendable {
    case go, stop
    case count(Int)

    /// Pitch and length: high and short to start, low and long to stop, a mid blip per count.
    public var tone: (hertz: Double, seconds: Double) {
        switch self {
        case .go: (880, 0.3)
        case .stop: (440, 0.45)
        case .count: (660, 0.12)
        }
    }
}

/// Plays cues (Adapter: generated tones in the app, a recorder in tests).
@MainActor public protocol CuePlayer {
    func play(_ cue: Cue)
}
