import Domain
import Foundation
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import Features

@MainActor
struct SettingsTests {
    let logs = FakeLogs()
    let usage = FakeUsage()
    let setups = FakeSetups()
    let programs = FakePrograms()
    let setup = Setup(
        profile: Profile(
            ageBand: .adult, experience: .new, days: [.monday], minutesPerSession: 30, locations: []),
        goals: [], locationID: nil, start: Date(timeIntervalSinceReferenceDate: 0))

    func settings(erased: @escaping () -> Void = {}) -> DataSettings {
        DataSettings(setups: setups, logs: logs, programs: programs, usage: usage, erased: erased)
    }

    @Test func exportHoldsEverythingStored() async throws {
        await setups.save(setup)
        await logs.save(SessionLog(id: UUID(), sessionID: UUID(), date: setup.start))
        await usage.record(.workoutDone)
        await programs.save(Program(id: UUID(), goal: "surf", exercises: [], phases: [], claims: [], sources: []))
        await logs.set(broken: ["{old"])
        let data = try await settings().export()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export = try decoder.decode(Export.self, from: data)
        #expect(
            export.setup == setup && export.sessions.count == 1 && export.programs.map(\.goal) == ["surf"]
                && export.usage == ["workoutDone": 1] && export.unread == ["{old"])
        #expect(await usage.events.last == .dataExported)
    }

    @Test func deleteAllAsksFirstThenErasesEverything() async {
        await setups.save(setup)
        await logs.save(SessionLog(id: UUID(), sessionID: UUID(), date: setup.start))
        await programs.save(Program(id: UUID(), goal: "surf", exercises: [], phases: [], claims: [], sources: []))
        var erased = 0
        let s = settings { erased += 1 }
        await s.askToDelete()
        #expect(s.confirmingDelete)
        await s.deleteAll()
        let stored = await setups.stored
        let saved = await logs.saved
        let events = await usage.events
        let researched = await programs.stored
        #expect(stored == nil && saved.isEmpty && events.isEmpty && researched.isEmpty)
        #expect(erased == 1 && !s.confirmingDelete)
    }

    @Test func deleteAllRemovesTheAIKeyToo() async {
        let keys = FakeKeys("sk-ant-api03-abcdefghijklmnop")
        let s = DataSettings(setups: setups, logs: logs, programs: programs, usage: usage, keys: keys, erased: {})
        await s.deleteAll()
        #expect(keys.key == nil && !s.failed)
        let key = AIKey(keys: keys, usage: usage)
        #expect(
            ImageRenderer(content: SettingsView(settings: s, key: key).frame(width: 390, height: 844)).cgImage != nil)
    }

    @Test func failuresAreReportedNotSwallowed() async {
        let s = DataSettings(setups: setups, logs: BrokenLogs(), programs: programs, usage: usage, erased: {})
        await #expect(throws: BrokenLogs.Broken.self) { try await s.export() }
        await s.deleteAll()
        #expect(s.failed)
    }

    @Test func theShareSheetGetsTheExportAsJSON() async throws {
        await setups.save(setup)
        let data = try await ExportFile(settings: settings()).exported(as: .json)
        #expect(String(decoding: data, as: UTF8.self).contains("\"minutesPerSession\" : 30"))
    }

    @Test func viewDeletesAfterConfirmingAndCanCancel() async {
        var erased = 0
        let s = settings { erased += 1 }
        let view = SettingsView(settings: s)
        await s.askToDelete()
        await s.cancelDelete()
        #expect(!s.confirmingDelete)
        view.delete()
        await wait { erased == 0 }
        #expect(erased == 1)
        let broken = DataSettings(setups: setups, logs: BrokenLogs(), programs: programs, usage: usage, erased: {})
        await broken.deleteAll()
        #expect(ImageRenderer(content: SettingsView(settings: broken).frame(width: 390, height: 844)).cgImage != nil)
    }

    @Test func renders() async {
        let s = settings()
        #expect(ImageRenderer(content: SettingsView(settings: s).frame(width: 390, height: 844)).cgImage != nil)
        await s.askToDelete()
        #expect(ImageRenderer(content: SettingsView(settings: s).frame(width: 390, height: 844)).cgImage != nil)
    }
}
