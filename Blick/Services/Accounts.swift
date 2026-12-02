// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import MSAL
import os
import UIKit
import BlickGraph
import BlickKit

@MainActor @Observable
final class Accounts {
    private(set) var accounts: [Account] = []
    private(set) var sessions: [String: AccountSession] = [:]

    @ObservationIgnored private var msalApps: [String: MSALPublicClientApplication] = [:]
    private let store = AccountsStore()
    private let logger = Logger(subsystem: "com.excelano.checkin", category: "auth")
    #if DEBUG
    @ObservationIgnored private var isDemo = false
    #endif

    private init() {}

    static func load() -> Accounts {
        #if DEBUG
        if DemoMode.isActive { return demo() }
        #endif
        let loaded = Accounts()
        loaded.loadStored()
        return loaded
    }

    func reloadIfEmpty() {
        #if DEBUG
        if isDemo { return }
        #endif
        guard accounts.isEmpty else { return }
        loadStored()
    }

    private func loadStored() {
        if UIApplication.shared.isProtectedDataAvailable {
            let legacyClientID = Constants.effectiveClientID
            let legacyAuthority = Constants.effectiveAuthority
            SingleAccountUpgrade.run(existing: {
                cachedAccount(clientID: legacyClientID, authority: legacyAuthority)
            })
        }
        adopt(store.load())
        if let first = accounts.first {
            let knownAccountIDs = Set(accounts.map(\.id))
            Task { @MainActor in
                await EmailReminders.adoptLegacy(accountID: first.id)
                await MeetingNotifications.clearLegacy(knownAccountIDs: knownAccountIDs)
                await MessageNotifications.clearLegacy(knownAccountIDs: knownAccountIDs)
            }
        }
    }

    private func adopt(_ stored: [Account]) {
        guard stored != accounts else { return }
        let ids = Set(stored.map(\.id))
        for id in sessions.keys where !ids.contains(id) {
            sessions[id] = nil
        }
        for account in stored where sessions[account.id] == nil {
            openSession(for: account)
        }
        accounts = stored
    }

    #if DEBUG
    private static func demo() -> Accounts {
        let demo = Accounts()
        demo.isDemo = true
        demo.accounts = DemoData.accounts
        for account in demo.accounts {
            demo.sessions[account.id] = AccountSession(demoAccount: account)
        }
        return demo
    }
    #endif

    func add(clientID: String, tenantID: String) async throws -> Account {
        #if DEBUG
        if isDemo { throw AuthError.demoMode }
        #endif
        let clientID = AccountRegistration.clientID(clientID)
        let authority = AccountRegistration.authority(tenantID: tenantID)
        let app = try msalApp(clientID: clientID, authority: authority)
        let result = try await app.acquireTokenInteractively(loginHint: nil, promptType: .selectAccount)
        guard let homeAccountID = result.account.homeAccountId?.identifier else {
            throw AuthError.notAuthenticated
        }

        switch store.prepareToAdd(protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable) {
        case .ready(let stored): adopt(stored)
        case .locked: throw AuthError.accountsLocked
        }

        if let existing = accounts.first(where: { $0.homeAccountID == homeAccountID }) {
            if existing.clientID == clientID {
                sessions[existing.id]?.noteSignedIn()
            } else {
                removeQuietly(result.account, from: app)
            }
            throw AuthError.alreadyAdded
        }

        let me: UserResponse
        do {
            me = try await GraphCore(tokenProvider: IssuedToken(value: result.accessToken))
                .get("/me", query: ["$select": "id,displayName,mail,userPrincipalName"])
        } catch {
            removeQuietly(result.account, from: app)
            throw error
        }

        let account = Account(
            id: UUID().uuidString.lowercased(),
            clientID: clientID,
            authority: authority,
            homeAccountID: homeAccountID,
            address: [me.mail, me.userPrincipalName, result.account.username]
                .compactMap { $0 }.first { !$0.isEmpty } ?? "",
            displayName: me.displayName ?? ""
        )
        guard store.save(accounts + [account]) else { throw AuthError.accountsLocked }
        accounts.append(account)
        UserDefaults.standard.removeObject(forKey: AppStorageKey.customClientID)
        UserDefaults.standard.removeObject(forKey: AppStorageKey.customTenantID)
        openSession(for: account)
        return account
    }

    func remove(_ id: String) {
        sessions[id]?.remove()
        sessions[id] = nil
        accounts.removeAll { $0.id == id }
        #if DEBUG
        if isDemo { return }
        #endif
        store.save(accounts)
    }

    func updateProfile(_ id: String, address: String, displayName: String) {
        #if DEBUG
        if isDemo { return }
        #endif
        guard !address.isEmpty, let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        let current = accounts[index]
        let name = displayName.isEmpty ? current.displayName : displayName
        guard current.address != address || current.displayName != name else { return }
        var updated = accounts
        updated[index] = Account(
            id: current.id, clientID: current.clientID, authority: current.authority,
            homeAccountID: current.homeAccountID, address: address, displayName: name
        )
        guard store.save(updated) else { return }
        accounts = updated
    }

    func label(for id: String) -> String {
        guard let account = accounts.first(where: { $0.id == id }) else { return "" }
        return AccountLabel.shortName(for: account, among: accounts)
    }

    private func openSession(for account: Account) {
        do {
            let app = try msalApp(clientID: account.clientID, authority: account.authority)
            sessions[account.id] = AccountSession(account: account, msalApp: app) { [weak self] homeAccountID in
                self?.accounts.contains {
                    $0.homeAccountID == homeAccountID && $0.clientID == account.clientID
                } ?? false
            }
        } catch {
            logger.error("MSAL configuration failed for an account: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func cachedAccount(clientID: String, authority: String) -> Account? {
        guard let app = try? msalApp(clientID: clientID, authority: authority),
              let msalAccount = try? app.allAccounts().first,
              let homeAccountID = msalAccount.homeAccountId?.identifier else {
            return nil
        }
        return Account(
            id: UUID().uuidString.lowercased(),
            clientID: clientID,
            authority: authority,
            homeAccountID: homeAccountID,
            address: msalAccount.username ?? "",
            displayName: msalAccount.accountClaims?["name"] as? String ?? ""
        )
    }

    private func msalApp(clientID: String, authority: String) throws -> MSALPublicClientApplication {
        let key = "\(clientID)|\(authority)"
        if let app = msalApps[key] { return app }
        guard let authorityURL = URL(string: authority) else { throw AuthError.invalidAuthority }
        let config = MSALPublicClientApplicationConfig(
            clientId: clientID,
            redirectUri: Constants.redirectURI,
            authority: try MSALAADAuthority(url: authorityURL)
        )
        config.cacheConfig.keychainSharingGroup = Constants.keychainSharingGroup
        let app = try MSALPublicClientApplication(configuration: config)
        msalApps[key] = app
        return app
    }

    private func removeQuietly(_ msalAccount: MSALAccount, from app: MSALPublicClientApplication) {
        do {
            try app.remove(msalAccount)
        } catch {
            logger.error("MSAL remove(account) failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

private struct IssuedToken: GraphTokenProvider {
    let value: String

    func graphAccessToken() async throws -> String { value }
}
