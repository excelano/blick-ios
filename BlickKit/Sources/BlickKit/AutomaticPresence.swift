// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

public enum AutomaticPresence {
    public enum Decision: Equatable {
        case apply(Presence)
        case release
        case leave
    }

    public static func decide(desired: Presence?, pin: (presence: Presence, expiry: Date)?,
                              automaticExpiry: Date?) -> Decision {
        let pinIsAutomatic = pin != nil && pin?.expiry == automaticExpiry
        if pin != nil && !pinIsAutomatic { return .leave }
        if let desired {
            return pin?.presence == desired ? .leave : .apply(desired)
        }
        return pinIsAutomatic ? .release : .leave
    }
}

public struct AutomaticPresenceStore: Sendable {
    private let suite: String
    private let account: String?

    public init(suite: String = BlickSnapshot.appGroupIdentifier, account: String? = nil) {
        self.suite = suite
        self.account = account
    }

    private var defaults: UserDefaults? { UserDefaults(suiteName: suite) }

    private var focusKey: String { AccountKeys.key("focusPresence", account: account) }
    private var automaticExpiryKey: String { AccountKeys.key("automaticPresenceExpiry", account: account) }

    public var focusPresence: Presence? {
        defaults?.string(forKey: focusKey).flatMap(Presence.init(rawValue:))
    }

    public func setFocusPresence(_ presence: Presence?) {
        if let presence {
            defaults?.set(presence.rawValue, forKey: focusKey)
        } else {
            defaults?.removeObject(forKey: focusKey)
        }
    }

    public var automaticExpiry: Date? {
        defaults?.object(forKey: automaticExpiryKey) as? Date
    }

    public func setAutomaticExpiry(_ expiry: Date?) {
        if let expiry {
            defaults?.set(expiry, forKey: automaticExpiryKey)
        } else {
            defaults?.removeObject(forKey: automaticExpiryKey)
        }
    }
}
