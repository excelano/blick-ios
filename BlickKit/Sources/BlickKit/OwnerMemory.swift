// OwnerMemory.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

public struct OwnerMemory<Key: Hashable & Sendable>: Sendable {
    private var owners: [Key: String] = [:]

    public init() {}

    public mutating func record(_ accounts: [(account: String, keys: [Key])]) {
        var claimed = Set<Key>()
        for (account, keys) in accounts {
            for key in keys where claimed.insert(key).inserted {
                owners[key] = account
            }
        }
    }

    public func owner(of key: Key) -> String? {
        owners[key]
    }

    public mutating func forget(account: String) {
        owners = owners.filter { $0.value != account }
    }
}
