// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Testing
@testable import BlickKit

struct WatchItemRouteTests {
    @Test func withoutAnAccountRoutesByOwner() {
        #expect(WatchItemRoute.decide(itemAccount: nil, listed: ["a"], open: ["a"]) == .byOwner)
        #expect(WatchItemRoute.decide(itemAccount: nil, listed: [], open: []) == .byOwner)
    }

    @Test func aListedOpenAccountTakesTheAction() {
        #expect(WatchItemRoute.decide(itemAccount: "b", listed: ["a", "b"], open: ["a", "b"]) == .account("b"))
    }

    @Test func aRemovedAccountDropsTheAction() {
        #expect(WatchItemRoute.decide(itemAccount: "b", listed: ["a"], open: ["a"]) == .drop)
    }

    @Test func anAccountWithoutAnOpenInboxDropsTheAction() {
        #expect(WatchItemRoute.decide(itemAccount: "b", listed: ["a", "b"], open: ["a"]) == .drop)
    }
}
