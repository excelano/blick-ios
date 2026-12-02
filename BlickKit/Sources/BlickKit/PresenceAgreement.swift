// PresenceAgreement.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

public struct AccountPresence: Codable, Equatable, Sendable {
    public let account: String
    public let label: String
    public let presence: Presence
    public let isOutOfOffice: Bool

    public init(account: String, label: String, presence: Presence, isOutOfOffice: Bool) {
        self.account = account
        self.label = label
        self.presence = presence
        self.isOutOfOffice = isOutOfOffice
    }
}

public enum PresenceAgreement: Equatable, Sendable {
    case agreed(Presence, isOutOfOffice: Bool)
    case mixed([AccountPresence])

    /// Nil for an empty list. Accounts agree only when presence and out-of-office both match.
    public static func of(_ presences: [AccountPresence]) -> PresenceAgreement? {
        guard let first = presences.first else { return nil }
        let agree = presences.allSatisfy {
            $0.presence == first.presence && $0.isOutOfOffice == first.isOutOfOffice
        }
        return agree ? .agreed(first.presence, isOutOfOffice: first.isOutOfOffice) : .mixed(presences)
    }

    public static func flipTarget(_ agreement: PresenceAgreement?) -> Presence {
        if case .agreed(.available, _) = agreement { return .doNotDisturb }
        return .available
    }
}
