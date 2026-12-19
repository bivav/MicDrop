import Foundation
import Security
import Testing
@testable import DictationCore

struct KeychainStoreTests {
    private func makeStore() -> KeychainStore {
        KeychainStore(service: "com.bivav.dictation.tests.\(UUID().uuidString)", accessGroup: nil)
    }

    @Test func writeThenReadReturnsValue() throws {
        let store = makeStore()
        defer { try? store.delete() }
        try store.write("sk-test-1234567890abcdef")
        #expect(try store.read() == "sk-test-1234567890abcdef")
    }

    @Test func writeTwiceUpdates() throws {
        let store = makeStore()
        defer { try? store.delete() }
        try store.write("sk-first-1234567890abcdef")
        try store.write("sk-second-1234567890abcdef")
        #expect(try store.read() == "sk-second-1234567890abcdef")
    }

    @Test func deleteThenReadIsNil() throws {
        let store = makeStore()
        try store.write("sk-test-1234567890abcdef")
        try store.delete()
        #expect(try store.read() == nil)
    }

    @Test func deleteWhenAbsentDoesNotThrow() throws {
        try makeStore().delete()
    }

    @Test func itemIsThisDeviceOnlyAndNotSynchronizable() {
        let attrs = KeychainStore.addAttributes(
            value: "sk-test-1234567890abcdef", service: "svc", account: "acct", accessGroup: nil)
        #expect(attrs[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        #expect(attrs[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(attrs[kSecClass as String] as? String == kSecClassGenericPassword as String)
        #expect(attrs[kSecAttrAccessGroup as String] == nil)
    }

    @Test func updateAlsoSetsThisDeviceOnlyAccessibility() {
        let attrs = KeychainStore.updateAttributes(value: "sk-test-1234567890abcdef")
        #expect(attrs[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        #expect(attrs[kSecValueData as String] as? Data == Data("sk-test-1234567890abcdef".utf8))
    }

    @Test func accessGroupAddedOnlyWhenPresent() {
        let q = KeychainStore.baseQuery(service: "s", account: "a", accessGroup: "grp")
        #expect(q[kSecAttrAccessGroup as String] as? String == "grp")
    }

    @Test func normalizedTrimsAndValidates() {
        #expect(APIKeyFormat.normalized(" sk-abcdefghijklmnopqrst\n") == "sk-abcdefghijklmnopqrst")
        #expect(APIKeyFormat.normalized("hello") == nil)
        #expect(APIKeyFormat.normalized("sk-short") == nil)
    }

    @Test func maskedShowsLastFour() {
        #expect(APIKeyFormat.masked("sk-proj-abcdefghWXYZ") == "sk-…WXYZ")
    }
}
