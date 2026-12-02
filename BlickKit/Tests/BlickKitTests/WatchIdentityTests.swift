// WatchIdentityTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickKit

struct WatchIdentityTests {
    private func base64URL(_ json: String) -> String {
        Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func idToken(_ claims: String) -> String {
        "\(base64URL(#"{"alg":"none"}"#)).\(base64URL(claims)).sig"
    }

    @Test func clientInfoGivesTheHomeAccountID() {
        let clientInfo = base64URL(#"{"uid":"user-1","utid":"tenant-1"}"#)
        #expect(WatchIdentity.homeAccountID(clientInfo: clientInfo, idToken: nil) == "user-1.tenant-1")
    }

    @Test func clientInfoWinsOverTheIDToken() {
        let clientInfo = base64URL(#"{"uid":"home-user","utid":"home-tenant"}"#)
        let token = idToken(#"{"oid":"guest-user","tid":"resource-tenant"}"#)
        #expect(WatchIdentity.homeAccountID(clientInfo: clientInfo, idToken: token) == "home-user.home-tenant")
    }

    @Test func idTokenClaimsAreTheFallback() {
        let token = idToken(#"{"oid":"user-1","tid":"tenant-1","name":"D"}"#)
        #expect(WatchIdentity.homeAccountID(clientInfo: nil, idToken: token) == "user-1.tenant-1")
    }

    @Test func nothingReadableGivesNil() {
        #expect(WatchIdentity.homeAccountID(clientInfo: nil, idToken: nil) == nil)
        #expect(WatchIdentity.homeAccountID(clientInfo: "%%%", idToken: "not-a-jwt") == nil)
    }

    @Test func matchingIgnoresCase() {
        let clientInfo = base64URL(#"{"uid":"USER-1","utid":"Tenant-1"}"#)
        #expect(WatchIdentity.matches("user-1.tenant-1", clientInfo: clientInfo, idToken: nil))
        #expect(!WatchIdentity.matches("user-2.tenant-1", clientInfo: clientInfo, idToken: nil))
        #expect(!WatchIdentity.matches("user-1.tenant-1", clientInfo: nil, idToken: nil))
    }
}
