// OwnerMemory.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

public struct OwnerMemory<Key: Hashable & Sendable>: Sendable {
    private var owners: [Key: String] = [:]
    private var forgotten: [Key: Int] = [:]
    private var removals = 0
    private let tombstoneLimit: Int

    public init(tombstoneLimit: Int = 5_000) {
        self.tombstoneLimit = tombstoneLimit
    }

    public mutating func record(_ accounts: [(account: String, keys: [Key])]) {
        var claimed = Set<Key>()
        for (account, keys) in accounts {
            for key in keys where claimed.insert(key).inserted {
                owners[key] = account
                forgotten[key] = nil
            }
        }
    }

    public func owner(of key: Key) -> String? {
        owners[key]
    }

    public func isForgotten(_ key: Key) -> Bool {
        forgotten[key] != nil
    }

    public mutating func forget(account: String) {
        removals += 1
        for (key, owner) in owners where owner == account {
            owners[key] = nil
            forgotten[key] = removals
        }
        let excess = forgotten.count - tombstoneLimit
        guard excess > 0 else { return }
        for key in forgotten.sorted(by: { $0.value < $1.value }).prefix(excess).map(\.key) {
            forgotten[key] = nil
        }
    }
}
