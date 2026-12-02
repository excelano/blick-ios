// WidgetTokenProvider.swift
// BlickWidget
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickGraph
import BlickKit
import Foundation
import MSAL

/// Supplies a Graph token to `GraphCore` from inside the widget extension.
/// On iOS 18+ an interactive-widget intent runs in the extension, not the app,
/// so the extension acquires its own token silently from the shared MSAL
/// keychain cache. The token never leaves the device — this is the same cache
/// the app filled when the user signed in there.
///
/// MSAL caches the access token until expiry, so each `graphAccessToken()`
/// call hits that cache rather than the network. Holding no mutable state
/// ourselves keeps the provider trivially Sendable.
final class WidgetTokenProvider: GraphTokenProvider {
    private let account: Account?

    init(account: Account) {
        self.account = account
    }

    init() {
        account = nil
    }

    func graphAccessToken() async throws -> String {
        let config = account.map { (clientID: $0.clientID, authority: $0.authority) } ?? legacyRegistration()
        guard let authorityURL = URL(string: config.authority) else {
            throw WidgetTokenError.notConfigured
        }
        let authority = try MSALAADAuthority(url: authorityURL)
        // redirectUri nil → MSAL derives the extension's own default,
        // msauth.com.excelano.checkin.CheckInWidget://auth. MSAL locks that
        // msauth.<bundle_id> format to the running bundle, so the extension
        // can't reuse the app's URI; its own must be registered in Entra or
        // silent token refresh fails (AADSTS50011). Pin the shared cache group.
        let msalConfig = MSALPublicClientApplicationConfig(
            clientId: config.clientID,
            redirectUri: nil,
            authority: authority
        )
        msalConfig.cacheConfig.keychainSharingGroup = "com.microsoft.adalcache"
        let app = try MSALPublicClientApplication(configuration: msalConfig)
        let msalAccounts = try app.allAccounts()
        let msalAccount = if let account {
            msalAccounts.first { $0.homeAccountId?.identifier == account.homeAccountID }
        } else {
            msalAccounts.first
        }
        guard let msalAccount else {
            throw WidgetTokenError.needsSignIn
        }
        let params = MSALSilentTokenParameters(scopes: GraphScopes.all, account: msalAccount)
        do {
            return try await app.acquireTokenSilent(with: params).accessToken
        } catch let error as NSError where error.domain == MSALErrorDomain
            && error.code == MSALError.interactionRequired.rawValue {
            throw WidgetTokenError.needsSignIn
        }
    }
}

enum WidgetTokenError: Error {
    case notConfigured
    case needsSignIn
}

func legacyRegistration() -> (clientID: String, authority: String) {
    let defaults = UserDefaults(suiteName: BlickSnapshot.appGroupIdentifier)
    let clientID = defaults?.string(forKey: BlickSnapshot.effectiveClientIDKey)
        ?? PublishedConfig.clientID
    let authority = defaults?.string(forKey: BlickSnapshot.effectiveAuthorityKey)
        ?? PublishedConfig.authority
    return (clientID, authority)
}
