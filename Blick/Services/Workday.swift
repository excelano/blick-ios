// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickKit
import Foundation
import UserNotifications
import os

struct WorkdayTotals {
    let unreadEmails: Int
    let unreadChats: Int
    let remainingMeetings: Int
    let nextMeeting: Meeting?
    let laterToday: [Meeting]
    let summary: BlickSummary?
    let presence: PresenceAgreement?
}

@MainActor @Observable
final class Workday {
    nonisolated static let allAccounts = "*"
    nonisolated static let agendaDayCount = Inbox.agendaDayCount
    nonisolated static let defaultDailyBriefMinute = 7 * 60 + 30

    let accounts: Accounts
    private(set) var inboxes: [String: Inbox] = [:]

    @ObservationIgnored var phoneConnectivity: PhoneConnectivity?

    private let makeInbox: (AccountSession) -> Inbox
    private var viewedChoice: String?
    private var emailOwners = OwnerMemory<String>()
    private var chatOwners = OwnerMemory<String>()
    private var meetingOwners = OwnerMemory<String>()
    private var combinedUndo: Inbox.UndoableBulkAction?
    private var ownTransientMessage: Inbox.TransientMessage?

    @ObservationIgnored private var publishScheduled = false
    @ObservationIgnored private var changeCount = 0
    @ObservationIgnored private var badgeTask: Task<Void, Never>?
    @ObservationIgnored private var transientExpiryTask: Task<Void, Never>?
    @ObservationIgnored private var didRequestBadgeAuthorization = false
    @ObservationIgnored private let dailyBriefNotification = DailyBriefNotification()
    @ObservationIgnored private let logger = Logger(subsystem: "com.excelano.checkin", category: "workday")

    private static let transientMessageExpirySeconds: Double = 6

    init(accounts: Accounts, makeInbox: @escaping (AccountSession) -> Inbox) {
        self.accounts = accounts
        self.makeInbox = makeInbox
        viewedChoice = UserDefaults.standard.string(forKey: AppStorageKey.viewedAccount)
        syncInboxes()
        observeAccounts()
        if inboxes.isEmpty { inboxChanged() }
    }

    var viewed: String {
        get {
            let list = accounts.accounts
            if let viewedChoice,
               viewedChoice == Self.allAccounts ? list.count > 1 : list.contains(where: { $0.id == viewedChoice }) {
                return viewedChoice
            }
            return list.count == 1 ? list[0].id : Self.allAccounts
        }
        set {
            viewedChoice = newValue
            UserDefaults.standard.set(newValue, forKey: AppStorageKey.viewedAccount)
        }
    }

    var isMerged: Bool {
        accounts.accounts.count > 1 && viewed == Self.allAccounts
    }

    var inScope: [Inbox] {
        if isMerged { return openInboxList }
        return inboxes[viewed].map { [$0] } ?? []
    }

    var accountsNeedingSignIn: [Account] {
        accounts.accounts.filter { accounts.sessions[$0.id]?.needsSignIn ?? true }
    }

    private var openInboxes: [(account: Account, inbox: Inbox)] {
        accounts.accounts.compactMap { account in
            inboxes[account.id].map { (account: account, inbox: $0) }
        }
    }

    private var openInboxList: [Inbox] {
        openInboxes.map { $0.inbox }
    }

    private var single: Inbox? {
        let scope = inScope
        return scope.count == 1 ? scope[0] : nil
    }

    func owner(ofEmail id: String) -> Inbox? {
        if let owner = emailOwners.owner(of: id).flatMap({ inboxes[$0] }) { return owner }
        return openInboxList.first { $0.reminders[id] != nil }
    }

    func owner(ofChat chatId: String) -> Inbox? {
        chatOwners.owner(of: chatId).flatMap { inboxes[$0] }
    }

    func owner(ofMeeting id: String) -> Inbox? {
        meetingOwners.owner(of: id).flatMap { inboxes[$0] }
    }

    func tag(forEmail id: String) -> String? {
        tag(of: owner(ofEmail: id))
    }

    func tag(forChat chatId: String) -> String? {
        tag(of: owner(ofChat: chatId))
    }

