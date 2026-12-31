// CrossAccountConflictsTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickKit

struct CrossAccountConflictsTests {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func meeting(_ account: String, _ id: String, from: Int, to: Int,
                         iCalUId: String? = nil, declined: Bool = false,
                         allDay: Bool = false) -> ConflictCandidate {
        ConflictCandidate(account: account, id: id, iCalUId: iCalUId,
                          start: base.addingTimeInterval(Double(from) * 60),
                          end: base.addingTimeInterval(Double(to) * 60),
                          isDeclined: declined, isAllDay: allDay)
    }

    @Test func crossAccountOverlapConflicts() {
        let a = meeting("a", "1", from: 0, to: 60)
        let b = meeting("b", "2", from: 30, to: 90)
        #expect(CrossAccountConflicts.conflicting([a, b]) == [a, b])
    }

    @Test func sameICalUIdAcrossAccountsDoesNotConflict() {
        let a = meeting("a", "1", from: 0, to: 60, iCalUId: "u")
        let b = meeting("b", "2", from: 0, to: 60, iCalUId: "u")
        #expect(CrossAccountConflicts.conflicting([a, b]).isEmpty)
    }

    @Test func thirdMeetingOverlappingBothCopiesConflictsWithBoth() {
        let a = meeting("a", "1", from: 0, to: 60, iCalUId: "u")
        let b = meeting("b", "2", from: 0, to: 60, iCalUId: "u")
        let c = meeting("a", "3", from: 30, to: 45)
        #expect(CrossAccountConflicts.conflicting([a, b, c]) == [a, b, c])
    }

    @Test func declinedNeverConflicts() {
        let a = meeting("a", "1", from: 0, to: 60, declined: true)
        let b = meeting("b", "2", from: 0, to: 60)
        #expect(CrossAccountConflicts.conflicting([a, b]).isEmpty)
    }

    @Test func allDayNeverConflicts() {
        let holiday = meeting("a", "1", from: 0, to: 1440, allDay: true)
        let other = meeting("b", "2", from: 0, to: 1440, allDay: true)
        let standup = meeting("a", "3", from: 540, to: 570)
        #expect(CrossAccountConflicts.conflicting([holiday, other, standup]).isEmpty)
    }

    @Test func touchingMeetingsDoNotConflict() {
        let a = meeting("a", "1", from: 0, to: 60)
        let b = meeting("b", "2", from: 60, to: 120)
        #expect(CrossAccountConflicts.conflicting([a, b]).isEmpty)
    }

    @Test func sameIdInDifferentAccountsAreDifferentMeetings() {
        let a = meeting("a", "1", from: 0, to: 60)
        let b = meeting("b", "1", from: 0, to: 60)
        #expect(CrossAccountConflicts.conflicting([a, b]) == [a, b])
    }

    @Test func nilICalUIdsAreNotTheSameMeeting() {
        let a = meeting("a", "1", from: 0, to: 60)
        let b = meeting("b", "2", from: 0, to: 60)
        #expect(CrossAccountConflicts.conflicting([a, b]).count == 2)
    }

    @Test func nonOverlappingIsEmpty() {
        let a = meeting("a", "1", from: 0, to: 30)
        let b = meeting("b", "2", from: 45, to: 90)
        #expect(CrossAccountConflicts.conflicting([a, b]).isEmpty)
    }
}
