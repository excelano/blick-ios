// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickKit
import Foundation
import KlartextUI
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

    var currentPresence: Presence { presence.leading.presence }

    var isOutOfOffice: Bool { presence.leading.isOutOfOffice }
}

extension Optional<PresenceAgreement> {
    var leading: (presence: Presence, isOutOfOffice: Bool) {
        switch self {
        case .agreed(let presence, let isOutOfOffice): (presence, isOutOfOffice)
        case .mixed(let presences): (presences[0].presence, presences[0].isOutOfOffice)
        case nil: (.unknown, false)
        }
    }
}

struct ChatCursor {
    fileprivate let links: [String: URL]
}

enum WorkdayError: LocalizedError {
    case ownerNotFound
    case signInInProgress

    var errorDescription: String? {
        switch self {
        case .ownerNotFound: Workday.ownerNotFoundText
        case .signInInProgress: "Finish the other sign-in first."
        }
    }
}

@MainActor @Observable
final class Workday {
    nonisolated static let allAccounts = "*"
    nonisolated static let agendaDayCount = Inbox.agendaDayCount
    nonisolated static let defaultDailyBriefMinute = 7 * 60 + 30
    nonisolated static let ownerNotFoundText = "Couldn't complete that."
    nonisolated static let newAccount = "+"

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
    private var lastSender: String?
    private(set) var signingIn: String?

    @ObservationIgnored private var removing: Set<String> = []
    @ObservationIgnored private var publishScheduled = false
    @ObservationIgnored private var changeCount = 0
    @ObservationIgnored private var badgeTask: Task<Void, Never>?
    @ObservationIgnored private var transientExpiryTask: Task<Void, Never>?
    @ObservationIgnored private var undoExpiryTask: Task<Void, Never>?
    @ObservationIgnored private var didRequestBadgeAuthorization = false
    @ObservationIgnored private let dailyBriefNotification = DailyBriefNotification()
    @ObservationIgnored private let logger = Logger(subsystem: "com.excelano.checkin", category: "workday")

    private static let transientMessageExpirySeconds: Double = 6
    private static let undoExpirySeconds: Double = 8