    func tag(forMeeting id: String) -> String? {
        tag(of: owner(ofMeeting: id))
    }

    private func tag(of owner: Inbox?) -> String? {
        guard isMerged, let owner else { return nil }
        return accounts.label(for: owner.accountID)
    }

    private func recordOwners() {
        let open = openInboxes
        emailOwners.record(open.map { entry in
            (account: entry.account.id, keys: entry.inbox.summary?.emails.map(\.id) ?? [])
        })
        chatOwners.record(open.map { entry in
            (account: entry.account.id, keys: entry.inbox.summary?.chats.compactMap(\.chatId) ?? [])
        })
        meetingOwners.record(open.map { entry in
            (account: entry.account.id, keys: entry.inbox.allKnownMeetings.map(\.id))
        })
    }

    private func forgetOwners(of account: String) {
        emailOwners.forget(account: account)
        chatOwners.forget(account: account)
        meetingOwners.forget(account: account)
    }

    var summary: BlickSummary? { mergedSummary(inScope) }

    var showingAllEmails: Bool {
        inScope.first?.showingAllEmails ?? UserDefaults.standard.bool(forKey: AppStorageKey.showingAllEmails)
    }

    var lastRefreshFailed: Bool { inScope.contains { $0.lastRefreshFailed } }

    var pendingUndo: Inbox.UndoableBulkAction? {
        (inScope.map(\.pendingUndo) + [combinedUndo])
            .compactMap { $0 }
            .max { $0.registeredAt < $1.registeredAt }
    }

    var transientMessage: Inbox.TransientMessage? {
        (inScope.map(\.transientMessage) + [ownTransientMessage])
            .compactMap { $0 }
            .max { $0.shownAt < $1.shownAt }
    }

    var activeBulkActivity: Inbox.BulkActivity? {
        inScope.lazy.compactMap(\.activeBulkActivity).first
    }

    var starredSenders: [StarredSender] {
        var seen = Set<String>()
        return openInboxList
            .flatMap(\.starredSenders)
            .filter { seen.insert($0.address).inserted }
            .sorted {
                let byName = $0.displayName.localizedCaseInsensitiveCompare($1.displayName)
                return byName == .orderedSame ? $0.address < $1.address : byName == .orderedAscending
            }
    }

    var reminders: [String: Date] {
        inScope.reduce(into: [:]) { result, inbox in
            result.merge(inbox.reminders) { first, _ in first }
        }
    }

    var workingHours: WorkingHours? { inScope.first?.workingHours }

    var customStatusMessage: String { inScope.first?.customStatusMessage ?? "" }

    var presenceAgreement: PresenceAgreement? { agreement(inScope) }

    var currentPresence: Presence {
        switch presenceAgreement {
        case .agreed(let presence, _): return presence
        case .mixed(let presences): return presences[0].presence
        case nil: return .unknown
        }
    }

    var isOutOfOffice: Bool {
        switch presenceAgreement {
        case .agreed(_, let isOutOfOffice): return isOutOfOffice
        case .mixed(let presences): return presences[0].isOutOfOffice
        case nil: return false
        }
    }

    var unreadEmailCount: Int { summary?.totalUnreadEmails ?? 0 }

    var unreadChatCount: Int { summary?.chats.count ?? 0 }

    var remainingMeetingCount: Int { inScope.reduce(0) { $0 + $1.remainingMeetingCount } }

    func unreadCount(fromSenderMatching query: String) -> Int {
        inScope.reduce(0) { $0 + $1.unreadCount(fromSenderMatching: query) }
    }

    var userMailDomain: String { inScope.first?.userMailDomain ?? "" }

    var currentUserMail: String { inScope.first?.currentUserMail ?? "" }

    var currentUserDomain: String? { inScope.first?.currentUserDomain }

    var recentPageSize: Int { GraphClient.recentPageSize }

    func isStarred(_ email: Email) -> Bool {
        owner(ofEmail: email.id)?.isStarred(email) ?? false
    }

    func isStarredName(_ displayName: String) -> Bool {
        inScope.contains { $0.isStarredName(displayName) }
    }

