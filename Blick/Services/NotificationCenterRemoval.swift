// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import UserNotifications

extension UNUserNotificationCenter {
    func removePendingAndDelivered(where isRemovable: (String) -> Bool) async {
        let pending = await pendingNotificationRequests().map(\.identifier)
        let delivered = await deliveredNotifications().map(\.request.identifier)
        removePendingNotificationRequests(withIdentifiers: pending.filter(isRemovable))
        removeDeliveredNotifications(withIdentifiers: delivered.filter(isRemovable))
    }

    func removePendingAndDelivered(withPrefix prefix: String) async {
        await removePendingAndDelivered { $0.hasPrefix(prefix) }
    }

    func removePendingAndDelivered(withLegacyPrefix prefix: String, knownAccountIDs: Set<String>) async {
        await removePendingAndDelivered { id in
            guard id.hasPrefix(prefix) else { return false }
            let rest = id.dropFirst(prefix.count)
            return !knownAccountIDs.contains { rest.hasPrefix($0 + ".") }
        }
    }
}
