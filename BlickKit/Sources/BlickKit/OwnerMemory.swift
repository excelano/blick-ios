// OwnerMemory.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

public struct OwnerMemory<Key: Hashable & Sendable>: Sendable {
    private var owners: [Key: String] = [:]
    private var forgotten: Set<Key> = []

    public init() {}

    public mutating func record(_ accounts: [(account: String, keys: [Key])]) {
        var claimed = Set<Key>()
        for (account, keys) in accounts {
            for key in keys where claimed.insert(key).inserted {
                owners[key] = account
                forgotten.remove(key)
            }
        }
    }

    public func owner(of key: Key) -> String? {
        owners[key]
    }

    public func isForgotten(_ key: Key) -> Bool {
        forgotten.contains(key)
    }

    public mutating func forget(account: String) {
        for (key, owner) in owners where owner == account {
            owners[key] = nil
            forgotten.insert(key)
        }
    }
}