    func recipientSuggestions() -> [AddressBookEntry] {
        if let single { return single.recipientSuggestions() }
        let own = Set(openInboxList.map { $0.currentUserMail.lowercased() })
        var seen = Set<String>()
        return inScope
            .flatMap { $0.recipientSuggestions() }
            .filter { !own.contains($0.address.lowercased()) && seen.insert($0.address.lowercased()).inserted }
    }

    var nextMeeting: Meeting? { todayMeetings(inScope).first }

    var laterToday: [Meeting] { Array(todayMeetings(inScope).dropFirst()) }

    var agendaMeetings: [Meeting] {
        if let single { return single.agendaMeetings }
        let conflicts = conflictKeys(inScope)
        return MergeOrder.earliestFirst(
            inScope.map { inbox in inbox.agendaMeetings.map { flagged($0, of: inbox, conflicts) } },
            date: \.start)
    }

    var allKnownMeetings: [Meeting] {
        if let single { return single.allKnownMeetings }
        return Array(meetingsById.values)
    }

    func currentMeeting(at referenceDate: Date) -> Meeting? {
        todayMeetings(inScope).first { $0.end > referenceDate }
    }

    func remainingLaterToday(at referenceDate: Date) -> [Meeting] {
        Array(todayMeetings(inScope).filter { $0.end > referenceDate }.dropFirst())
    }

    func meeting(withId id: String) -> Meeting? {
        if let single { return single.meeting(withId: id) }
        guard let owner = owner(ofMeeting: id) else { return nil }
        return meetingsById[Self.meetingKey(owner.accountID, id)]
    }

    func meetingMatching(_ email: Email) -> Meeting? {
        if let single { return single.meetingMatching(email) }
        guard let owner = owner(ofEmail: email.id),
              let meeting = owner.meetingMatching(email) else { return nil }
        return flagged(meeting, of: owner, conflictKeys(inScope))
    }

    private var meetingsById: [String: Meeting] {
        let conflicts = conflictKeys(inScope)
        var all: [String: Meeting] = [:]
        for inbox in inScope {
            for meeting in inbox.allKnownMeetings {
                all[Self.meetingKey(inbox.accountID, meeting.id)] = flagged(meeting, of: inbox, conflicts)
            }
        }
        return all
    }

    private static func meetingKey(_ account: String, _ id: String) -> String {
        "\(account)/\(id)"
    }

    private func flagged(_ meeting: Meeting, of inbox: Inbox, _ conflicts: Set<String>) -> Meeting {
        meeting.with(hasConflict: conflicts.contains(Self.meetingKey(inbox.accountID, meeting.id)))
    }

    private func conflictKeys(_ scope: [Inbox]) -> Set<String> {
        let candidates = scope.flatMap { inbox in
            inbox.allKnownMeetings.map {
                ConflictCandidate(account: inbox.accountID, id: $0.id, iCalUId: $0.iCalUId,
                                  start: $0.start, end: $0.end, isDeclined: $0.responseStatus == .declined)
            }
        }
        return Set(CrossAccountConflicts.conflicting(candidates).map { Self.meetingKey($0.account, $0.id) })
    }

    private func todayMeetings(_ scope: [Inbox]) -> [Meeting] {
        func today(_ inbox: Inbox) -> [Meeting] {
            (inbox.nextMeeting.map { [$0] } ?? []) + inbox.laterToday
        }
        if scope.count == 1 { return today(scope[0]) }
        let conflicts = conflictKeys(scope)
        return MergeOrder.earliestFirst(
            scope.map { inbox in today(inbox).map { flagged($0, of: inbox, conflicts) } },
            date: \.start)
    }

    private func mergedSummary(_ scope: [Inbox]) -> BlickSummary? {
        if scope.count == 1 { return scope[0].summary }
        let summaries = scope.compactMap(\.summary)
        guard !summaries.isEmpty else { return nil }
        return BlickSummary(
            emails: MergeOrder.newestFirst(summaries.map(\.emails), date: \.received),
            chats: MergeOrder.newestFirst(summaries.map(\.chats), date: \.sent),
            totalUnreadEmails: summaries.reduce(0) { $0 + $1.totalUnreadEmails })
    }

