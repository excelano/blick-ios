// SingleAccountUpgrade.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

/// Moves a single-account install's bare App Group keys under its account.
/// The list is saved after the copies and before the deletions, so a run cut
/// short at any point finishes on the next launch without a second account.
public enum SingleAccountUpgrade {
    private static let customRegistrationKeys = ["customClientID", "customTenantID"]

    /// `existing` is called only when no account is stored yet. Returns the
    /// account it created, or nil when there was nothing to do.
    @discardableResult
    public static func run(
        existing: () -> Account?,
        suite: String = BlickSnapshot.appGroupIdentifier,
        standard: UserDefaults = .standard
    ) -> Account? {
        guard let defaults = UserDefaults(suiteName: suite) else { return nil }
        let store = AccountsStore(suite: suite)

        if let first = store.load().first {
            removeLegacyKeys(in: defaults, ifCopiedTo: first)
            removeCustomRegistration(from: standard)
            return nil
        }
        guard let account = existing() else { return nil }

        for key in AccountKeys.accountScopedKeys {
            let target = AccountKeys.key(key, account: account.id)
            if defaults.object(forKey: target) == nil, let value = defaults.object(forKey: key) {
                defaults.set(value, forKey: target)
            }
        }
        store.save([account])
        removeLegacyKeys(in: defaults, ifCopiedTo: account)
        removeCustomRegistration(from: standard)
        return account
    }

    private static func removeCustomRegistration(from standard: UserDefaults) {
        for key in customRegistrationKeys { standard.removeObject(forKey: key) }
    }

    private static func removeLegacyKeys(in defaults: UserDefaults, ifCopiedTo account: Account) {
        for key in AccountKeys.accountScopedKeys
        where defaults.object(forKey: AccountKeys.key(key, account: account.id)) != nil {
            defaults.removeObject(forKey: key)
        }
    }
}
