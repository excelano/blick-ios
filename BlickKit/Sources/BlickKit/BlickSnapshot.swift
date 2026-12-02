// BlickSnapshot.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import WidgetKit

/// Snapshot of Blick state written to the App Group on every refresh,
/// for the widget and Control Center controls to read. Trimmed to just
/// what those surfaces can render — they can't authenticate or call
/// Graph, so anything not in this struct is invisible to them.
///
/// Lives in BlickKit so the app, the widget extension, and any future
/// surface share one definition instead of byte-identical copies.
/// A meeting in the snapshot's today list. Carries enough for any
/// surface to render it as either the active meeting or a later one,
/// so the "current meeting" can advance through the cached list as
/// time passes without a fresh refresh.
public struct SnapshotMeeting: Codable, Hashable {
    public let subject: String
    public let start: Date
    public let end: Date
    public let organizer: String?
    public let joinUrl: String?

    public init(
        subject: String,
        start: Date,
        end: Date,
        organizer: String? = nil,
        joinUrl: String? = nil
    ) {
        self.subject = subject
        self.start = start
        self.end = end
        self.organizer = organizer
        self.joinUrl = joinUrl
    }

    private enum CodingKeys: String, CodingKey {
        case subject, start, end, organizer, joinUrl
    }

    /// Backward-compat decode for snapshots written before `end`,
    /// `organizer`, and `joinUrl` existed. `end` falls back to
    /// `start + 30 min` so meetings still transition at approximately
    /// the right moment during the upgrade window; the optional
    /// fields fall back to nil.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subject = try c.decode(String.self, forKey: .subject)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decodeIfPresent(Date.self, forKey: .end)
            ?? start.addingTimeInterval(30 * 60)
        organizer = try c.decodeIfPresent(String.self, forKey: .organizer)
        joinUrl = try c.decodeIfPresent(String.self, forKey: .joinUrl)
    }
}

/// One unread email in the snapshot, carried to the watch so its glance can
/// show mail as content rather than a bare count. `id` is the Graph message id,
/// used to relay a full-body request back to the phone. No credentials — just
/// the sender, subject, and the server-truncated preview the phone already has.
public struct SnapshotEmail: Codable, Hashable, Identifiable {
    public let id: String
    public let sender: String
    public let subject: String
    public let preview: String
    public let received: Date
    /// Whether the message carries a follow-up flag, so the watch reader can
    /// show Flag vs Unflag correctly instead of guessing.
    public let isFlagged: Bool
    /// Whether the message is read. Always false for the pushed top list (it's
    /// the unread front), but the on-demand "load more" relay brings back the
    /// recent inbox — read and unread — so the rows need to tell them apart.
    public let isRead: Bool
    /// The account the message belongs to; nil for a snapshot written before
    /// several accounts were supported.
    public let account: String?

    public init(id: String, sender: String, subject: String, preview: String, received: Date, isFlagged: Bool = false, isRead: Bool = false, account: String? = nil) {
        self.id = id
        self.sender = sender
        self.subject = subject
        self.preview = preview
        self.received = received
        self.isFlagged = isFlagged
        self.isRead = isRead
        self.account = account
    }

    private enum CodingKeys: String, CodingKey {
        case id, sender, subject, preview, received, isFlagged, isRead, account
    }

    /// Backward-compat decode for snapshots written before `isFlagged` /
    /// `isRead` existed (an early dev build of the watch reader) — falls back
    /// to unflagged / unread so a cached snapshot still decodes.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        sender = try c.decode(String.self, forKey: .sender)
        subject = try c.decode(String.self, forKey: .subject)
        preview = try c.decode(String.self, forKey: .preview)
        received = try c.decode(Date.self, forKey: .received)
        isFlagged = try c.decodeIfPresent(Bool.self, forKey: .isFlagged) ?? false
        isRead = try c.decodeIfPresent(Bool.self, forKey: .isRead) ?? false
        account = try c.decodeIfPresent(String.self, forKey: .account)
    }

    fileprivate func tagged(_ account: String) -> SnapshotEmail {
        SnapshotEmail(id: id, sender: sender, subject: subject, preview: preview, received: received,
                      isFlagged: isFlagged, isRead: isRead, account: account)
    }
}