    private func agreement(_ scope: [Inbox]) -> PresenceAgreement? {
        PresenceAgreement.of(scope.map {
            AccountPresence(account: $0.accountID, label: accounts.label(for: $0.accountID),
                            presence: $0.currentPresence, isOutOfOffice: $0.isOutOfOffice)
        })
    }

    var totals: WorkdayTotals {
        let open = openInboxList
        let summary = mergedSummary(open)
        let today = todayMeetings(open)
        return WorkdayTotals(
            unreadEmails: summary?.totalUnreadEmails ?? 0,
            unreadChats: summary?.chats.count ?? 0,
            remainingMeetings: open.reduce(0) { $0 + $1.remainingMeetingCount },
            nextMeeting: today.first,
            laterToday: Array(today.dropFirst()),
            summary: summary,
            presence: agreement(open))
    }

    func refresh(fetchAllEmails: Bool = false) async {
        await refresh(openInboxList, fetchAllEmails: fetchAllEmails)
    }

    private func refresh(_ list: [Inbox], fetchAllEmails: Bool = false) async {
        await withTaskGroup(of: Void.self) { group in
            for inbox in list {
                group.addTask { await inbox.refresh(fetchAllEmails: fetchAllEmails) }
            }
        }
        await rescheduleDailyBrief()
    }

    func refreshIfStale(threshold: TimeInterval = 30) async {
        let before = changeCount
        await withTaskGroup(of: Void.self) { group in
            for inbox in openInboxList {
                group.addTask { await inbox.refreshIfStale(threshold: threshold) }
            }
        }
        if changeCount != before { await rescheduleDailyBrief() }
    }

    func refreshForIntent(fetchAllEmails: Bool = false) async throws {
        let open = openInboxList
        guard !open.isEmpty else { throw AuthError.signInRequired }
        let errors = await withTaskGroup(of: (any Error)?.self) { group in
            for inbox in open {
                group.addTask {
                    do {
                        try await inbox.refreshForIntent(fetchAllEmails: fetchAllEmails)
                        return nil
                    } catch {
                        return error
                    }
                }
            }
            var errors: [any Error] = []
            for await error in group {
                if let error { errors.append(error) }
            }
            return errors
        }
        if errors.count == open.count, let first = errors.first { throw first }
        await rescheduleDailyBrief()
    }

