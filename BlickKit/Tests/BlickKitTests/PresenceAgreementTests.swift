// PresenceAgreementTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickKit

struct PresenceAgreementTests {
    private func entry(_ account: String, _ presence: Presence, ooo: Bool = false) -> AccountPresence {
        AccountPresence(account: account, label: account, presence: presence, isOutOfOffice: ooo)
    }

    @Test func emptyListHasNoAgreement() {
        #expect(PresenceAgreement.of([]) == nil)
    }

    @Test func singleAccountAgrees() {
        #expect(PresenceAgreement.of([entry("a", .busy, ooo: true)]) == .agreed(.busy, isOutOfOffice: true))
    }

    @Test func agreementNeedsPresenceAndOutOfOfficeEqual() {
        #expect(PresenceAgreement.of([entry("a", .busy), entry("b", .busy)]) == .agreed(.busy, isOutOfOffice: false))
        let differentPresence = [entry("a", .busy), entry("b", .away)]
        #expect(PresenceAgreement.of(differentPresence) == .mixed(differentPresence))
        let differentOutOfOffice = [entry("a", .busy), entry("b", .busy, ooo: true)]
        #expect(PresenceAgreement.of(differentOutOfOffice) == .mixed(differentOutOfOffice))
    }

    @Test func mixedListsEveryAccountInOrder() {
        let all = [entry("b", .busy), entry("a", .away), entry("c", .busy)]
        #expect(PresenceAgreement.of(all) == .mixed(all))
    }

    @Test func flipFromAgreedAvailableIsDoNotDisturb() {
        #expect(PresenceAgreement.flipTarget(.agreed(.available, isOutOfOffice: false)) == .doNotDisturb)
        #expect(PresenceAgreement.flipTarget(.agreed(.busy, isOutOfOffice: false)) == .available)
        #expect(PresenceAgreement.flipTarget(nil) == .available)
    }

    @Test func flipFromMixedIsAvailableWhateverTheFirstAccountShows() {
        #expect(PresenceAgreement.flipTarget(.mixed([entry("a", .available), entry("b", .busy)])) == .available)
        #expect(PresenceAgreement.flipTarget(.mixed([entry("a", .busy), entry("b", .available)])) == .available)
    }
}
