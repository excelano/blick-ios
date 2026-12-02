// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import MSAL
import os
import BlickKit

@MainActor @Observable
final class AccountSession {
    let account: Account
    private(set) var needsSignIn: Bool

    private let msalApp: MSALPublicClientApplication?
    private let isHeldElsewhere: (String) -> Bool
    private let logger = Logger(subsystem: "com.excelano.checkin", category: "auth")

    init(account: Account, msalApp: MSALPublicClientApplication, isHeldElsewhere: @escaping (String) -> Bool) {
        self.account = account
        self.msalApp = msalApp
        self.isHeldElsewhere = isHeldElsewhere
        needsSignIn = false
        do {
            needsSignIn = try Self.cachedAccount(account.homeAccountID, in: msalApp) == nil
        } catch {
            logger.error("MSAL account lookup failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    #if DEBUG
    init(demoAccount: Account) {
        account = demoAccount
        msalApp = nil
        isHeldElsewhere = { _ in false }
        needsSignIn = false
    }
    #endif

    var homeTenantId: String? {
        msalAccount?.homeAccountId?.tenantId
    }

    private var msalAccount: MSALAccount? {
        msalApp.flatMap { try? Self.cachedAccount(account.homeAccountID, in: $0) }
    }

    private static func cachedAccount(_ homeAccountID: String, in app: MSALPublicClientApplication) throws -> MSALAccount? {
        try app.allAccounts().first { $0.homeAccountId?.identifier == homeAccountID }
    }

    func accessToken(enableTeams: Bool) async throws -> String {
        do {
            let token = try await silentToken(enableTeams: enableTeams)
            if needsSignIn { needsSignIn = false }
            return token
        } catch AuthError.signInRequired where msalApp != nil {
            needsSignIn = true
            throw AuthError.signInRequired
        }
    }

    func silentToken(enableTeams: Bool) async throws -> String {
        guard let msalApp,
              let msalAccount = try Self.cachedAccount(account.homeAccountID, in: msalApp) else {
            throw AuthError.signInRequired
        }
        let params = MSALSilentTokenParameters(scopes: GraphScopes.scopes(enableTeams: enableTeams), account: msalAccount)
        do {
            return try await msalApp.acquireTokenSilent(with: params).accessToken
        } catch let error as NSError where error.domain == MSALErrorDomain
            && error.code == MSALError.interactionRequired.rawValue {
            throw AuthError.signInRequired
        }
    }

    func signIn() async throws {
        guard let msalApp else { throw AuthError.signInRequired }
        let result = try await msalApp.acquireTokenInteractively(loginHint: account.address, promptType: .default)
        let signedIn = result.account.homeAccountId?.identifier
        guard signedIn == account.homeAccountID else {
            if let signedIn, !isHeldElsewhere(signedIn) {
                remove(result.account)
            }
            throw AuthError.wrongAccount(address: account.address)
        }
        needsSignIn = false
    }

    func noteSignedIn() {
        needsSignIn = false
    }

    func remove() {
        guard let msalAccount else { return }
        remove(msalAccount)
    }

    private func remove(_ msalAccount: MSALAccount) {
        do {
            try msalApp?.remove(msalAccount)
        } catch {
            logger.error("MSAL remove(account) failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension MSALPublicClientApplication {
    @MainActor
    func acquireTokenInteractively(loginHint: String?, promptType: MSALPromptType) async throws -> MSALResult {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              var viewController = scene.keyWindow?.rootViewController else {
            throw AuthError.noViewController
        }
        while let presented = viewController.presentedViewController, !presented.isBeingDismissed {
            viewController = presented
        }
        let webviewParams = MSALWebviewParameters(authPresentationViewController: viewController)
        let params = MSALInteractiveTokenParameters(
            scopes: GraphScopes.scopes(enableTeams: Constants.teamsEnabled),
            webviewParameters: webviewParams
        )
        params.loginHint = loginHint
        params.promptType = promptType

        do {
            return try await acquireToken(with: params)
        } catch let error as NSError where isAdminConsentRequired(error) {
            throw AuthError.adminConsentRequired(code: adminConsentCode(error))
        }
    }
}

private func isAdminConsentRequired(_ error: NSError) -> Bool {
    guard error.domain == MSALErrorDomain else { return false }
    let description = error.localizedDescription.lowercased()
    if description.contains("aadsts65001")
        || description.contains("aadsts90094")
        || description.contains("admin consent")
        || description.contains("admin approval") {
        return true
    }
    if let oauthError = error.userInfo["MSALOAuthErrorKey"] as? String,
       oauthError.caseInsensitiveCompare("access_denied") == .orderedSame {
        return true
    }
    return false
}

private func adminConsentCode(_ error: NSError) -> String? {
    let description = error.localizedDescription
    if let match = description.range(of: #"AADSTS\d+"#, options: .regularExpression) {
        return String(description[match])
    }
    let oauthError = error.userInfo["MSALOAuthErrorKey"] as? String
    let correlationID = error.userInfo["MSALCorrelationIDKey"] as? String
    switch (oauthError, correlationID) {
    case let (oauth?, cid?):
        return "\(oauth) · correlation ID \(cid)"
    case let (oauth?, nil):
        return oauth
    case let (nil, cid?):
        return "correlation ID \(cid)"
    case (nil, nil):
        return nil
    }
}

enum AuthError: LocalizedError {
    case invalidAuthority
    case noViewController
    case notAuthenticated
    case signInRequired
    case adminConsentRequired(code: String?)
    case wrongAccount(address: String)
    case alreadyAdded
    case accountsLocked
    #if DEBUG
    case demoMode
    #endif

    var errorDescription: String? {
        switch self {
        case .invalidAuthority:
            return "Authority URL is malformed. Check the authority setting."
        case .noViewController:
            return "Could not find a view controller to present sign-in."
        case .notAuthenticated:
            return "No signed-in account. Please sign in first."
        case .signInRequired:
            return "Open Blick and sign in to use this shortcut."
        case .adminConsentRequired(let code):
            var message =
                "Your organization's Microsoft 365 settings blocked the sign-in. " +
                "This usually means an administrator needs to approve Blick before you can use it, " +
                "and it's not a problem with the app or your account.\n\n" +
                "For an email you can forward to your IT team, see [excelano.com/blick](https://excelano.com/blick/#admin-approval)."
            if let code {
                let label = code.hasPrefix("AADSTS") ? "Error code" : "Reference"
                message += "\n\n\(label): \(code)"
            }
            return message
        case .wrongAccount(let address):
            return "That sign-in was for a different account. Sign in as \(address)."
        case .alreadyAdded:
            return "That account is already added."
        case .accountsLocked:
            return "Blick couldn't read its saved accounts, so it added nothing. Unlock your iPhone and try again."
        #if DEBUG
        case .demoMode:
            return "Demo mode doesn't add accounts."
        #endif
        }
    }
}
