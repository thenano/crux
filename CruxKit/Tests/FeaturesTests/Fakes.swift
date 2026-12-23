import Domain
import Foundation
import Testing

@testable import Features

actor FakeLogs: SessionLogRepository {
    var saved: [SessionLog] = []
    /// Replaces a log already saved, as the real store does.
    func save(_ log: SessionLog) {
        if let k = saved.firstIndex(where: { $0.id == log.id }) { saved[k] = log } else { saved.append(log) }
    }
    func logs() -> [SessionLog] { saved }
    var broken: [String] = []
    func set(broken: [String]) { self.broken = broken }
    func unread() -> [String] { broken }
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
    func unread() throws -> [String] { throw Broken() }
    func deleteAll() throws { throw Broken() }
}

actor FakePrograms: ProgramRepository {
    var stored: [Program] = []
    func programs() -> [Program] { stored }
    func unread() -> [String] { [] }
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

/// Yields until `pending` is false; records an issue if it never settles.
@MainActor func wait(
    while pending: () async -> Bool, sourceLocation: SourceLocation = #_sourceLocation
) async {
    for _ in 0..<1_000 {
        guard await pending() else { return }
        await Task.yield()
    }
    Issue.record("still pending", sourceLocation: sourceLocation)
}

actor FakeNotifier: Notifier {
    var allow = true
    var asked = 0
    var pending: [Reminder] = []
    func set(allow: Bool) { self.allow = allow }
    func authorize() -> Bool {
        asked += 1
        return allow
    }
    func replace(_ reminders: [Reminder]) { pending = reminders }
}

actor FakeCalendars: CalendarStore {
    var allow = true
    var busyTimes: [Busy] = []
    var events: [Slot] = []
    var removed = false
    func set(allow: Bool) { self.allow = allow }
    func set(busy: [Busy]) { busyTimes = busy }
    func authorize() -> Bool { allow }
    func busy(in interval: DateInterval) -> [Busy] { busyTimes }
    func entries(in interval: DateInterval) -> [Slot] { events }
    func save(_ slot: Slot) {
        events.removeAll { $0.id == slot.id }
        events.append(slot)
    }
    func delete(_ id: Session.ID) { events.removeAll { $0.id == id } }
    func remove() {
        removed = true
        events = []
    }
}
