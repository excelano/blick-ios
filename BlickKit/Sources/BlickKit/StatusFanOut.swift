// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

public enum StatusFanOut {
    public enum Outcome: Equatable, Sendable {
        case applied(Presence, isOutOfOffice: Bool)
        case unhonored(Presence, isOutOfOffice: Bool)
        case needsSignIn
        case failed

        public var readBack: (presence: Presence, isOutOfOffice: Bool)? {
            switch self {
            case .applied(let presence, let isOutOfOffice), .unhonored(let presence, let isOutOfOffice):
                (presence, isOutOfOffice)
            case .needsSignIn, .failed:
                nil
            }
        }
    }

    public static func run(
        _ accounts: [Account],
        _ action: @escaping @Sendable (Account) async -> Outcome
    ) async -> [String: Outcome] {
        await withTaskGroup(of: (String, Outcome).self) { group in
            for account in accounts {
                group.addTask { (account.id, await action(account)) }
            }
            var outcomes: [String: Outcome] = [:]
            for await (id, outcome) in group {
                outcomes[id] = outcome
            }
            return outcomes
        }
    }

    public static func succeeded(_ outcomes: [String: Outcome]) -> Bool {
        outcomes.values.contains {
            if case .applied = $0 { true } else { false }
        }
    }
}
