import Domain
import Foundation
import Platform
import SwiftUI
import Testing

@testable import Features

@MainActor
struct AIKeyTests {
    let usage = FakeUsage()

    func render(_ key: AIKey) -> Bool {
        ImageRenderer(content: AIKeyView(key: key).frame(width: 390, height: 600)).cgImage != nil
    }

    @Test func savesOnlySomethingShapedLikeAnAnthropicKeyThenHidesIt() async {
        let keys = FakeKeys()
        let key = AIKey(keys: keys, usage: usage)
        #expect(!key.saved && !key.canSave && render(key))
        key.draft = "hello"
        await key.save()
        #expect(key.problem == .notAKey && keys.key == nil && key.draft.isEmpty && render(key))
        key.draft = "  sk-ant-api03-abcdefghijklmnop \n"
        #expect(key.canSave)
        await key.save()
        #expect(key.saved && key.problem == nil && keys.key == "sk-ant-api03-abcdefghijklmnop" && key.draft.isEmpty)
        #expect(render(key) && AIKey(keys: keys, usage: usage).saved)
        await key.remove()
        #expect(!key.saved && keys.key == nil)
        let events = await usage.events
        #expect(events == [.aiKeySaved, .aiKeyRemoved])
    }

    @Test func aKeychainFailureSaysSo() async {
        let keys = FakeKeys("sk-ant-api03-abcdefghijklmnop")
        let key = AIKey(keys: keys, usage: usage)
        keys.broken = true
        await key.remove()
        #expect(key.saved && key.problem == .unsaved && render(key))
        key.draft = "sk-ant-api03-abcdefghijklmnop"
        await key.save()
        #expect(key.problem == .unsaved)
        #expect(!AIKey(keys: keys, usage: usage).saved)
        #expect(AIKeyView.message(.notAKey).contains("sk-ant-") && !AIKeyView.message(.unsaved).isEmpty)
    }

    @Test func viewButtonsReachTheModel() async {
        let keys = FakeKeys("sk-ant-api03-abcdefghijklmnop")
        let key = AIKey(keys: keys, usage: usage)
        AIKeyView(key: key).run(key.remove)()
        for _ in 0..<100 where key.saved { await Task.yield() }
        #expect(!key.saved)
    }
}