/// One unread Teams chat in the snapshot. `id` is the Graph chat id, used to
/// relay a thread-read request back to the phone. Only chats that carry a
/// chat id make it here — the watch can't act on one without it.
public struct SnapshotChat: Codable, Hashable, Identifiable {
    public let id: String
    public let sender: String
    public let preview: String
    public let sent: Date
    /// Whether the chat is read. False for the pushed unread list; the "load
    /// more" relay brings back recent read and unread chats to browse deeper.
    public let isRead: Bool
    /// The account the chat belongs to; nil for a snapshot written before
    /// several accounts were supported.
    public let account: String?

    public init(id: String, sender: String, preview: String, sent: Date, isRead: Bool = false, account: String? = nil) {
        self.id = id
        self.sender = sender
        self.preview = preview
        self.sent = sent
        self.isRead = isRead
        self.account = account
    }

    private enum CodingKeys: String, CodingKey {
        case id, sender, preview, sent, isRead, account
    }

    /// Backward-compat decode for snapshots written before `isRead` existed —
    /// falls back to unread so a cached snapshot still decodes.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        sender = try c.decode(String.self, forKey: .sender)
        preview = try c.decode(String.self, forKey: .preview)
        sent = try c.decode(Date.self, forKey: .sent)
        isRead = try c.decodeIfPresent(Bool.self, forKey: .isRead) ?? false
        account = try c.decodeIfPresent(String.self, forKey: .account)
    }

    fileprivate func tagged(_ account: String) -> SnapshotChat {
        SnapshotChat(id: id, sender: sender, preview: preview, sent: sent, isRead: isRead, account: account)
    }
}

public struct BlickSnapshot: Codable {
    /// When the main app last refreshed and wrote this snapshot.
    public let updatedAt: Date
    /// Subject of the next meeting today, or nil if none remain.
    public let nextMeetingSubject: String?
    /// Start time of the next meeting, or nil if none remain.
    public let nextMeetingStart: Date?
    /// End time of the next meeting, or nil if none remain or the
    /// publisher predates the field. Used to advance the active
    /// meeting through `laterMeetings` as time passes.
    public let nextMeetingEnd: Date?
    /// Organizer name for the next meeting (drives the "with X" line).
    public let nextMeetingOrganizer: String?
    /// Teams join URL for the next meeting (drives the Join pill).
    /// Nil for events without an online meeting attached.
    public let nextMeetingJoinUrl: String?
    /// Number of unread emails in the inbox (total, not just the visible ones).
    public let unreadEmailCount: Int
    /// Number of unread Teams chats waiting on a reply.
    public let chatCount: Int
    /// Last-known Microsoft 365 presence, so controls can show the
    /// current state without a Graph call.
    public let presence: Presence
    /// Whether Outlook automatic replies (Out of Office) are on, so the
    /// OOO control can reflect live state.
    public let isOutOfOffice: Bool
    /// The remaining meetings today after `nextMeeting*`, in chronological
    /// order. Empty when none remain or when an older publisher wrote the
    /// snapshot before this field existed.
    public let laterMeetings: [SnapshotMeeting]
    /// The top unread emails, newest first, for the watch's mail list. Capped
    /// small so the WatchConnectivity payload stays light. Empty for an older
    /// publisher that predates the field.
    public let topEmails: [SnapshotEmail]
    /// The top unread chats, newest first, for the watch's chat list.
    public let topChats: [SnapshotChat]
    /// Each account's presence when the snapshot merges several accounts;
    /// nil for a single account or a snapshot from before multiple accounts.
    public let accountPresences: [AccountPresence]?

