// AccountTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickKit

struct AccountTests {
    private func account(
        id: String = "1",
        address: String = "david@contoso.com",
        clientID: String = PublishedConfig.clientID,
        authority: String = PublishedConfig.authority
    ) -> Account {
        Account(
            id: id, clientID: clientID, authority: authority,
            homeAccountID: "home-\(id)", address: address, displayName: "Name \(id)"
        )
    }

    @Test func shortNameDropsLastLabel() {
        let a = account(address: "david@contoso.com")
        #expect(AccountLabel.shortName(for: a, among: [a]) == "contoso")
        let b = account(address: "d@fabrikam.co.uk")
        #expect(AccountLabel.shortName(for: b, among: [b]) == "fabrikam.co")
    }

    @Test func shortNameFallsBackToAddressOnCollision() {
        let a = account(id: "1", address: "d@contoso.com"), b = account(id: "2", address: "d@contoso.org")
        #expect(AccountLabel.shortName(for: a, among: [a, b]) == "d@contoso.com")
        #expect(AccountLabel.shortName(for: b, among: [a, b]) == "d@contoso.org")
    }

    @Test func shortNameIgnoresOtherAccountsWithDifferentNames() {
        let a = account(id: "1", address: "d@contoso.com"), b = account(id: "2", address: "d@fabrikam.com")
        #expect(AccountLabel.shortName(for: a, among: [a, b]) == "contoso")
    }

    @Test func shortNameOfSingleLabelDomainIsThatDomain() {
        let a = account(address: "d@localhost")
        #expect(AccountLabel.shortName(for: a, among: [a]) == "localhost")
    }

    @Test func shortNameOfAnAddressWithoutAnAtSign() {
        let a = account(address: "contoso.com")
        #expect(AccountLabel.shortName(for: a, among: [a]) == "contoso")
        let b = account(address: "david")
        #expect(AccountLabel.shortName(for: b, among: [b]) == "david")
    }

    @Test func storeRoundTripsInOrder() {
        let suite = "test.\(UUID())"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = AccountsStore(suite: suite)
        #expect(store.load() == [])
        let a = account(id: "1"), b = account(id: "2", address: "x@fabrikam.com")
        store.save([b, a])
        #expect(store.load() == [b, a])
    }

    @Test func storeTellsAbsentFromUnreadable() {
        let suite = "test.\(UUID())"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = AccountsStore(suite: suite)
        #expect(store.read() == .absent)
        UserDefaults(suiteName: suite)!.set(Data("not json".utf8), forKey: "accounts")
        #expect(store.read() == .unreadable)
        #expect(store.load() == [])
    }

    @Test func storeNeverSavesOverAnUnreadableList() {
        let suite = "test.\(UUID())"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = AccountsStore(suite: suite)
        let garbage = Data("not json".utf8)
        UserDefaults(suiteName: suite)!.set(garbage, forKey: "accounts")
        #expect(!store.save([account()]))
        #expect(UserDefaults(suiteName: suite)!.data(forKey: "accounts") == garbage)
    }

    @Test func storeSavesOverAReadableList() {
        let suite = "test.\(UUID())"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = AccountsStore(suite: suite)
        let a = account(id: "1"), b = account(id: "2", address: "x@fabrikam.com")
        #expect(store.save([a]))
        #expect(store.save([a, b]))
        #expect(store.read() == .accounts([a, b]))
    }

    @Test func addingOverAnUnreadableListBacksItUpAndStartsANewOne() {
        let suite = "test.\(UUID())"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = AccountsStore(suite: suite)
        let garbage = Data("not json".utf8)
        UserDefaults(suiteName: suite)!.set(garbage, forKey: "accounts")
        #expect(store.prepareToAdd(protectedDataAvailable: true) == .ready([]))
        #expect(UserDefaults(suiteName: suite)!.data(forKey: "accounts.unreadable") == garbage)
        #expect(store.save([account()]))
        #expect(store.read() == .accounts([account()]))
    }

    @Test func addingWhileLockedRefusesAndLeavesTheList() {
        let suite = "test.\(UUID())"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = AccountsStore(suite: suite)
        let garbage = Data("not json".utf8)
        UserDefaults(suiteName: suite)!.set(garbage, forKey: "accounts")
        #expect(store.prepareToAdd(protectedDataAvailable: false) == .locked)
        #expect(UserDefaults(suiteName: suite)!.data(forKey: "accounts") == garbage)
        #expect(UserDefaults(suiteName: suite)!.object(forKey: "accounts.unreadable") == nil)
        #expect(!store.save([account()]))
    }

    @Test func addingOverAReadableListKeepsIt() {
        let suite = "test.\(UUID())"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = AccountsStore(suite: suite)
        #expect(store.prepareToAdd(protectedDataAvailable: true) == .ready([]))
        store.save([account()])
        #expect(store.prepareToAdd(protectedDataAvailable: true) == .ready([account()]))
        #expect(UserDefaults(suiteName: suite)!.object(forKey: "accounts.unreadable") == nil)
    }

    @Test func blankRegistrationFieldsMeanPublished() {
        #expect(AccountRegistration.clientID("  ") == PublishedConfig.clientID)
        #expect(AccountRegistration.clientID(" abc \n") == "abc")
        #expect(AccountRegistration.authority(tenantID: "") == PublishedConfig.authority)
        #expect(AccountRegistration.authority(tenantID: " \t ") == PublishedConfig.authority)
        #expect(AccountRegistration.authority(tenantID: "t1") == "https://login.microsoftonline.com/t1")
    }

    @Test func customRegistrationDetected() {
        #expect(!account().isCustomRegistration)
        #expect(account(clientID: "other").isCustomRegistration)
        #expect(account(authority: "https://login.microsoftonline.com/t1").isCustomRegistration)
    }
}
