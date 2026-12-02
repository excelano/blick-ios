// AccountKeys.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

/// Names the App Group defaults keys that belong to one account. A `nil`
/// account yields the bare key, which is where single-account installs
/// already keep their data.
public enum AccountKeys {
    public static let accountScopedKeys = [
        "starredSenders", "preferredPresence", "preferredPresenceExpiry",
        "focusPresence", "automaticPresenceExpiry", "newMessageTracker",
    ]

    public static func key(_ base: String, account: String?) -> String {
        guard let account else { return base }
        return "account.\(account).\(base)"
    }
}
