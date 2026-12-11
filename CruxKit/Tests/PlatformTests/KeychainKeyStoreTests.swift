import Foundation
import Security
import Testing

@testable import Platform

final class FakeKeychain: @unchecked Sendable {
    let lock = NSLock()
    var stored: Data?
    var log: [String] = []
    var lastAdd: [String: Any] = [:]
    var failAdd: OSStatus?
    var failCopy: OSStatus?
    var failDelete: OSStatus?

    var calls: KeychainKeyStore.Calls {
        .init(
            add: { item in
                self.lock.withLock {
                    self.log.append("add")
                    self.lastAdd = item
                    if let s = self.failAdd { return s }
                    self.stored = item[kSecValueData as String] as? Data
                    return errSecSuccess
                }
            },
            copy: { _ in
                self.lock.withLock {
                    if let s = self.failCopy { return (s, nil) }
                    return self.stored.map { (errSecSuccess, $0) } ?? (errSecItemNotFound, nil)
                }
            },
            delete: { _ in
                self.lock.withLock {
                    self.log.append("delete")
                    if let s = self.failDelete { return s }
                    defer { self.stored = nil }
                    return self.stored == nil ? errSecItemNotFound : errSecSuccess
                }
            }
        )
    }
}

struct KeychainKeyStoreTests {
    let fake = FakeKeychain()
    var store: KeychainKeyStore { KeychainKeyStore(account: "anthropic", calls: fake.calls) }

    @Test func savesDeviceOnlyAndLoads() throws {
        try store.save("sk-test")
        #expect(try store.load() == "sk-test")
        #expect(fake.log == ["delete", "add"])
        #expect(
            fake.lastAdd[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                as String)
        #expect(fake.lastAdd[kSecAttrService as String] as? String == "crux.ai-key")
        #expect(fake.lastAdd[kSecAttrAccount as String] as? String == "anthropic")
    }

    @Test func missingKeyLoadsNil() throws {
        #expect(try store.load() == nil)
        try store.delete()
    }

    @Test func deleteRemoves() throws {
        try store.save("k")
        try store.delete()
        #expect(try store.load() == nil)
    }

    @Test func failuresThrowStatus() {
        fake.failAdd = errSecDuplicateItem
        #expect(throws: KeychainError(status: errSecDuplicateItem)) { try store.save("k") }
        fake.failCopy = errSecInteractionNotAllowed
        #expect(throws: KeychainError(status: errSecInteractionNotAllowed)) { try store.load() }
        fake.failDelete = errSecAuthFailed
        #expect(throws: KeychainError(status: errSecAuthFailed)) { try store.delete() }
    }

    @Test func publicInitUsesSystemKeychain() {
        #expect(KeychainKeyStore(account: "a").account == "a")
    }
}