    init(accounts: Accounts, makeInbox: @escaping (AccountSession) -> Inbox) {
        self.accounts = accounts
        self.makeInbox = makeInbox
        viewedChoice = UserDefaults.standard.string(forKey: AppStorageKey.viewedAccount)
        lastSender = UserDefaults.standard.string(forKey: AppStorageKey.lastSenderAccount)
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

    private struct Ownership {
        let inbox: Inbox?
        let isRemoved: Bool
    }

    private func ownership(ofEmail id: String) -> Ownership {
        if let owner = emailOwners.owner(of: id).flatMap({ inboxes[$0] }) { return Ownership(inbox: owner, isRemoved: false) }
        if emailOwners.isForgotten(id) { return Ownership(inbox: nil, isRemoved: true) }
        return Ownership(inbox: openInboxList.first { $0.reminders[id] != nil }, isRemoved: false)
    }

    private func ownership(ofChat chatId: String?) -> Ownership {
        guard let chatId else { return Ownership(inbox: nil, isRemoved: false) }
        return Ownership(inbox: chatOwners.owner(of: chatId).flatMap { inboxes[$0] }, isRemoved: chatOwners.isForgotten(chatId))
    }

    private func ownership(ofMeeting id: String) -> Ownership {
        Ownership(inbox: meetingOwners.owner(of: id).flatMap { inboxes[$0] }, isRemoved: meetingOwners.isForgotten(id))
    }

    func owner(ofEmail id: String) -> Inbox? { ownership(ofEmail: id).inbox }

    func owner(ofChat chatId: String) -> Inbox? { ownership(ofChat: chatId).inbox }

    func owner(ofMeeting id: String) -> Inbox? { ownership(ofMeeting: id).inbox }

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

    var accountsFailingRefresh: [String] {
        inScope.filter(\.lastRefreshFailed).map { accounts.label(for: $0.accountID) }
    }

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

    var currentPresence: Presence { presenceAgreement.leading.presence }

    var isOutOfOffice: Bool { presenceAgreement.leading.isOutOfOffice }

    var unreadEmailCount: Int { summary?.totalUnreadEmails ?? 0 }

    var unreadChatCount: Int { summary?.chats.count ?? 0 }

    var remainingMeetingCount: Int { inScope.reduce(0) { $0 + $1.remainingMeetingCount } }

    func unreadCount(fromSenderMatching query: String) -> Int {
        openInboxList.reduce(0) { $0 + $1.unreadCount(fromSenderMatching: query) }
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
                                  start: $0.start, end: $0.end, isDeclined: $0.responseStatus == .declined,
                                  isAllDay: $0.isAllDay)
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
        let signedIn = accounts.accounts.filter {
            !removing.contains($0.id) && accounts.sessions[$0.id].map { !$0.needsSignIn } ?? false
        }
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
        for entry in openInboxes {
            accounts.updateProfile(entry.account.id, address: entry.inbox.currentUserMail,
                                   displayName: entry.inbox.currentUserDisplayName)
        }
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
            meetings += found.filter { !$0.isAllDay && $0.start >= fire }.map { .init(subject: $0.subject, start: $0.start, label: label) }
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

    // MARK: - Accounts

    func removeAccount(_ id: String) async {
        removing.insert(id)
        defer { removing.remove(id) }
        let inbox = inboxes[id] ?? accounts.sessions[id].map(makeInbox)
        inbox?.onChange = nil
        inboxes[id] = nil
        forgetOwners(of: id)
        await inbox?.close()
        let watchSignIn = WatchSignIn.shared
        if !DemoMode.isActive, watchSignIn.state != .notSignedIn, watchSignIn.accountID(among: accounts.accounts) == id {
            watchSignIn.signOut()
        }
        accounts.remove(id)
        if viewedChoice == id { viewed = Self.allAccounts }
        if lastSender == id { setLastSender(nil) }
        syncInboxes()
        inboxChanged()
    }

    func addAccount(clientID: String, tenantID: String) async throws {
        guard signingIn == nil else { throw WorkdayError.signInInProgress }
        signingIn = Self.newAccount
        defer { signingIn = nil }
        _ = try await accounts.add(clientID: clientID, tenantID: tenantID)
    }

    func signIn(_ id: String) async throws {
        guard let session = accounts.sessions[id] else { throw WorkdayError.ownerNotFound }
        guard signingIn == nil else { return }
        signingIn = id
        defer { signingIn = nil }
        try await session.signIn()
        let opened = syncInboxes()
        if !opened.isEmpty { await refresh(opened) }
    }

    // MARK: - Routing

    private func lookup(_ found: Ownership) -> Inbox? {
        if let inbox = found.inbox { return inbox }
        guard !found.isRemoved, accounts.accounts.count == 1 else { return nil }
        return openInboxList.first
    }

    private func route(_ found: Ownership) -> Inbox? {
        if let inbox = lookup(found) { return inbox }
        showTransient(Self.ownerNotFoundText, kind: .error)
        return nil
    }

    private func requireRoute(_ found: Ownership) throws -> Inbox {
        guard let inbox = route(found) else { throw WorkdayError.ownerNotFound }
        return inbox
    }

    private func requireQuietRoute(_ found: Ownership) throws -> Inbox {
        guard let inbox = lookup(found) else { throw WorkdayError.ownerNotFound }
        return inbox
    }

    private func emailOwner(_ id: String) -> Inbox? { route(ownership(ofEmail: id)) }

    private func chatOwner(_ chatId: String) -> Inbox? { route(ownership(ofChat: chatId)) }

    func account(ofEmail id: String) -> String? { lookup(ownership(ofEmail: id))?.accountID }

    func account(ofChat chatId: String) -> String? { lookup(ownership(ofChat: chatId))?.accountID }

    func userMailDomain(forEmail id: String) -> String {
        lookup(ownership(ofEmail: id))?.userMailDomain ?? ""
    }

    func currentUserMail(forEmail id: String) -> String {
        lookup(ownership(ofEmail: id))?.currentUserMail ?? ""
    }

    func currentUserMail(forAccount account: String?) -> String {
        senderInbox(account)?.currentUserMail ?? ""
    }

    func currentUserDomain(forAccount account: String?) -> String? {
        senderInbox(account)?.currentUserDomain
    }

    func adopt(emailId: String, account: String) {
        guard accounts.accounts.contains(where: { $0.id == account }), inboxes[account] != nil else { return }
        emailOwners.record([(account: account, keys: [emailId])])
    }

    private func remember(emails: [Email], of inbox: Inbox) {
        emailOwners.record([(account: inbox.accountID, keys: emails.map(\.id))])
    }

    private func remember(chats: [ChatMessage], of inbox: Inbox) {
        chatOwners.record([(account: inbox.accountID, keys: chats.compactMap(\.chatId))])
    }

    private func settle<T>(_ scope: [Inbox],
                           _ call: @escaping @Sendable @MainActor (Inbox) async throws -> T) async -> [Result<T, any Error>] {
        await withTaskGroup(of: (Int, Result<T, any Error>).self) { group in
            for (index, inbox) in scope.enumerated() {
                group.addTask {
                    do {
                        return (index, .success(try await call(inbox)))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var results: [(Int, Result<T, any Error>)] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private func gather<T>(_ scope: [Inbox], reportingFailures: Bool = false,
                           _ call: @escaping @Sendable @MainActor (Inbox) async throws -> T) async throws -> [(inbox: Inbox, value: T)] {
        let results = await settle(scope, call)
        var found: [(inbox: Inbox, value: T)] = []
        var failed: [String] = []
        var firstError: (any Error)?
        for (inbox, result) in zip(scope, results) {
            switch result {
            case .success(let value):
                found.append((inbox: inbox, value: value))
            case .failure(let error):
                failed.append(inbox.accountID)
                if firstError == nil { firstError = error }
            }
        }
        if found.isEmpty, let firstError { throw firstError }
        if reportingFailures, !failed.isEmpty {
            showTransient(couldNotUpdate(failed), kind: .error)
        }
        return found
    }

    private func couldNotUpdate(_ failed: [String]) -> String {
        "Couldn't update \(failed.map { accounts.label(for: $0) }.joined(separator: ", "))."
    }

    // MARK: - Email

    func markRead(emailId: String) async {
        await emailOwner(emailId)?.markRead(emailId: emailId)
    }

    func markUnread(_ email: Email) async {
        await emailOwner(email.id)?.markUnread(email)
    }

    func setFlagged(_ flagged: Bool, emailId: String) async {
        await emailOwner(emailId)?.setFlagged(flagged, emailId: emailId)
    }

    func disposeEmail(_ email: Email, to destination: String, verb: String) async {
        await emailOwner(email.id)?.disposeEmail(email, to: destination, verb: verb)
    }

    func archiveEmail(_ email: Email) async {
        await emailOwner(email.id)?.archiveEmail(email)
    }

    func deleteEmail(_ email: Email) async {
        await emailOwner(email.id)?.deleteEmail(email)
    }

    func moveEmail(_ email: Email, to folder: MailFolder) async {
        await emailOwner(email.id)?.moveEmail(email, to: folder)
    }

    func mailFolders(for email: Email) async throws -> [MailFolder] {
        try await requireRoute(ownership(ofEmail: email.id)).mailFolders()
    }

    func fetchEmailContent(emailId: String) async throws -> EmailContent {
        try await requireRoute(ownership(ofEmail: emailId)).fetchEmailContent(emailId: emailId)
    }

    func downloadAttachment(emailId: String, attachmentId: String) async throws -> Data {
        try await requireRoute(ownership(ofEmail: emailId)).downloadAttachment(emailId: emailId, attachmentId: attachmentId)
    }

    func emailPlainText(emailId: String) async throws -> String {
        try await requireRoute(ownership(ofEmail: emailId)).emailPlainText(emailId: emailId)
    }

    func star(_ email: Email) {
        emailOwner(email.id)?.star(email)
    }

    func unstar(_ email: Email) {
        emailOwner(email.id)?.unstar(address: email.fromAddress)
    }

    func star(displayName: String, address: String) {
        for inbox in openInboxList { inbox.star(displayName: displayName, address: address) }
    }

    func unstar(address: String) {
        for inbox in openInboxList { inbox.unstar(address: address) }
    }

    func remind(_ email: Email, at date: Date) async {
        await emailOwner(email.id)?.remind(email, at: date)
    }

    func cancelReminder(emailId: String) async {
        await emailOwner(emailId)?.cancelReminder(emailId: emailId)
    }

    func reloadReminders() async {
        _ = await settle(openInboxList) { await $0.reloadReminders() }
    }

    func setShowingAllEmails(_ show: Bool) async {
        _ = await settle(openInboxList) { await $0.setShowingAllEmails(show) }
    }

    // MARK: - Chats

    func markChatRead(_ chat: ChatMessage) async {
        guard let chatId = chat.chatId else { return }
        await chatOwner(chatId)?.markChatRead(chat)
    }

    func markChatUnread(_ chat: ChatMessage) async {
        guard let chatId = chat.chatId else { return }
        await chatOwner(chatId)?.markChatUnread(chat)
    }

    func fetchChatThread(chatId: String) async throws -> ChatThread {
        try await requireRoute(ownership(ofChat: chatId)).fetchChatThread(chatId: chatId)
    }

    func chatThreadText(chatId: String) async throws -> String {
        try await requireRoute(ownership(ofChat: chatId)).chatThreadText(chatId: chatId)
    }

    func sendChatMessage(chatId: String, content: String) async throws {
        try await requireRoute(ownership(ofChat: chatId)).sendChatMessage(chatId: chatId, content: content)
    }

    func setChatReadFromBrowse(_ isRead: Bool, chat: ChatMessage) async throws {
        try await requireRoute(ownership(ofChat: chat.chatId)).setChatReadFromBrowse(isRead, chat: chat)
    }

    // MARK: - Meetings

    func respondToMeeting(_ response: MeetingResponse, meetingId: String? = nil) async {
        guard let id = meetingId ?? nextMeeting?.id else { return }
        await route(ownership(ofMeeting: id))?.respondToMeeting(response, meetingId: id)
    }

    func deleteMeeting(meetingId: String) async {
        await route(ownership(ofMeeting: meetingId))?.deleteMeeting(meetingId: meetingId)
    }

    func refreshAgenda(days: Int = Workday.agendaDayCount) async throws {
        _ = try await gather(inScope) { try await $0.refreshAgenda(days: days) }
    }

    // MARK: - Compose

    var sendingAccounts: [Account] { openInboxes.map(\.account) }

    var defaultSenderAccount: String? {
        if !isMerged { return inboxes[viewed] == nil ? nil : viewed }
        if let lastSender, inboxes[lastSender] != nil { return lastSender }
        return openInboxes.first?.account.id
    }

    private func senderInbox(_ account: String?) -> Inbox? {
        (account ?? defaultSenderAccount).flatMap { inboxes[$0] }
    }

    private func requireSender(_ account: String?) throws -> Inbox {
        guard let inbox = senderInbox(account) else {
            showTransient(Self.ownerNotFoundText, kind: .error)
            throw WorkdayError.ownerNotFound
        }
        return inbox
    }

    private func setLastSender(_ account: String?) {
        lastSender = account
        UserDefaults.standard.set(account, forKey: AppStorageKey.lastSenderAccount)
    }

    func replyAllToEmail(emailId: String, comment: String, attachments: [OutgoingAttachment] = []) async throws {
        try await requireRoute(ownership(ofEmail: emailId))
            .replyAllToEmail(emailId: emailId, comment: comment, attachments: attachments)
    }

    func forwardEmail(emailId: String, comment: String, to: [String],
                      attachments: [OutgoingAttachment] = []) async throws {
        try await requireRoute(ownership(ofEmail: emailId))
            .forwardEmail(emailId: emailId, comment: comment, to: to, attachments: attachments)
    }

    func sendNewEmail(subject: String, body: String,
                      to: [String], cc: [String], bcc: [String],
                      attachments: [OutgoingAttachment] = [],
                      from account: String? = nil) async throws {
        let inbox = try requireSender(account)
        try await inbox.sendNewEmail(subject: subject, body: body, to: to, cc: cc, bcc: bcc, attachments: attachments)
        setLastSender(inbox.accountID)
    }

    func startChat(withEmails emails: [String], message: String, from account: String? = nil) async throws {
        let inbox = try requireSender(account)
        try await inbox.startChat(withEmails: emails, message: message)
        setLastSender(inbox.accountID)
    }

    func startChat(replyingTo emailId: String, withEmails emails: [String], message: String) async throws {
        try await requireQuietRoute(ownership(ofEmail: emailId)).startChat(withEmails: emails, message: message)
    }

    func scheduleMeeting(subject: String, notes: String, start: Date, end: Date,
                         attendees: [String], teams: Bool, from account: String? = nil) async throws {
        let inbox = try requireSender(account)
        try await inbox.scheduleMeeting(subject: subject, notes: notes, start: start, end: end,
                                        attendees: attendees, teams: teams)
        setLastSender(inbox.accountID)
    }

    func freeBusy(for attendees: [String], from start: Date, to end: Date,
                  account: String? = nil) async throws -> [String: FreeBusy] {
        try await requireSender(account).freeBusy(for: attendees, from: start, to: end)
    }

    // MARK: - Browse and search

    func searchEmails(_ query: String) async throws -> [Email] {
        let found = try await gather(inScope, reportingFailures: true) { try await $0.searchEmails(query) }
        for page in found { remember(emails: page.value, of: page.inbox) }
        if found.count == 1 { return found[0].value }
        return MergeOrder.newestFirst(found.map(\.value), date: \.received)
    }

    func recentInbox(from boundary: GraphClient.InboxPageBoundary? = nil) async throws -> [Email] {
        let pages = try await gather(inScope, reportingFailures: true) { try await $0.recentInbox(from: boundary) }
        for page in pages { remember(emails: page.value, of: page.inbox) }
        if pages.count == 1 { return pages[0].value }
        return Array(MergeOrder.newestFirst(pages.map(\.value), date: \.received).prefix(recentPageSize))
    }

    func recentChats(after cursor: ChatCursor? = nil) async throws -> (chats: [ChatMessage], cursor: ChatCursor?) {
        let links = cursor?.links ?? [:]
        let scope = cursor == nil ? inScope : inScope.filter { links[$0.accountID] != nil }
        let pages = try await gather(scope) { try await $0.recentChats(after: links[$0.accountID]) }
        var next: [String: URL] = [:]
        for inbox in scope {
            next[inbox.accountID] = links[inbox.accountID]
        }
        for page in pages {
            remember(chats: page.value.chats, of: page.inbox)
            next[page.inbox.accountID] = page.value.nextLink
        }
        return (chats: MergeOrder.newestFirst(pages.map(\.value.chats), date: \.sent),
                cursor: next.isEmpty ? nil : ChatCursor(links: next))
    }

    func setEmailReadFromBrowse(_ isRead: Bool, emailId: String, wasUnread: Bool) async throws {
        try await requireRoute(ownership(ofEmail: emailId))
            .setEmailReadFromBrowse(isRead, emailId: emailId, wasUnread: wasUnread)
    }

    func setEmailFlaggedFromBrowse(_ flagged: Bool, emailId: String) async throws {
        try await requireRoute(ownership(ofEmail: emailId)).setEmailFlaggedFromBrowse(flagged, emailId: emailId)
    }

    // MARK: - Bulk

    func markAllVisibleRead() async {
        await fanOut { await $0.markAllVisibleRead() }
    }

    func markOtherInboxRead() async {
        await fanOut { await $0.markOtherInboxRead() }
    }

    func markMeetingNoticesRead() async {
        await fanOut { await $0.markMeetingNoticesRead() }
    }

    func markMailingListsRead() async {
        await fanOut { await $0.markMailingListsRead() }
    }

    func markExternalSendersRead() async {
        await fanOut { await $0.markExternalSendersRead() }
    }

    func markAllFromSenderRead(_ address: String) async {
        await fanOut { await $0.markAllFromSenderRead(address) }
    }

    func markAllWithSubjectRead(_ subject: String) async {
        await fanOut { await $0.markAllWithSubjectRead(subject) }
    }

    func setFlaggedAllVisible(_ flagged: Bool) async {
        await fanOut { await $0.setFlaggedAllVisible(flagged) }
    }

    func markTodayUnread() async {
        await fanOut { await $0.markTodayUnread() }
    }

    func markFlaggedUnread() async {
        await fanOut { await $0.markFlaggedUnread() }
    }

    func markTodayChatsUnread() async {
        await fanOut { await $0.markTodayChatsUnread() }
    }

    private func fanOut(_ action: @escaping @Sendable @MainActor (Inbox) async -> Void) async {
        let scope = inScope
        guard scope.count > 1 else {
            if let inbox = scope.first { await action(inbox) }
            return
        }
        let before = scope.map { $0.pendingUndo?.registeredAt }
        let started = Date()
        _ = await settle(scope, action)
        let acted = scope.indices.filter { index in
            scope[index].pendingUndo.map { $0.registeredAt != before[index] } ?? false
        }
        guard !acted.isEmpty else { return }
        for index in scope.indices where !acted.contains(index) {
            if let note = scope[index].transientMessage, note.kind == .info, note.shownAt >= started {
                scope[index].dismissTransientMessage()
            }
        }
        guard acted.count > 1,
              let describe = scope[acted[0]].pendingUndo?.describe else { return }
        let parts = acted.compactMap { scope[$0].takePendingUndo() }
        setCombinedUndo(Inbox.UndoableBulkAction(
            count: parts.reduce(0) { $0 + $1.count },
            describe: describe,
            undo: {
                for part in parts { await part.undo() }
            }
        ))
    }

    // MARK: - Undo and transient messages

    private func setCombinedUndo(_ action: Inbox.UndoableBulkAction) {
        combinedUndo = action
        undoExpiryTask?.cancel()
        undoExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.undoExpirySeconds))
            guard let self, !Task.isCancelled else { return }
            self.combinedUndo = nil
        }
    }

    private func clearCombinedUndo() {
        undoExpiryTask?.cancel()
        undoExpiryTask = nil
        combinedUndo = nil
    }

    func performUndo() async {
        guard let action = pendingUndo else { return }
        guard let source = inScope.first(where: { $0.pendingUndo?.registeredAt == action.registeredAt }) else {
            dismissUndo()
            await action.undo()
            return
        }
        clearCombinedUndo()
        for inbox in openInboxList where inbox !== source { inbox.dismissUndo() }
        await source.performUndo()
    }

    func dismissUndo() {
        clearCombinedUndo()
        for inbox in openInboxList { inbox.dismissUndo() }
    }

    func dismissTransientMessage() {
        transientExpiryTask?.cancel()
        transientExpiryTask = nil
        ownTransientMessage = nil
        for inbox in openInboxList { inbox.dismissTransientMessage() }
    }

    // MARK: - Presence, Out of Office and status message

    @discardableResult
    func setPresence(_ presence: Presence) async -> Bool {
        (try? await everyAccount { await $0.setPresence(presence) }) ?? false
    }

    @discardableResult
    func setOutOfOffice(_ on: Bool) async -> Bool {
        (try? await everyAccount { await $0.setOutOfOffice(on) }) ?? false
    }

    func setCustomStatusMessage(_ message: String) async {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try? await everyAccount { inbox in
            await inbox.setCustomStatusMessage(message)
            return inbox.customStatusMessage == trimmed
        }
    }

    func applyPresence(_ presence: Presence) async throws {
        try await everyAccount { inbox in
            try await inbox.applyPresence(presence)
            return true
        }
    }

    func applyOutOfOffice(_ on: Bool) async throws {
        try await everyAccount { inbox in
            try await inbox.applyOutOfOffice(on)
            return true
        }
    }

    func applyFocusPresence(_ presence: Presence?) async throws {
        try await everyAccount { inbox in
            try await inbox.applyFocusPresence(presence)
            return true
        }
    }

    func reconcileAutomaticPresence() async {
        _ = await settle(openInboxList) { await $0.reconcileAutomaticPresence() }
    }

    func loadWorkingHours() async {
        _ = await settle(openInboxList) { await $0.loadWorkingHours() }
    }

    @discardableResult
    private func everyAccount(_ change: @escaping @Sendable @MainActor (Inbox) async throws -> Bool) async throws -> Bool {
        let open = openInboxes
        guard !open.isEmpty else { throw AuthError.signInRequired }
        let results = await settle(open.map(\.inbox), change)
        let failing = zip(open, results).filter { (try? $0.1.get()) != true }.map(\.0)
        let failed = failing.map(\.account.id)
        if !failed.isEmpty, accounts.accounts.count > 1 {
            for entry in failing { entry.inbox.dismissTransientMessage() }
            showTransient(couldNotUpdate(failed), kind: .error)
        }
        guard failed.count == open.count else { return true }
        for case .failure(let error) in results { throw error }
        return false
    }

    // MARK: - Notifications

    func enableMeetingNotifications() async -> Bool {
        guard await NotificationAuthorization.request() else { return false }
        _ = await settle(openInboxList) { await $0.enableMeetingNotifications() }
        return true
    }

    func disableMeetingNotifications() async {
        _ = await settle(openInboxList) { await $0.disableMeetingNotifications() }
    }

    func enableMessageNudges() async -> Bool {
        await NotificationAuthorization.request()
    }

    // MARK: - Watch relay

    private func watchOwnership(_ byOwner: Ownership, account: String?) -> Ownership {
        switch WatchItemRoute.decide(itemAccount: account, listed: accounts.accounts.map(\.id), open: Set(inboxes.keys)) {
        case .byOwner: byOwner
        case .account(let id): Ownership(inbox: inboxes[id], isRemoved: false)
        case .drop: Ownership(inbox: nil, isRemoved: true)
        }
    }

    private func watchEmailOwner(_ id: String, account: String?) -> Inbox? {
        route(watchOwnership(ownership(ofEmail: id), account: account))
    }

    private func watchChatOwner(_ chatId: String, account: String?) -> Inbox? {
        route(watchOwnership(ownership(ofChat: chatId), account: account))
    }

    func markEmailReadFromWatch(emailId: String, account: String?) async {
        await watchEmailOwner(emailId, account: account)?.markEmailReadFromWatch(emailId: emailId)
    }

    func markEmailUnreadFromWatch(emailId: String, account: String?) async {
        await watchEmailOwner(emailId, account: account)?.markEmailUnreadFromWatch(emailId: emailId)
    }

    func markChatReadFromWatch(chatId: String, account: String?) async {
        await watchChatOwner(chatId, account: account)?.markChatReadFromWatch(chatId: chatId)
    }

    func markChatUnreadFromWatch(chatId: String, account: String?) async {
        await watchChatOwner(chatId, account: account)?.markChatUnreadFromWatch(chatId: chatId)
    }

    func setEmailFlaggedFromWatch(emailId: String, account: String?, isFlagged: Bool) async {
        await watchEmailOwner(emailId, account: account)?.setEmailFlaggedFromWatch(emailId: emailId, isFlagged: isFlagged)
    }

    func replyToEmailFromWatch(emailId: String, account: String?, text: String) async -> Bool {
        await watchEmailOwner(emailId, account: account)?.replyToEmailFromWatch(emailId: emailId, text: text) ?? false
    }

    func replyToChatFromWatch(chatId: String, account: String?, text: String) async -> Bool {
        await watchChatOwner(chatId, account: account)?.replyToChatFromWatch(chatId: chatId, text: text) ?? false
    }

    func emailTextForWatch(emailId: String, account: String?) async -> String? {
        try? await watchEmailOwner(emailId, account: account)?.emailPlainText(emailId: emailId)
    }

    func chatTextForWatch(chatId: String, account: String?) async -> String? {
        try? await watchChatOwner(chatId, account: account)?.chatThreadText(chatId: chatId)
    }

    func recentEmailsForWatch() async -> [SnapshotEmail] {
        let pages = (try? await gather(openInboxList) { await $0.recentEmailsForWatch() }) ?? []
        let tagged = pages.map { page in
            emailOwners.record([(account: page.inbox.accountID, keys: page.value.map(\.id))])
            return page.value.map {
                SnapshotEmail(id: $0.id, sender: $0.sender, subject: $0.subject, preview: $0.preview,
                              received: $0.received, isFlagged: $0.isFlagged, isRead: $0.isRead,
                              account: page.inbox.accountID)
            }
        }
        return Array(MergeOrder.newestFirst(tagged, date: \.received).prefix(Inbox.watchExtendedCap))
    }

    func recentChatsForWatch() async -> [SnapshotChat] {
        let pages = (try? await gather(openInboxList) { await $0.recentChatsForWatch() }) ?? []
        let tagged = pages.map { page in
            chatOwners.record([(account: page.inbox.accountID, keys: page.value.map(\.id))])
            return page.value.map {
                SnapshotChat(id: $0.id, sender: $0.sender, preview: $0.preview, sent: $0.sent,
                             isRead: $0.isRead, account: page.inbox.accountID)
            }
        }
        return Array(MergeOrder.newestFirst(tagged, date: \.sent).prefix(Inbox.watchExtendedCap))
    }
}
