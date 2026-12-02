// Account.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

public struct Account: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let clientID: String
    public let authority: String
    public let homeAccountID: String
    public let address: String
    public let displayName: String

    public init(
        id: String, clientID: String, authority: String,
        homeAccountID: String, address: String, displayName: String
    ) {
        self.id = id
        self.clientID = clientID
        self.authority = authority
        self.homeAccountID = homeAccountID
        self.address = address
        self.displayName = displayName
    }

    public var isCustomRegistration: Bool {
        clientID != PublishedConfig.clientID || authority != PublishedConfig.authority
    }
}

/// The signed-in accounts, in the order the user added them, shared through
/// the app group so the widget extension and watch relay read the same list.
public struct AccountsStore: Sendable {
    private let suite: String

    public init(suite: String = BlickSnapshot.appGroupIdentifier) {
        self.suite = suite
    }

    private static let key = "accounts"
    private static let unreadableBackupKey = "accounts.unreadable"

    public enum Contents: Equatable, Sendable {
        case absent
        case accounts([Account])
        case unreadable
    }

    public enum AddReadiness: Equatable, Sendable {
        case ready([Account])
        case locked
    }

    public func prepareToAdd(protectedDataAvailable: Bool) -> AddReadiness {
        guard protectedDataAvailable, let defaults = UserDefaults(suiteName: suite) else { return .locked }
        switch read() {
        case .absent:
            return .ready([])
        case .accounts(let accounts):
            return .ready(accounts)
        case .unreadable:
            defaults.set(defaults.object(forKey: Self.key), forKey: Self.unreadableBackupKey)
            defaults.removeObject(forKey: Self.key)
            return .ready([])
        }
    }

    public func read() -> Contents {
        guard let data = UserDefaults(suiteName: suite)?.object(forKey: Self.key) else { return .absent }
        guard let data = data as? Data, let accounts = try? JSONDecoder().decode([Account].self, from: data) else {
            return .unreadable
        }
        return .accounts(accounts)
    }

    public func load() -> [Account] {
        guard case .accounts(let accounts) = read() else { return [] }
        return accounts
    }

    @discardableResult
    public func save(_ accounts: [Account]) -> Bool {
        guard read() != .unreadable, let data = try? JSONEncoder().encode(accounts),
              let defaults = UserDefaults(suiteName: suite) else { return false }
        defaults.set(data, forKey: Self.key)
        return true
    }
}

public enum AccountLabel {
    /// The address domain without its last label, or the full address when
    /// another account in `all` has the same short name.
    public static func shortName(for account: Account, among all: [Account]) -> String {
        let short = shortName(of: account.address)
        let collides = all.contains {
            $0.id != account.id && shortName(of: $0.address).caseInsensitiveCompare(short) == .orderedSame
        }
        return collides ? account.address : short
    }

    private static func shortName(of address: String) -> String {
        let domain = address.split(separator: "@", omittingEmptySubsequences: false).last.map(String.init) ?? address
        let labels = domain.split(separator: ".")
        guard labels.count > 1 else { return domain }
        return labels.dropLast().joined(separator: ".")
    }
}

/// How the registration fields a user enters map to what MSAL is given;
/// blank means the published registration.
public enum AccountRegistration {
    public static func authority(tenantID: String) -> String {
        let tenant = tenantID.trimmingCharacters(in: .whitespacesAndNewlines)
        return tenant.isEmpty ? PublishedConfig.authority : "https://login.microsoftonline.com/\(tenant)"
    }

    public static func clientID(_ entered: String) -> String {
        let trimmed = entered.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? PublishedConfig.clientID : trimmed
    }
}
