// SingleAccountUpgradeTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickKit

struct SingleAccountUpgradeTests {
    private let suite = "com.excelano.blick.tests.upgrade.\(UUID().uuidString)"
    private let standardSuite = "com.excelano.blick.tests.upgrade.standard.\(UUID().uuidString)"

    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private var standard: UserDefaults { UserDefaults(suiteName: standardSuite)! }

    private let account = Account(
        id: "a1", clientID: "client", authority: "https://login.microsoftonline.com/organizations",
        homeAccountID: "home", address: "david@contoso.com", displayName: "David"
    )

    private func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        standard.removePersistentDomain(forName: standardSuite)
    }

    private func seedLegacyKeys() {
        for key in AccountKeys.accountScopedKeys { defaults.set("legacy-\(key)", forKey: key) }
        standard.set("custom-client", forKey: "customClientID")
        standard.set("custom-tenant", forKey: "customTenantID")
    }

    @Test func movesEveryScopedKey() {
        defer { tearDown() }
        seedLegacyKeys()
        let created = SingleAccountUpgrade.run(existing: { account }, suite: suite, standard: standard)
        #expect(created == account)
        #expect(AccountsStore(suite: suite).load() == [account])
        for key in AccountKeys.accountScopedKeys {
            #expect(defaults.string(forKey: AccountKeys.key(key, account: "a1")) == "legacy-\(key)")
            #expect(defaults.object(forKey: key) == nil)
        }
        #expect(standard.object(forKey: "customClientID") == nil)
        #expect(standard.object(forKey: "customTenantID") == nil)
    }

    @Test func noCachedAccountDoesNothing() {
        defer { tearDown() }
        seedLegacyKeys()
        let created = SingleAccountUpgrade.run(existing: { nil }, suite: suite, standard: standard)
        #expect(created == nil)
        #expect(AccountsStore(suite: suite).load().isEmpty)
        for key in AccountKeys.accountScopedKeys {
            #expect(defaults.string(forKey: key) == "legacy-\(key)")
        }
        #expect(standard.string(forKey: "customClientID") == "custom-client")
    }

    @Test func interruptedAfterSaveFinishesWithoutSecondAccount() {
        defer { tearDown() }
        seedLegacyKeys()
        AccountsStore(suite: suite).save([account])
        for key in AccountKeys.accountScopedKeys {
            defaults.set("legacy-\(key)", forKey: AccountKeys.key(key, account: "a1"))
        }
        var called = false
        let created = SingleAccountUpgrade.run(existing: { called = true; return nil }, suite: suite, standard: standard)
        #expect(created == nil)
        #expect(!called)
        #expect(AccountsStore(suite: suite).load() == [account])
        for key in AccountKeys.accountScopedKeys { #expect(defaults.object(forKey: key) == nil) }
        #expect(standard.object(forKey: "customClientID") == nil)
        #expect(standard.object(forKey: "customTenantID") == nil)
    }

    @Test func doesNotOverwriteNewerNamespacedValue() {
        defer { tearDown() }
        seedLegacyKeys()
        defaults.set("newer", forKey: AccountKeys.key("starredSenders", account: "a1"))
        _ = SingleAccountUpgrade.run(existing: { account }, suite: suite, standard: standard)
        #expect(defaults.string(forKey: AccountKeys.key("starredSenders", account: "a1")) == "newer")
        #expect(defaults.object(forKey: "starredSenders") == nil)
    }

    @Test func runsOnceOnly() {
        defer { tearDown() }
        seedLegacyKeys()
        _ = SingleAccountUpgrade.run(existing: { account }, suite: suite, standard: standard)
        #expect(defaults.object(forKey: "starredSenders") == nil)
        defaults.set("late", forKey: "starredSenders")
        var called = false
        let second = SingleAccountUpgrade.run(existing: { called = true; return account }, suite: suite, standard: standard)
        #expect(second == nil)
        #expect(!called)
        #expect(AccountsStore(suite: suite).load() == [account])
        #expect(defaults.string(forKey: AccountKeys.key("starredSenders", account: "a1")) == "legacy-starredSenders")
        #expect(defaults.object(forKey: "starredSenders") == nil)
    }

    @Test func resumeKeepsALegacyKeyThatWasNeverCopied() {
        defer { tearDown() }
        seedLegacyKeys()
        AccountsStore(suite: suite).save([account])
        let copied = AccountKeys.accountScopedKeys.dropFirst()
        for key in copied {
            defaults.set("legacy-\(key)", forKey: AccountKeys.key(key, account: "a1"))
        }
        let uncopied = AccountKeys.accountScopedKeys[0]
        _ = SingleAccountUpgrade.run(existing: { nil }, suite: suite, standard: standard)
        #expect(defaults.string(forKey: uncopied) == "legacy-\(uncopied)")
        #expect(defaults.object(forKey: AccountKeys.key(uncopied, account: "a1")) == nil)
        for key in copied { #expect(defaults.object(forKey: key) == nil) }
    }

    @Test func unreadableListIsLeftAlone() {
        defer { tearDown() }
        seedLegacyKeys()
        let garbage = Data("not json".utf8)
        defaults.set(garbage, forKey: "accounts")
        var called = false
        let created = SingleAccountUpgrade.run(existing: { called = true; return account }, suite: suite, standard: standard)
        #expect(created == nil)
        #expect(!called)
        #expect(defaults.data(forKey: "accounts") == garbage)
        for key in AccountKeys.accountScopedKeys {
            #expect(defaults.string(forKey: key) == "legacy-\(key)")
        }
        #expect(standard.string(forKey: "customClientID") == "custom-client")
    }

    @Test func removesTheWidgetRegistrationOnceAnAccountExists() {
        defer { tearDown() }
        defaults.set("custom-client", forKey: BlickSnapshot.effectiveClientIDKey)
        defaults.set("https://login.microsoftonline.com/t1", forKey: BlickSnapshot.effectiveAuthorityKey)
        _ = SingleAccountUpgrade.run(existing: { account }, suite: suite, standard: standard)
        #expect(defaults.object(forKey: BlickSnapshot.effectiveClientIDKey) == nil)
        #expect(defaults.object(forKey: BlickSnapshot.effectiveAuthorityKey) == nil)
    }

    @Test func keepsTheWidgetRegistrationWithoutAnAccount() {
        defer { tearDown() }
        defaults.set("custom-client", forKey: BlickSnapshot.effectiveClientIDKey)
        _ = SingleAccountUpgrade.run(existing: { nil }, suite: suite, standard: standard)
        #expect(defaults.string(forKey: BlickSnapshot.effectiveClientIDKey) == "custom-client")
    }
}
