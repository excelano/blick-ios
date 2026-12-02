// WatchIdentity.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

public enum WatchIdentity {
    public static func homeAccountID(clientInfo: String?, idToken: String?) -> String? {
        if let info = clientInfo.flatMap(json(base64URL:)),
           let uid = info["uid"] as? String, let utid = info["utid"] as? String {
            return "\(uid).\(utid)"
        }
        let parts = idToken?.split(separator: ".") ?? []
        guard parts.count == 3, let claims = json(base64URL: String(parts[1])),
              let oid = claims["oid"] as? String, let tid = claims["tid"] as? String else { return nil }
        return "\(oid).\(tid)"
    }

    public static func matches(_ homeAccountID: String, clientInfo: String?, idToken: String?) -> Bool {
        guard let found = self.homeAccountID(clientInfo: clientInfo, idToken: idToken) else { return false }
        return found.caseInsensitiveCompare(homeAccountID) == .orderedSame
    }

    private static func json(base64URL: String) -> [String: Any]? {
        var text = base64URL.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        guard let data = Data(base64Encoded: text) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
