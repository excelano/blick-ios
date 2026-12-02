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
        defaults.set("late", forKey: "starredSenders")
        var called = false
        let second = SingleAccountUpgrade.run(existing: { called = true; return account }, suite: suite, standard: standard)
        #expect(second == nil)
        #expect(!called)
        #expect(AccountsStore(suite: suite).load() == [account])
        #expect(defaults.string(forKey: AccountKeys.key("starredSenders", account: "a1")) == "legacy-starredSenders")
    }
}
