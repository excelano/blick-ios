// MailChangeFailureTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Testing
@testable import BlickKit

struct MailChangeFailureTests {
    @Test(arguments: [
        (1, 1, "Blick couldn't update that message."),
        (3, 3, "Blick couldn't update those messages."),
        (1, 3, "Blick updated 2 of 3 messages. The other one couldn't be updated."),
        (2, 5, "Blick updated 3 of 5 messages. The other 2 couldn't be updated.")
    ])
    func saysHowManyWereLeft(failed: Int, total: Int, expected: String) {
        #expect(StatusSpeech.mailChangeFailure(failed: failed, of: total) == expected)
    }
}
