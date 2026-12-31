// AccountItemIDTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Testing
@testable import BlickKit

struct AccountItemIDTests {
    @Test func roundTripsAnAccountAndAGraphID() throws {
        let id = AccountItemID(account: "1f2e.9a8b", item: "AAMkAGI2_TG93AAA=")
        #expect(AccountItemID(id.rawValue) == id)
    }

    @Test func keepsASeparatorInsideTheItem() {
        #expect(AccountItemID("acct|a|b") == AccountItemID(account: "acct", item: "a|b"))
    }

    @Test(arguments: ["", "acct", "|item", "acct|"])
    func rejectsAnIncompleteID(_ raw: String) {
        #expect(AccountItemID(raw) == nil)
    }
}
