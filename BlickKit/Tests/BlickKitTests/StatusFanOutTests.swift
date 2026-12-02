// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickKit

struct StatusFanOutTests {
    private func account(_ id: String) -> Account {
        Account(
            id: id, clientID: PublishedConfig.clientID, authority: PublishedConfig.authority,
            homeAccountID: "home-\(id)", address: "\(id)@contoso.com", displayName: id
        )
    }

    @Test func oneAppliedOneNeedsSignInOneFailedSucceeds() {
        let outcomes: [String: StatusFanOut.Outcome] = [
            "a": .applied(.busy, isOutOfOffice: false),
            "b": .needsSignIn,
            "c": .failed
        ]
        #expect(StatusFanOut.succeeded(outcomes))
    }

    @Test func allFailedFails() {
        let outcomes: [String: StatusFanOut.Outcome] = ["a": .failed, "b": .failed]
        #expect(!StatusFanOut.succeeded(outcomes))
    }

    @Test func allNeedSignInFails() {
        let outcomes: [String: StatusFanOut.Outcome] = ["a": .needsSignIn, "b": .needsSignIn]
        #expect(!StatusFanOut.succeeded(outcomes))
    }

    @Test func unhonoredAloneFails() {
        let outcomes: [String: StatusFanOut.Outcome] = [
            "a": .unhonored(.available, isOutOfOffice: false),
            "b": .failed
        ]
        #expect(!StatusFanOut.succeeded(outcomes))
    }

    @Test func runsEveryAccount() async {
        let accounts = [account("a"), account("b"), account("c")]
        let outcomes = await StatusFanOut.run(accounts) { account in
            switch account.id {
            case "a": .applied(.available, isOutOfOffice: false)
            case "b": .needsSignIn
            default: .failed
            }
        }
        #expect(outcomes == [
            "a": .applied(.available, isOutOfOffice: false),
            "b": .needsSignIn,
            "c": .failed
        ])
    }
}
