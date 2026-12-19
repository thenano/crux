import Domain
import Foundation
import Platform

@testable import Features

actor FakeLogs: SessionLogRepository {
    var saved: [SessionLog] = []
    func save(_ log: SessionLog) { saved.append(log) }
    func logs() -> [SessionLog] { saved }
    func deleteAll() { saved = [] }
}

actor FakeUsage: UsageCounter {
    var events: [UsageEvent] = []
    func record(_ event: UsageEvent) { events.append(event) }
    func counts() -> [UsageEvent: Int] { events.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
    func deleteAll() { events = [] }
}

@MainActor final class Live: LivePresenter {
    var shown: [LiveState?] = []
    func show(_ state: LiveState?) { shown.append(state) }
}

@MainActor final class Cues: CuePlayer {
    var played: [Cue] = []
    func play(_ cue: Cue) { played.append(cue) }
}

final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSinceReferenceDate: 0)
}

actor FakeSetups: SetupRepository {
    var stored: Setup?
    func setup() -> Setup? { stored }
    func save(_ setup: Setup) { stored = setup }
    func deleteAll() { stored = nil }
}

actor BrokenLogs: SessionLogRepository {
    struct Broken: Error {}
    func save(_ log: SessionLog) throws { throw Broken() }
    func logs() throws -> [SessionLog] { throw Broken() }
    func deleteAll() throws { throw Broken() }
}

actor FakePrograms: ProgramRepository {
    var stored: [Program] = []
    func programs() -> [Program] { stored }
    func save(_ program: Program) { stored.removeAll { $0.id == program.id }; stored.append(program) }
    func deleteAll() { stored = [] }
}

/// An in-memory key store; `broken` makes every call throw.
final class FakeKeys: KeyStore, @unchecked Sendable {
    struct Broken: Error {}
    var key: String?
    var broken = false

    init(_ key: String? = nil) { self.key = key }

    func save(_ key: String) throws {
        if broken { throw Broken() }
        self.key = key
    }

    func load() throws -> String? {
        if broken { throw Broken() }
        return key
    }

    func delete() throws {
        if broken { throw Broken() }
        key = nil
    }
}
