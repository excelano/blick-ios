// AccountItemID.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

/// A Graph item together with the account that holds it, as one string.
/// Shortcuts stores an entity's id and hands it back to a fresh process, where
/// Blick has not yet learned which account a bare Graph id belongs to.
public struct AccountItemID: Hashable, Sendable {
    public let account: String
    public let item: String

    public init(account: String, item: String) {
        self.account = account
        self.item = item
    }

    public init?(_ rawValue: String) {
        let parts = rawValue.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        self.init(account: String(parts[0]), item: String(parts[1]))
    }

    public var rawValue: String { "\(account)|\(item)" }
}
