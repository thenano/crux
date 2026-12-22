/// Where an injury stands in its Program: the user moves it between phases (`RehabRule` suggests), not the calendar.
/// The current phase holds until they do; later weeks show the phases still to come at their planned length.
public struct RehabStage: Hashable, Sendable {
    public let phase: RehabPhase
    /// The plan week it began, and this week.
    public let since: Int
    public let now: Int

    public init(phase: RehabPhase, since: Int, now: Int) {
        self.phase = phase
        self.since = since
        self.now = now
    }

    /// Which of a Program's phases (`weeks` long each) plan week `index` runs. The four rehab phases split the Program's
    /// evenly (our assumption): with three, settling covers acute and protected. Healed keeps the last.
    func phase(at index: Int, weeks: [Int]) -> Int {
        let n = weeks.count
        let step = RehabPhase.healed.rawValue
        let first = min(n - 1, phase.rawValue * n / step)
        guard index >= since else { return max(0, first - 1) }
        let end = max(first + 1, min(n, (phase.rawValue + 1) * n / step))
        let held = max(weeks[first..<end].reduce(0, +), now - since + 1)
        let into = index - since
        return into < held
            ? Self.walk(into, first..<end, weeks) : Self.walk(into - held, min(end, n - 1)..<n, weeks)
    }

    /// The phase `offset` weeks into `phases`; the last one goes on.
    static func walk(_ offset: Int, _ phases: Range<Int>, _ weeks: [Int]) -> Int {
        var left = offset
        for k in phases {
            if left < weeks[k] { return k }
            left -= weeks[k]
        }
        return phases.upperBound - 1
    }
}
