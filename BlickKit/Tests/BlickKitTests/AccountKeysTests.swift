// AccountKeysTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickKit

struct AccountKeysTests {
    private let suite = "com.excelano.blick.tests.accountkeys.\(UUID().uuidString)"

    private func tearDown() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    @Test func keyNamespacesByAccount() {
        #expect(AccountKeys.key("starredSenders", account: "a1") == "account.a1.starredSenders")
        #expect(AccountKeys.key("starredSenders", account: nil) == "starredSenders")
    }

    @Test func accountScopedKeysListsEveryStoreKey() {
        #expect(AccountKeys.accountScopedKeys == [
            "starredSenders", "preferredPresence", "preferredPresenceExpiry",
            "focusPresence", "automaticPresenceExpiry", "newMessageTracker",
        ])
    }

    @Test func starredSendersDoNotCrossAccounts() {
        defer { tearDown() }
        let a = StarredSenderStore(suite: suite, account: "a")
        let b = StarredSenderStore(suite: suite, account: "b")
        a.star(StarredSender(displayName: "Ada", address: "ada@example.com"))
        #expect(a.isStarred(address: "ada@example.com"))
        #expect(!b.isStarred(address: "ada@example.com"))
        #expect(b.all().isEmpty)
    }

    @Test func preferredPresenceDoesNotCrossAccounts() {
        defer { tearDown() }
        let a = PreferredPresenceStore(suite: suite, account: "a")
        let b = PreferredPresenceStore(suite: suite, account: "b")
        a.pin(.busy)
        #expect(a.current() != nil)
        #expect(b.current() == nil)
    }

    @Test func automaticPresenceDoesNotCrossAccounts() {
        defer { tearDown() }
        let a = AutomaticPresenceStore(suite: suite, account: "a")
        let b = AutomaticPresenceStore(suite: suite, account: "b")
        let expiry = Date(timeIntervalSince1970: 1_800_000_000)
        a.setFocusPresence(.doNotDisturb)
        a.setAutomaticExpiry(expiry)
        #expect(a.focusPresence == .doNotDisturb)
        #expect(a.automaticExpiry == expiry)
        #expect(b.focusPresence == nil)
        #expect(b.automaticExpiry == nil)
    }

    @Test func newMessageTrackerDoesNotCrossAccounts() {
        defer { tearDown() }
        let a = NewMessageTracker(suite: suite, account: "a")
        let b = NewMessageTracker(suite: suite, account: "b")
        _ = a.record(emailIds: ["e1"], chatKeys: [])
        let first = b.record(emailIds: ["e1", "e2"], chatKeys: [])
        #expect(first.state.seeded)
        #expect(first.newEmailIds.isEmpty)
        let again = a.record(emailIds: ["e1", "e3"], chatKeys: [])
        #expect(again.newEmailIds == ["e3"])
    }

    @Test func accountScopedKeysMatchWhatTheStoresWrite() {
        defer { tearDown() }
        StarredSenderStore(suite: suite, account: "a").star(StarredSender(displayName: "Ada", address: "ada@example.com"))
        PreferredPresenceStore(suite: suite, account: "a").pin(.busy)
        let automatic = AutomaticPresenceStore(suite: suite, account: "a")
        automatic.setFocusPresence(.doNotDisturb)
        automatic.setAutomaticExpiry(Date(timeIntervalSince1970: 1_800_000_000))
        _ = NewMessageTracker(suite: suite, account: "a").record(emailIds: ["e1"], chatKeys: [])

        let prefix = "account.a."
        let written = Set(
            UserDefaults(suiteName: suite)!.dictionaryRepresentation().keys
                .filter { $0.hasPrefix(prefix) }
                .map { String($0.dropFirst(prefix.count)) }
        )
        #expect(written == Set(AccountKeys.accountScopedKeys))
    }

    @Test func nilAccountReadsLegacyKey() throws {
        defer { tearDown() }
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set(try JSONEncoder().encode([StarredSender(displayName: "Ada", address: "ada@example.com")]),
                     forKey: "starredSenders")
        defaults.set(Presence.busy.rawValue, forKey: "preferredPresence")
        defaults.set(Date().addingTimeInterval(3600), forKey: "preferredPresenceExpiry")
        defaults.set(Presence.offline.rawValue, forKey: "focusPresence")
        #expect(StarredSenderStore(suite: suite, account: nil).isStarred(address: "ada@example.com"))
        #expect(PreferredPresenceStore(suite: suite, account: nil).current()?.presence == .busy)
        #expect(AutomaticPresenceStore(suite: suite, account: nil).focusPresence == .offline)
        #expect(!StarredSenderStore(suite: suite, account: "a").isStarred(address: "ada@example.com"))
    }
}
