// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Observation

@MainActor
@Observable
final class NotificationRouter {
    static let shared = NotificationRouter()

    var emailToOpen: (email: Email, account: String?)?

    private init() {}
}

extension Email {
    func notificationUserInfo(account: String) -> [String: Any] {
        [
            "account": account,
            "emailId": id,
            "emailSubject": subject,
            "emailFrom": from,
            "emailFromAddress": fromAddress,
            "emailPreview": preview,
            "emailReceived": received.timeIntervalSince1970,
        ]
    }

    init?(notificationUserInfo info: [AnyHashable: Any]) {
        guard let id = info["emailId"] as? String else { return nil }
        self.init(id: id,
                  subject: info["emailSubject"] as? String ?? "",
                  from: info["emailFrom"] as? String ?? "",
                  fromAddress: info["emailFromAddress"] as? String ?? "",
                  preview: info["emailPreview"] as? String ?? "",
                  received: Date(timeIntervalSince1970: info["emailReceived"] as? TimeInterval ?? 0))
    }
}

extension String {
    func prefixed(byLabel label: String?) -> String {
        guard let label else { return self }
        return "\(label): \(self)"
    }
}
