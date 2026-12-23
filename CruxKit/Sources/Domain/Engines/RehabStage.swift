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

    /// Which of a Program's `phases` plan week `index` runs.
    func phase(at index: Int, in phases: [ProgramPhase]) -> Int {
        let n = phases.count
        let weeks = phases.map(\.weeks)
        let current = tagged(phases.map(\.healing)) ?? split(n)
        let (first, end) = (current.lowerBound, current.upperBound)
        guard index >= since else { return max(0, first - 1) }
        let held = max(weeks[first..<end].reduce(0, +), now - since + 1)
        let into = index - since
        return into < held
            ? Self.walk(into, first..<end, weeks) : Self.walk(into - held, min(end, n - 1)..<n, weeks)
    }

    /// The four rehab phases split a Program's `n` evenly (our assumption): with three, settling covers acute and
    /// protected. Healed keeps the last.
    func split(_ n: Int) -> Range<Int> {
        let step = RehabPhase.healed.rawValue
        let first = min(n - 1, phase.rawValue * n / step)
        return first..<max(first + 1, min(n, (phase.rawValue + 1) * n / step))
    }

    /// The Program's phases for this one, as research tagged them: with none for it, the last ones before it, else only
    /// the first. Nil unless every phase is tagged, in order, with more than one tag.
    func tagged(_ healing: [RehabPhase?]) -> Range<Int>? {
        let tags = healing.compactMap(\.self)
        guard tags.count == healing.count, tags == tags.sorted(), tags.first != tags.last else { return nil }
        guard phase < .healed else { return tags.count - 1..<tags.count }
        guard let tag = tags.last(where: { $0 <= phase }) else { return 0..<1 }
        return tags.firstIndex(of: tag)!..<tags.lastIndex(of: tag)! + 1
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