    public init(
        updatedAt: Date,
        nextMeetingSubject: String?,
        nextMeetingStart: Date?,
        nextMeetingEnd: Date?,
        nextMeetingOrganizer: String?,
        nextMeetingJoinUrl: String?,
        unreadEmailCount: Int,
        chatCount: Int,
        presence: Presence,
        isOutOfOffice: Bool,
        laterMeetings: [SnapshotMeeting] = [],
        topEmails: [SnapshotEmail] = [],
        topChats: [SnapshotChat] = [],
        accountPresences: [AccountPresence]? = nil
    ) {
        self.updatedAt = updatedAt
        self.nextMeetingSubject = nextMeetingSubject
        self.nextMeetingStart = nextMeetingStart
        self.nextMeetingEnd = nextMeetingEnd
        self.nextMeetingOrganizer = nextMeetingOrganizer
        self.nextMeetingJoinUrl = nextMeetingJoinUrl
        self.unreadEmailCount = unreadEmailCount
        self.chatCount = chatCount
        self.presence = presence
        self.isOutOfOffice = isOutOfOffice
        self.laterMeetings = laterMeetings
        self.topEmails = topEmails
        self.topChats = topChats
        self.accountPresences = accountPresences
    }

    private enum CodingKeys: String, CodingKey {
        case updatedAt
        case nextMeetingSubject
        case nextMeetingStart
        case nextMeetingEnd
        case nextMeetingOrganizer
        case nextMeetingJoinUrl
        case unreadEmailCount
        case chatCount
        case presence
        case isOutOfOffice
        case laterMeetings
        case topEmails
        case topChats
        case accountPresences
    }