    private func observeAccounts() {
        withObservationTracking {
            for account in accounts.accounts {
                _ = accounts.sessions[account.id]?.needsSignIn
            }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.accountsChanged() }
        }
    }

    private func accountsChanged() {
        let opened = syncInboxes()
        if !opened.isEmpty {
            Task { await refresh(opened) }
        }
        observeAccounts()
    }

    @discardableResult
    private func syncInboxes() -> [Inbox] {
        let listed = Set(accounts.accounts.map(\.id))
        let signedIn = accounts.accounts.filter { accounts.sessions[$0.id].map { !$0.needsSignIn } ?? false }
        let keep = Set(signedIn.map(\.id))
        var dropped = false
        for (id, inbox) in inboxes where !keep.contains(id) {
            inbox.onChange = nil
            inboxes[id] = nil
            if !listed.contains(id) { forgetOwners(of: id) }
            dropped = true
        }
        var opened: [Inbox] = []
        for account in signedIn where inboxes[account.id] == nil {
            guard let session = accounts.sessions[account.id] else { continue }
            let inbox = makeInbox(session)
            inbox.onChange = { [weak self] in self?.inboxChanged() }
            inboxes[account.id] = inbox
            opened.append(inbox)
        }
        let labeled = accounts.accounts.count > 1
        for entry in openInboxes {
            entry.inbox.notificationLabel = labeled ? accounts.label(for: entry.account.id) : nil
        }
        if dropped { inboxChanged() }
        return opened
    }

    private func showTransient(_ text: String, kind: Inbox.TransientMessage.Kind) {
        ownTransientMessage = Inbox.TransientMessage(text: text, kind: kind)
        transientExpiryTask?.cancel()
        transientExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.transientMessageExpirySeconds))
            guard let self, !Task.isCancelled else { return }
            self.ownTransientMessage = nil
        }
    }

    private func inboxChanged() {
        changeCount += 1
        recordOwners()
        guard !publishScheduled else { return }
        publishScheduled = true
        Task { [weak self] in
            await Task.yield()
            self?.publish()
        }
    }

    private func publish() {
        publishScheduled = false
        let parts = openInboxes.compactMap { entry in
            entry.inbox.snapshotPart().map {
                (account: entry.account.id, label: accounts.label(for: entry.account.id), snapshot: $0)
            }
        }
        if parts.isEmpty {
            if inboxes.isEmpty {
                UserDefaults(suiteName: BlickSnapshot.appGroupIdentifier)?.removeObject(forKey: BlickSnapshot.userDefaultsKey)
                BlickSnapshot.reloadStatusSurfaces()
            }
        } else {
            let snapshot = BlickSnapshot.merged(parts, now: .now)
            if snapshot.saveToAppGroup() {
                BlickSnapshot.reloadStatusSurfaces()
                phoneConnectivity?.push(snapshot)
            } else {
                logger.error("publish: couldn't encode or open App Group defaults")
            }
        }
        let previousBadge = badgeTask
        badgeTask = Task {
            await previousBadge?.value
            await updateAppBadge()
        }
    }

    func publishSolarClock(_ clock: SolarClock?) {
        guard clock != SolarClock.load() else { return }
        SolarClock.save(clock)
        BlickSnapshot.reloadStatusSurfaces()
        phoneConnectivity?.pushFromAppGroup()
    }

    private func updateAppBadge() async {
        let summaries = openInboxList.compactMap(\.summary)
        guard !summaries.isEmpty || inboxes.isEmpty else { return }
        let count = summaries.reduce(0) { $0 + $1.totalUnreadEmails + $1.chats.count }
        let center = UNUserNotificationCenter.current()
        if !didRequestBadgeAuthorization {
            didRequestBadgeAuthorization = true
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.badge])
            }
        }
        try? await center.setBadgeCount(count)
    }

    func rescheduleDailyBrief() async {
        let defaults = UserDefaults.standard
        dailyBriefNotification.clear()
        let open = openInboxes
        let summaries = open.compactMap { $0.inbox.summary }
        guard defaults.bool(forKey: AppStorageKey.dailyBrief), !summaries.isEmpty else { return }
        let minute = defaults.object(forKey: AppStorageKey.dailyBriefMinute) as? Int ?? Self.defaultDailyBriefMinute
        let weekdaysOnly = defaults.object(forKey: AppStorageKey.dailyBriefWeekdaysOnly) as? Bool ?? true
        let calendar = Calendar.current
        guard let fire = DailyBrief.nextFireDate(after: .now, minuteOfDay: minute, weekdaysOnly: weekdaysOnly),
              let dayEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: fire)) else { return }
        let labeled = accounts.accounts.count > 1
        var meetings: [DailyBrief.Meeting] = []
        for entry in open {
            let found: [Meeting]
            do {
                found = try await entry.inbox.meetings(from: fire, to: dayEnd)
            } catch {
                logger.error("daily brief meetings failed: \(error.localizedDescription, privacy: .public)")
                continue
            }
            let label = labeled ? accounts.label(for: entry.account.id) : nil
            meetings += found.filter { $0.start >= fire }.map { .init(subject: $0.subject, start: $0.start, label: label) }
        }
        let brief = DailyBrief.compose(
            meetings: meetings,
            unreadEmails: summaries.reduce(0) { $0 + $1.totalUnreadEmails },
            unreadChats: summaries.reduce(0) { $0 + $1.chats.count },
            timeStyle: { $0.formatted(date: .omitted, time: .shortened) }
        )
        await dailyBriefNotification.schedule(brief, at: fire)
    }

    func enableDailyBrief() async -> Bool {
        let granted = await NotificationAuthorization.request()
        if granted { await rescheduleDailyBrief() }
        return granted
    }
}
