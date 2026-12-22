import Domain
import Foundation
import Observation

/// The AI provider step (Settings): an Anthropic key, kept only in this phone's Keychain, lets research run in the app.
/// Without one, research goes through the Claude app. The key is never shown again once saved.
@MainActor @Observable
public final class AIKey {
    public enum Problem: Equatable { case notAKey, unsaved }

    public private(set) var saved: Bool
    public var draft = ""
    public private(set) var problem: Problem?
    let keys: any KeyStore
    let usage: any UsageCounter

    public init(keys: any KeyStore, usage: any UsageCounter) {
        self.keys = keys
        self.usage = usage
        saved = ((try? keys.load()) ?? nil) != nil
    }

    /// Everything on the phone was erased, the key too.
    func erased() {
        saved = false
        draft = ""
        problem = nil
    }

    public var canSave: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Anthropic keys start "sk-ant-"; anything else is refused before it's stored.
    public func save() async {
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        guard key.hasPrefix("sk-ant-"), key.count > 20 else {
            problem = .notAKey
            return
        }
        do {
            try keys.save(key)
            saved = true
            problem = nil
            await usage.record(.aiKeySaved)
        } catch {
            problem = .unsaved
        }
    }

    public func remove() async {
        do {
            try keys.delete()
            saved = false
            problem = nil
            await usage.record(.aiKeyRemoved)
        } catch {
            problem = .unsaved
        }
    }
}