    /// Custom decode so a snapshot written before `laterMeetings` or
    /// `nextMeetingEnd` existed still decodes — those fields fall back
    /// to empty / nil. Without this, the watch (or any consumer)
    /// sitting on an older cached payload would fail to load on the
    /// first launch after the upgrade.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        nextMeetingSubject = try c.decodeIfPresent(String.self, forKey: .nextMeetingSubject)
        nextMeetingStart = try c.decodeIfPresent(Date.self, forKey: .nextMeetingStart)
        nextMeetingEnd = try c.decodeIfPresent(Date.self, forKey: .nextMeetingEnd)
        nextMeetingOrganizer = try c.decodeIfPresent(String.self, forKey: .nextMeetingOrganizer)
        nextMeetingJoinUrl = try c.decodeIfPresent(String.self, forKey: .nextMeetingJoinUrl)
        unreadEmailCount = try c.decode(Int.self, forKey: .unreadEmailCount)
        chatCount = try c.decode(Int.self, forKey: .chatCount)
        presence = try c.decode(Presence.self, forKey: .presence)
        isOutOfOffice = try c.decode(Bool.self, forKey: .isOutOfOffice)
        laterMeetings = try c.decodeIfPresent([SnapshotMeeting].self, forKey: .laterMeetings) ?? []
        topEmails = try c.decodeIfPresent([SnapshotEmail].self, forKey: .topEmails) ?? []
        topChats = try c.decodeIfPresent([SnapshotChat].self, forKey: .topChats) ?? []
        accountPresences = try c.decodeIfPresent([AccountPresence].self, forKey: .accountPresences)
    }

    /// True when several accounts are merged and their presences differ.
    public var isMixed: Bool {
        guard let accountPresences, case .mixed = PresenceAgreement.of(accountPresences) else { return false }
        return true
    }

    /// The agreed presence of the accounts, or the first account's when they differ.
    private static func summarized(_ presences: [AccountPresence]) -> (presence: Presence, isOutOfOffice: Bool)? {
        switch PresenceAgreement.of(presences) {
        case .agreed(let presence, let isOutOfOffice): (presence, isOutOfOffice)
        case .mixed(let all): (all[0].presence, all[0].isOutOfOffice)
        case nil: nil
        }
    }

    /// A copy with only the presence and Out-of-Office fields replaced.
    /// Lets the app patch the last-written snapshot after an intent
    /// mutation — including when it was background-launched and has no
    /// fresh summary to build a full snapshot from.
    public func settingStatus(presence: Presence, isOutOfOffice: Bool) -> BlickSnapshot {
        BlickSnapshot(
            updatedAt: updatedAt,
            nextMeetingSubject: nextMeetingSubject,
            nextMeetingStart: nextMeetingStart,
            nextMeetingEnd: nextMeetingEnd,
            nextMeetingOrganizer: nextMeetingOrganizer,
            nextMeetingJoinUrl: nextMeetingJoinUrl,
            unreadEmailCount: unreadEmailCount,
            chatCount: chatCount,
            presence: presence,
            isOutOfOffice: isOutOfOffice,
            laterMeetings: laterMeetings,
            topEmails: topEmails,
            topChats: topChats,
            accountPresences: accountPresences
        )
    }

    /// A copy with one account's presence replaced and the overall presence
    /// recomputed. Without per-account presences it replaces the overall
    /// fields, as `settingStatus(presence:isOutOfOffice:)` does.
    public func settingStatus(account: String, presence: Presence, isOutOfOffice: Bool) -> BlickSnapshot {
        guard let accountPresences else {
            return settingStatus(presence: presence, isOutOfOffice: isOutOfOffice)
        }
        let updated = accountPresences.map {
            $0.account == account
                ? AccountPresence(account: $0.account, label: $0.label, presence: presence, isOutOfOffice: isOutOfOffice)
                : $0
        }
        let summary = Self.summarized(updated)
        return BlickSnapshot(
            updatedAt: updatedAt,
            nextMeetingSubject: nextMeetingSubject,
            nextMeetingStart: nextMeetingStart,
            nextMeetingEnd: nextMeetingEnd,
            nextMeetingOrganizer: nextMeetingOrganizer,
            nextMeetingJoinUrl: nextMeetingJoinUrl,
            unreadEmailCount: unreadEmailCount,
            chatCount: chatCount,
            presence: summary?.presence ?? presence,
            isOutOfOffice: summary?.isOutOfOffice ?? isOutOfOffice,
            laterMeetings: laterMeetings,
            topEmails: topEmails,
            topChats: topChats,
            accountPresences: updated
        )
    }

    /// One snapshot over several accounts' snapshots: counts summed, meetings
    /// interleaved from the first not-yet-ended one, top emails and chats
    /// newest first (capped to the largest part's count) and tagged with
    /// their account.
    public static func merged(_ parts: [(account: String, label: String, snapshot: BlickSnapshot)], now: Date) -> BlickSnapshot {
        let meetings = MergeOrder.earliestFirst(
            parts.map { $0.snapshot.todayMeetings().filter { $0.end > now } }, date: \.start)
        let emails = MergeOrder.newestFirst(
            parts.map { part in part.snapshot.topEmails.map { $0.tagged(part.account) } }, date: \.received)
        let chats = MergeOrder.newestFirst(
            parts.map { part in part.snapshot.topChats.map { $0.tagged(part.account) } }, date: \.sent)
        let presences = parts.map {
            AccountPresence(account: $0.account, label: $0.label,
                            presence: $0.snapshot.presence, isOutOfOffice: $0.snapshot.isOutOfOffice)
        }
        let summary = summarized(presences)
        let next = meetings.first
        return BlickSnapshot(
            updatedAt: parts.map(\.snapshot.updatedAt).max() ?? now,
            nextMeetingSubject: next?.subject,
            nextMeetingStart: next?.start,
            nextMeetingEnd: next?.end,
            nextMeetingOrganizer: next?.organizer,
            nextMeetingJoinUrl: next?.joinUrl,
            unreadEmailCount: parts.map(\.snapshot.unreadEmailCount).reduce(0, +),
            chatCount: parts.map(\.snapshot.chatCount).reduce(0, +),
            presence: summary?.presence ?? .offline,
            isOutOfOffice: summary?.isOutOfOffice ?? false,
            laterMeetings: Array(meetings.dropFirst()),
            topEmails: Array(emails.prefix(parts.map(\.snapshot.topEmails.count).max() ?? 0)),
            topChats: Array(chats.prefix(parts.map(\.snapshot.topChats.count).max() ?? 0)),
            accountPresences: parts.count > 1 ? presences : nil
        )
    }

    public static func standaloneRefreshed(current: BlickSnapshot?, fresh: BlickSnapshot, watchAccount: String?) -> BlickSnapshot? {
        guard let current else { return fresh }
        guard let watchAccount else { return current.accountPresences == nil ? fresh : nil }
        return current.replacingAccount(watchAccount, with: fresh)
    }

    public func replacingAccount(_ account: String, with part: BlickSnapshot) -> BlickSnapshot {
        guard accountPresences != nil else { return part }
        let patched = settingStatus(account: account, presence: part.presence, isOutOfOffice: part.isOutOfOffice)
        let emails = MergeOrder.newestFirst(
            [topEmails.filter { $0.account != account }, part.topEmails.map { $0.tagged(account) }], date: \.received)
        let chats = MergeOrder.newestFirst(
            [topChats.filter { $0.account != account }, part.topChats.map { $0.tagged(account) }], date: \.sent)
        return BlickSnapshot(
            updatedAt: part.updatedAt,
            nextMeetingSubject: nextMeetingSubject,
            nextMeetingStart: nextMeetingStart,
            nextMeetingEnd: nextMeetingEnd,
            nextMeetingOrganizer: nextMeetingOrganizer,
            nextMeetingJoinUrl: nextMeetingJoinUrl,
            unreadEmailCount: unreadEmailCount,
            chatCount: chatCount,
            presence: patched.presence,
            isOutOfOffice: patched.isOutOfOffice,
            laterMeetings: laterMeetings,
            topEmails: Array(emails.prefix(max(topEmails.count, part.topEmails.count))),
            topChats: Array(chats.prefix(max(topChats.count, part.topChats.count))),
            accountPresences: patched.accountPresences
        )
    }

    /// Today's full meeting list reconstructed from the snapshot —
    /// the original `nextMeeting*` fields packaged as a `SnapshotMeeting`,
    /// followed by `laterMeetings` in chronological order. Empty when no
    /// meetings were recorded. Internal building block for the helpers
    /// that pick the currently-active meeting and the remaining list.
    private func todayMeetings() -> [SnapshotMeeting] {
        var all: [SnapshotMeeting] = []
        if let subject = nextMeetingSubject, let start = nextMeetingStart {
            let end = nextMeetingEnd ?? start.addingTimeInterval(30 * 60)
            all.append(SnapshotMeeting(
                subject: subject,
                start: start,
                end: end,
                organizer: nextMeetingOrganizer,
                joinUrl: nextMeetingJoinUrl
            ))
        }
        all.append(contentsOf: laterMeetings)
        return all
    }

    /// The meeting that's currently active or coming up next, given a
    /// reference date. Walks `todayMeetings()` and returns the first
    /// entry whose end is in the future. Lets surfaces advance through
    /// the cached meeting list as the day progresses without needing
    /// a fresh Graph refresh — back-to-back meetings transition the
    /// moment the previous one ends.
    public func currentOrNextMeeting(referenceDate: Date) -> SnapshotMeeting? {
        todayMeetings().first { $0.end > referenceDate }
    }

    /// The meetings remaining after the currently-active or next one —
    /// drives the "Later Today" list. Returns whatever's left in the
    /// future-tense slice once the active meeting has been removed.
    public func remainingLaterMeetings(referenceDate: Date) -> [SnapshotMeeting] {
        let upcoming = todayMeetings().filter { $0.end > referenceDate }
        return Array(upcoming.dropFirst())
    }

    /// Future meeting start times today, used by widget timeline
    /// providers to add re-render entries at each transition point so
    /// the widget swaps to the right meeting at the exact moment one
    /// starts. Filters to dates strictly after `referenceDate`.
    public func upcomingMeetingStartDates(after referenceDate: Date) -> [Date] {
        todayMeetings()
            .map(\.start)
            .filter { $0 > referenceDate }
    }

    /// Decode the snapshot last written to an App Group, or nil if none
    /// is stored yet (or it can't be opened/decoded). The single read
    /// path shared by the widget timeline, the widget's status actions,
    /// the Control Center value providers, and the app's intent-driven
    /// patch. Watch surfaces pass `watchAppGroupIdentifier` to read the
    /// snapshot pushed from the phone over WatchConnectivity.
    public static func loadFromAppGroup(suite: String = appGroupIdentifier) -> BlickSnapshot? {
        guard let defaults = UserDefaults(suiteName: suite),
              let data = defaults.data(forKey: userDefaultsKey) else { return nil }
        return try? JSONDecoder().decode(BlickSnapshot.self, from: data)
    }

    /// Encode and write the snapshot to an App Group. Returns `true` on
    /// success so callers can log a failure with their own logger. The
    /// single write path shared by the app's refresh, the app's
    /// intent-driven patch, the widget's status actions, and the watch's
    /// session receiver (which passes `watchAppGroupIdentifier`).
    @discardableResult
    public func saveToAppGroup(suite: String = appGroupIdentifier) -> Bool {
        guard let data = try? JSONEncoder().encode(self),
              let defaults = UserDefaults(suiteName: suite) else {
            return false
        }
        defaults.set(data, forKey: Self.userDefaultsKey)
        return true
    }

    /// Reload the widget timelines and (iOS 18+) the Out-of-Office Control
    /// Center toggle. Surfaces drive themselves from the App Group snapshot,
    /// so a reload after a write is what makes a change visible.
    public static func reloadStatusSurfaces() {
        WidgetCenter.shared.reloadAllTimelines()
        #if os(iOS)
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadControls(ofKind: ControlKind.outOfOffice)
        }
        #endif
    }

    /// Patch the last-written snapshot's presence/OOO fields and reload
    /// surfaces. Used after an intent-driven mutation when the caller
    /// doesn't have a full summary to rebuild the snapshot from — it
    /// updates the fields the surfaces care about and leaves the rest
    /// alone. Reloads even if no snapshot was found, so an empty App
    /// Group at least nudges the surfaces to refetch.
    public static func patchAndReload(presence: Presence, isOutOfOffice: Bool) {
        if let existing = loadFromAppGroup() {
            existing
                .settingStatus(presence: presence, isOutOfOffice: isOutOfOffice)
                .saveToAppGroup()
        }
        reloadStatusSurfaces()
    }

    /// Patch one account's presence in the last-written snapshot and reload
    /// surfaces; the overall presence follows the accounts' agreement.
    public static func patchAndReload(account: String, presence: Presence, isOutOfOffice: Bool, suite: String = appGroupIdentifier) {
        if let existing = loadFromAppGroup(suite: suite) {
            existing
                .settingStatus(account: account, presence: presence, isOutOfOffice: isOutOfOffice)
                .saveToAppGroup(suite: suite)
        }
        reloadStatusSurfaces()
    }

    public func settingStatuses(_ outcomes: [String: StatusFanOut.Outcome]) -> BlickSnapshot {
        outcomes.keys.sorted().reduce(self) { snapshot, account in
            guard let readBack = outcomes[account]?.readBack else { return snapshot }
            return snapshot.settingStatus(account: account, presence: readBack.presence, isOutOfOffice: readBack.isOutOfOffice)
        }
    }

    public static func patchAndReload(_ outcomes: [String: StatusFanOut.Outcome], suite: String = appGroupIdentifier) {
        loadFromAppGroup(suite: suite)?
            .settingStatuses(outcomes)
            .saveToAppGroup(suite: suite)
        reloadStatusSurfaces()
    }

    /// Default auto-reply text used only when Graph reports an empty
    /// message at OOO toggle-on time. Anything the user previously set
    /// (via Outlook web, for instance) is preserved.
    public static let defaultOutOfOfficeMessage =
        "I'm currently out of the office and will respond when I return."

    /// Identifier shared between the main app and the widget extension
    /// for the App Group container both can read/write.
    public static let appGroupIdentifier = "group.com.excelano.checkin"
    /// Identifier shared between the watch app and its widget extension.
    /// Distinct from the phone's group because App Groups don't sync
    /// across devices — the watch keeps its own copy of the snapshot
    /// after `WatchSessionReceiver` decodes the WatchConnectivity push.
    public static let watchAppGroupIdentifier = "group.com.excelano.checkin.watch"
    /// Key inside the App Group's UserDefaults where the encoded
    /// snapshot is stored.
    public static let userDefaultsKey = "snapshot"
    /// App Group keys for the MSAL config the widget needs to build an
    /// instance matching the app's, so it can read the shared token cache.
    /// The app writes these; a custom Azure registration set in the app's
    /// private UserDefaults wouldn't otherwise be visible to the extension.
    public static let effectiveClientIDKey = "effectiveClientID"
    public static let effectiveAuthorityKey = "effectiveAuthority"
}
