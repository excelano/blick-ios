// SnapshotMergeTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickKit

struct SnapshotMergeTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    private func email(_ id: String, minutesAgo: Double) -> SnapshotEmail {
        SnapshotEmail(id: id, sender: "s", subject: id, preview: "", received: at(-minutesAgo))
    }

    private func chat(_ id: String, minutesAgo: Double) -> SnapshotChat {
        SnapshotChat(id: id, sender: "s", preview: "", sent: at(-minutesAgo))
    }

    private func snapshot(
        meetings: [(String, Double, Double)] = [],
        emails: Int = 0, chats: Int = 0,
        presence: Presence = .available, ooo: Bool = false,
        topEmails: [SnapshotEmail] = [], topChats: [SnapshotChat] = []
    ) -> BlickSnapshot {
        let list = meetings.map { SnapshotMeeting(subject: $0.0, start: at($0.1), end: at($0.2)) }
        let first = list.first
        return BlickSnapshot(
            updatedAt: now,
            nextMeetingSubject: first?.subject, nextMeetingStart: first?.start, nextMeetingEnd: first?.end,
            nextMeetingOrganizer: nil, nextMeetingJoinUrl: nil,
            unreadEmailCount: emails, chatCount: chats, presence: presence, isOutOfOffice: ooo,
            laterMeetings: Array(list.dropFirst()), topEmails: topEmails, topChats: topChats)
    }

    @Test func mergedSumsCountsAndTagsItems() {
        let a = snapshot(emails: 3, chats: 1, topEmails: [email("a1", minutesAgo: 5), email("a2", minutesAgo: 50)])
        let b = snapshot(emails: 4, chats: 2, topEmails: [email("b1", minutesAgo: 20)], topChats: [chat("c1", minutesAgo: 1)])
        let merged = BlickSnapshot.merged([("a", "contoso", a), ("b", "fabrikam", b)], now: now)
        #expect(merged.unreadEmailCount == 7)
        #expect(merged.chatCount == 3)
        #expect(merged.topEmails.map(\.id) == ["a1", "b1"])
        #expect(merged.topEmails.map(\.account) == ["a", "b"])
        #expect(merged.topChats.map(\.account) == ["b"])
    }

    @Test func mergedCapsTopItemsToTheLargestPart() {
        let a = snapshot(topEmails: [email("a1", minutesAgo: 1), email("a2", minutesAgo: 2)])
        let b = snapshot(topEmails: [email("b1", minutesAgo: 3), email("b2", minutesAgo: 4)])
        let merged = BlickSnapshot.merged([("a", "a", a), ("b", "b", b)], now: now)
        #expect(merged.topEmails.map(\.id) == ["a1", "a2"])
    }

    @Test func mergedNextMeetingIsEarliestAcrossAccounts() {
        let a = snapshot(meetings: [("Past", -60, -30), ("A late", 120, 150)])
        let b = snapshot(meetings: [("B soon", 30, 60), ("B later", 200, 230)])
        let merged = BlickSnapshot.merged([("a", "a", a), ("b", "b", b)], now: now)
        #expect(merged.nextMeetingSubject == "B soon")
        #expect(merged.nextMeetingStart == at(30))
        #expect(merged.laterMeetings.map(\.subject) == ["A late", "B later"])
    }

    @Test func mergedWithNoMeetingsHasNoNext() {
        let merged = BlickSnapshot.merged([("a", "a", snapshot()), ("b", "b", snapshot())], now: now)
        #expect(merged.nextMeetingSubject == nil)
        #expect(merged.laterMeetings.isEmpty)
    }

    @Test func mergedPresenceAgreedTakesTheSharedValue() {
        let a = snapshot(presence: .busy, ooo: true)
        let b = snapshot(presence: .busy, ooo: true)
        let merged = BlickSnapshot.merged([("a", "a", a), ("b", "b", b)], now: now)
        #expect(merged.presence == .busy)
        #expect(merged.isOutOfOffice)
        #expect(!merged.isMixed)
    }

    @Test func mergedPresenceMixedFallsBackToFirst() {
        let a = snapshot(presence: .away)
        let b = snapshot(presence: .busy)
        let merged = BlickSnapshot.merged([("a", "contoso", a), ("b", "fabrikam", b)], now: now)
        #expect(merged.isMixed)
        #expect(merged.presence == .away)
        #expect(merged.accountPresences?.map(\.label) == ["contoso", "fabrikam"])
    }

    @Test func singlePartHasNoAccountPresences() {
        let merged = BlickSnapshot.merged([("a", "a", snapshot(presence: .busy))], now: now)
        #expect(merged.accountPresences == nil)
        #expect(!merged.isMixed)
        #expect(merged.presence == .busy)
    }

    @Test func oldSnapshotWithoutNewFieldsDecodes() throws {
        let old = snapshot(emails: 2, topEmails: [email("a1", minutesAgo: 5)], topChats: [chat("c1", minutesAgo: 5)])
        let data = try JSONEncoder().encode(old)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "accountPresences")
        let decoded = try JSONDecoder().decode(BlickSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.accountPresences == nil)
        #expect(decoded.topEmails.first?.account == nil)
        #expect(decoded.unreadEmailCount == 2)
    }

    @Test func snapshotFromAnOlderBuildDecodes() throws {
        let json = """
        {"updatedAt": 0, "nextMeetingSubject": "Standup", "nextMeetingStart": 600,
         "unreadEmailCount": 4, "chatCount": 1, "presence": "busy", "isOutOfOffice": false}
        """
        let decoded = try JSONDecoder().decode(BlickSnapshot.self, from: Data(json.utf8))
        #expect(decoded.updatedAt == Date(timeIntervalSinceReferenceDate: 0))
        #expect(decoded.nextMeetingSubject == "Standup")
        #expect(decoded.nextMeetingEnd == nil)
        #expect(decoded.unreadEmailCount == 4)
        #expect(decoded.presence == .busy)
        #expect(decoded.laterMeetings.isEmpty)
        #expect(decoded.topEmails.isEmpty)
        #expect(decoded.topChats.isEmpty)
        #expect(decoded.accountPresences == nil)
        #expect(!decoded.isMixed)
    }

    @Test func snapshotItemsFromAnOlderBuildHaveNoAccount() throws {
        let json = """
        {"updatedAt": 0, "unreadEmailCount": 1, "chatCount": 1, "presence": "away", "isOutOfOffice": true,
         "topEmails": [{"id": "e1", "sender": "s", "subject": "x", "preview": "", "received": 0}],
         "topChats": [{"id": "c1", "sender": "s", "preview": "", "sent": 0}]}
        """
        let decoded = try JSONDecoder().decode(BlickSnapshot.self, from: Data(json.utf8))
        #expect(decoded.topEmails.map(\.id) == ["e1"])
        #expect(decoded.topEmails.first?.account == nil)
        #expect(decoded.topEmails.first?.isRead == false)
        #expect(decoded.topChats.first?.account == nil)
        #expect(decoded.isOutOfOffice)
    }

    @Test func mergedWithNoPartsIsEmptyAndOffline() {
        let merged = BlickSnapshot.merged([], now: now)
        #expect(merged.updatedAt == now)
        #expect(merged.unreadEmailCount == 0)
        #expect(merged.chatCount == 0)
        #expect(merged.presence == .offline)
        #expect(!merged.isOutOfOffice)
        #expect(merged.nextMeetingSubject == nil)
        #expect(merged.topEmails.isEmpty)
        #expect(merged.accountPresences == nil)
    }

    @Test func patchingAnUnknownAccountChangesNothing() {
        let merged = BlickSnapshot.merged([
            ("a", "a", snapshot(presence: .away)),
            ("b", "b", snapshot(presence: .busy)),
        ], now: now)
        let patched = merged.settingStatus(account: "z", presence: .available, isOutOfOffice: true)
        #expect(patched.accountPresences == merged.accountPresences)
        #expect(patched.presence == .away)
        #expect(!patched.isOutOfOffice)
        #expect(patched.isMixed)
    }

    @Test func mergedSnapshotRoundTrips() throws {
        let a = snapshot(presence: .away, topEmails: [email("a1", minutesAgo: 5)])
        let b = snapshot(presence: .busy)
        let merged = BlickSnapshot.merged([("a", "a", a), ("b", "b", b)], now: now)
        let decoded = try JSONDecoder().decode(BlickSnapshot.self, from: JSONEncoder().encode(merged))
        #expect(decoded.accountPresences == merged.accountPresences)
        #expect(decoded.topEmails.first?.account == "a")
    }

    @Test func patchRecomputesAgreement() {
        let merged = BlickSnapshot.merged([
            ("a", "a", snapshot(presence: .away)),
            ("b", "b", snapshot(presence: .busy)),
        ], now: now)
        let aligned = merged.settingStatus(account: "b", presence: .away, isOutOfOffice: false)
        #expect(!aligned.isMixed)
        #expect(aligned.presence == .away)
        let diverged = aligned.settingStatus(account: "a", presence: .doNotDisturb, isOutOfOffice: false)
        #expect(diverged.isMixed)
        #expect(diverged.presence == .doNotDisturb)
    }

    @Test func patchWithoutAccountPresencesActsLikeTheSingleAccountPatch() {
        let patched = snapshot(presence: .away).settingStatus(account: "a", presence: .busy, isOutOfOffice: true)
        #expect(patched.presence == .busy)
        #expect(patched.isOutOfOffice)
        #expect(patched.accountPresences == nil)
    }

    @Test func settingStatusesPatchesEveryReadBack() {
        let merged = BlickSnapshot.merged([
            ("a", "a", snapshot(presence: .away, ooo: true)),
            ("b", "b", snapshot(presence: .busy)),
            ("c", "c", snapshot(presence: .available)),
        ], now: now)
        let patched = merged.settingStatuses([
            "a": .unhonored(.available, isOutOfOffice: false),
            "b": .applied(.doNotDisturb, isOutOfOffice: false),
            "c": .failed,
        ])
        #expect(patched.accountPresences == [
            AccountPresence(account: "a", label: "a", presence: .available, isOutOfOffice: false),
            AccountPresence(account: "b", label: "b", presence: .doNotDisturb, isOutOfOffice: false),
            AccountPresence(account: "c", label: "c", presence: .available, isOutOfOffice: false),
        ])
    }

    @Test func settingStatusesWithoutReadBacksLeavesTheSnapshot() {
        let patched = snapshot(presence: .away, ooo: true).settingStatuses(["a": .failed, "b": .needsSignIn])
        #expect(patched.presence == .away)
        #expect(patched.isOutOfOffice)
    }
    @Test func replacingAccountKeepsTheOtherAccountsItems() {
        let a = snapshot(presence: .available,
                         topEmails: [email("a1", minutesAgo: 5), email("a2", minutesAgo: 50)],
                         topChats: [chat("ac", minutesAgo: 5), chat("ac2", minutesAgo: 50)])
        let b = snapshot(presence: .busy,
                         topEmails: [email("b1", minutesAgo: 20), email("b2", minutesAgo: 60)],
                         topChats: [chat("bc", minutesAgo: 20), chat("bc2", minutesAgo: 60)])
        let merged = BlickSnapshot.merged([("a", "contoso", a), ("b", "fabrikam", b)], now: now)
        let fresh = snapshot(presence: .busy, topEmails: [email("a9", minutesAgo: 1)])
        let replaced = merged.replacingAccount("a", with: fresh)
        #expect(replaced.topEmails.map(\.id) == ["a9", "b1"])
        #expect(replaced.topEmails.map(\.account) == ["a", "b"])
        #expect(replaced.topChats.map(\.id) == ["bc"])
        #expect(replaced.accountPresences?.map(\.presence) == [.busy, .busy])
        #expect(replaced.presence == .busy)
        #expect(!replaced.isMixed)
    }

    @Test func replacingAnAccountMissingFromThePresencesKeepsThePresences() {
        let merged = BlickSnapshot.merged([
            ("a", "contoso", snapshot(presence: .away, topEmails: [email("a1", minutesAgo: 5), email("a2", minutesAgo: 50)])),
            ("b", "fabrikam", snapshot(presence: .busy, topEmails: [email("b1", minutesAgo: 20)])),
        ], now: now)
        let fresh = snapshot(presence: .available, topEmails: [email("c1", minutesAgo: 1)])
        let replaced = merged.replacingAccount("c", with: fresh)
        #expect(replaced.accountPresences == merged.accountPresences)
        #expect(replaced.presence == .away)
        #expect(replaced.isMixed)
        #expect(replaced.topEmails.map(\.id) == ["c1", "a1"])
        #expect(replaced.topEmails.map(\.account) == ["c", "a"])
    }

    @Test func replacingAccountWithoutAccountPresencesTakesThePart() {
        let single = snapshot(topEmails: [email("old", minutesAgo: 5)])
        let fresh = snapshot(presence: .away, topEmails: [email("new", minutesAgo: 1)])
        let replaced = single.replacingAccount("a", with: fresh)
        #expect(replaced.topEmails.map(\.id) == ["new"])
        #expect(replaced.presence == .away)
    }
    @Test func standaloneRefreshKeepsAMergedSnapshotForAWatchWithoutAnAccount() {
        let merged = BlickSnapshot.merged([("a", "a", snapshot()), ("b", "b", snapshot())], now: now)
        let fresh = snapshot(topEmails: [email("new", minutesAgo: 1)])
        #expect(BlickSnapshot.standaloneRefreshed(current: merged, fresh: fresh, watchAccount: nil) == nil)
    }

    @Test func standaloneRefreshReplacesTheWatchAccountInAMergedSnapshot() {
        let merged = BlickSnapshot.merged([("a", "a", snapshot()), ("b", "b", snapshot())], now: now)
        let fresh = snapshot(topEmails: [email("new", minutesAgo: 1)])
        let refreshed = BlickSnapshot.standaloneRefreshed(current: merged, fresh: fresh, watchAccount: "a")
        #expect(refreshed?.topEmails.map(\.account) == ["a"])
        #expect(refreshed?.accountPresences?.count == 2)
    }

    @Test func standaloneRefreshTakesTheFreshSnapshotForOneAccount() {
        let fresh = snapshot(topEmails: [email("new", minutesAgo: 1)])
        #expect(BlickSnapshot.standaloneRefreshed(current: snapshot(), fresh: fresh, watchAccount: nil)?.topEmails.map(\.id) == ["new"])
        #expect(BlickSnapshot.standaloneRefreshed(current: nil, fresh: fresh, watchAccount: "a")?.topEmails.map(\.id) == ["new"])
    }
}
