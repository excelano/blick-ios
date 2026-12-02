// WatchSessionReceiver.swift
// BlickWatch Watch App
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickGraph
import BlickKit
import Foundation
import SwiftUI
import WatchConnectivity
import WidgetKit
import os

/// Watch-side WatchConnectivity link. Receives the encoded status
/// snapshot from the phone and forwards it to the glance and the watch
/// widgets. Also sends user-originated presence / Out-of-Office actions
/// back to the phone, where Inbox runs the actual Graph call.
///
/// This class holds no Microsoft credentials. The snapshot it stores in the
/// watch App Group is the same non-credential status payload the iOS widget
/// already reads from the phone's App Group. When the user has signed the
/// watch in, `WatchTokenProvider` holds the watch's own token and the refresh
/// falls back to Graph when the phone is out of reach.
@Observable
final class WatchSessionReceiver: NSObject {
    /// Most recently received snapshot. The glance reads this directly;
    /// the watch widgets read from the App Group (which this class
    /// keeps in sync with `snapshot`).
    private(set) var snapshot: BlickSnapshot?
    private(set) var solarClock: SolarClock?
    /// True once the WCSession has activated. Until then we can't
    /// reliably check `isReachable` or queue user-info.
    private(set) var isActivated: Bool = false
    private(set) var notice: String?

    @ObservationIgnored private let logger = Logger(subsystem: "com.excelano.checkin.watch", category: "session-receiver")

    override init() {
        super.init()
        #if DEBUG
        // Demo/screenshot mode: show the sample day directly, no phone link.
        if DemoMode.isActive {
            let demo = DemoSnapshot.snapshot
            Task { @MainActor in self.snapshot = demo }
            demo.saveToAppGroup(suite: BlickSnapshot.watchAppGroupIdentifier)
            return
        }
        #endif
        // Load any previously-pushed snapshot so the glance has something
        // to show on cold launch before a fresh push arrives.
        let initial = BlickSnapshot.loadFromAppGroup(suite: BlickSnapshot.watchAppGroupIdentifier)
        let initialClock = SolarClock.load(suite: BlickSnapshot.watchAppGroupIdentifier)
        Task { @MainActor in
            self.snapshot = initial
            self.solarClock = initialClock
        }
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// Send a presence change to the phone. Live message when reachable,
    /// `transferUserInfo` fallback otherwise (queued until the next
    /// reachable connection). The phone is the only side that talks to
    /// Graph; the canonical confirmation is the snapshot push that comes
    /// back after the mutation.
    func sendPresence(_ presence: Presence) {
        send(Self.presencePayload(presence))
    }

    @MainActor
    func setPresence(_ presence: Presence) async -> String? {
        await sendStatus(Self.presencePayload(presence))
    }

    private static func presencePayload(_ presence: Presence) -> [String: Any] {
        [WireKey.actionKind: ActionKind.setPresence.rawValue, WireKey.presence: presence.rawValue]
    }

    /// Send an Out-of-Office toggle to the phone. Same delivery
    /// semantics as `sendPresence`.
    func sendOutOfOffice(_ on: Bool) {
        send(Self.outOfOfficePayload(on))
    }

    @MainActor
    func setOutOfOffice(_ on: Bool) async -> String? {
        await sendStatus(Self.outOfOfficePayload(on))
    }

    private static func outOfOfficePayload(_ on: Bool) -> [String: Any] {
        [WireKey.actionKind: ActionKind.setOutOfOffice.rawValue, WireKey.outOfOfficeOn: on]
    }

    /// Tell the phone the user read an email on the watch (opening it there
    /// marks it read, as on the phone). Fire-and-forget: queued via
    /// `transferUserInfo` if the phone is away, and the phone re-pushes a
    /// snapshot so the unread list drops it.
    func sendMarkEmailRead(id: String, account: String?) {
        send([WireKey.actionKind: ActionKind.markEmailRead.rawValue, WireKey.id: id], account: account)
    }

    /// Tell the phone the user read a chat on the watch. Same semantics.
    func sendMarkChatRead(id: String, account: String?) {
        send([WireKey.actionKind: ActionKind.markChatRead.rawValue, WireKey.id: id], account: account)
    }

    /// Flip an email back to unread from the wrist. Fire-and-forget, like the
    /// mark-read path; the Graph state changes right away and the phone's list
    /// reconciles on its next refresh.
    func sendMarkEmailUnread(id: String, account: String?) {
        send([WireKey.actionKind: ActionKind.markEmailUnread.rawValue, WireKey.id: id], account: account)
    }

    /// Flip a chat back to unread from the wrist. Same semantics.
    func sendMarkChatUnread(id: String, account: String?) {
        send([WireKey.actionKind: ActionKind.markChatUnread.rawValue, WireKey.id: id], account: account)
    }

    /// Flag or unflag an email from the wrist. Fire-and-forget; the phone runs
    /// the Graph call and re-pushes the snapshot.
    func sendSetEmailFlag(id: String, account: String?, flagged: Bool) {
        send([
            WireKey.actionKind: ActionKind.setEmailFlagged.rawValue,
            WireKey.id: id,
            WireKey.flagged: flagged
        ], account: account)
    }

    /// Outcome of a watch-initiated refresh request, used by the glance
    /// to decide whether to surface a "Phone unreachable" hint after
    /// the pull-to-refresh spinner finishes.
    enum RefreshResult {
        /// A fresh snapshot landed before the wait window expired.
        case refreshed
        /// The phone isn't reachable right now — there's no way to ask
        /// it to refresh until the link comes back.
        case phoneUnreachable
        /// The request was sent but no fresh snapshot arrived inside
        /// the wait window. Treated like unreachable from the user's
        /// perspective: the data on screen hasn't moved.
        case timedOut
    }

    /// Ask the phone for a fresh refresh. Returns when a new snapshot
    /// lands (detected by the `updatedAt` advancing), when the wait
    /// window expires, or immediately when the phone isn't reachable.
    /// Drives the glance's `.refreshable` modifier — its spinner stays
    /// up until this returns, so the user sees it stop exactly when
    /// fresh data arrives.
    @MainActor
    func sendRefreshRequest() async -> RefreshResult {
        guard WCSession.isSupported() else { return .phoneUnreachable }
        let session = WCSession.default
        // On glance open this request often races WCSession activation:
        // the link comes up a beat after the view appears, so a bare
        // reachability check here false-flags a connection that's about
        // to succeed. Give it a short grace window to finish activating
        // and become reachable before declaring the phone unreachable.
        let reachableDeadline = Date().addingTimeInterval(3)
        while Date() < reachableDeadline {
            if session.activationState == .activated, session.isReachable { break }
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard session.activationState == .activated, session.isReachable else {
            return await refreshStandalone() ? .refreshed : .phoneUnreachable
        }
        let before = snapshot?.updatedAt
        session.sendMessage(
            [WireKey.actionKind: ActionKind.refresh.rawValue],
            replyHandler: nil,
            errorHandler: { [weak self] error in
                guard let self else { return }
                Task { @MainActor in
                    self.logger.error("refresh sendMessage failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        )
        let start = Date()
        while Date().timeIntervalSince(start) < 10 {
            if let updatedAt = snapshot?.updatedAt, updatedAt != before {
                return .refreshed
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return .timedOut
    }

    /// Fetch the snapshot from Graph with the watch's own token, for when the
    /// phone is out of reach. A no-op until the user has signed the watch in
    /// from Settings on the iPhone.
    @MainActor
    private func refreshStandalone() async -> Bool {
        guard await WatchStandalone.isAvailable else { return false }
        do {
            let fresh = try await WatchStandalone.snapshot()
            let account = await WatchTokenProvider.shared.accountID
            guard let refreshed = BlickSnapshot.standaloneRefreshed(current: snapshot, fresh: fresh, watchAccount: account) else {
                return false
            }
            apply(refreshed)
            return true
        } catch {
            logger.error("standalone refresh failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Ask the phone for a full email body. Returns the text, or nil when the
    /// phone isn't reachable or the fetch fails — the reader then falls back to
    /// the snapshot preview it already has.
    @MainActor
    func requestEmailBody(id: String, account: String?) async -> String? {
        if let body = await requestBody(kind: .fetchEmailBody, id: id, account: account) { return body }
        return await standalone(on: account) { try await WatchStandalone.emailText(id: id) }
    }

    /// Ask the phone for a chat's recent transcript. Same fallback semantics.
    @MainActor
    func requestChatBody(id: String, account: String?) async -> String? {
        if let body = await requestBody(kind: .fetchChatBody, id: id, account: account) { return body }
        return await standalone(on: account) { try await WatchStandalone.chatText(id: id) }
    }

    /// Ask the phone for the recent inbox (read + unread) to browse deeper than
    /// the pushed unread front. Returns nil when the phone isn't reachable or
    /// the fetch fails, so the list keeps showing what it already has.
    @MainActor
    func requestMoreEmails() async -> [SnapshotEmail]? {
        guard let data = await requestItems(kind: .fetchMoreEmails) else {
            return await standalone { try await WatchStandalone.recentEmails() }
        }
        return try? JSONDecoder().decode([SnapshotEmail].self, from: data)
    }

    /// Ask the phone for recent chats (read + unread). Same semantics.
    @MainActor
    func requestMoreChats() async -> [SnapshotChat]? {
        guard let data = await requestItems(kind: .fetchMoreChats) else {
            return await standalone { try await WatchStandalone.recentChats() }
        }
        return try? JSONDecoder().decode([SnapshotChat].self, from: data)
    }

    @MainActor
    private func requestItems(kind: ActionKind) async -> Data? {
        guard WCSession.isSupported() else { return nil }
        let session = WCSession.default
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            if session.activationState == .activated, session.isReachable { break }
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard session.activationState == .activated, session.isReachable else { return nil }
        return await withCheckedContinuation { continuation in
            session.sendMessage(
                [WireKey.actionKind: kind.rawValue],
                replyHandler: { reply in
                    continuation.resume(returning: reply[WireKey.items] as? Data)
                },
                errorHandler: { _ in
                    continuation.resume(returning: nil)
                }
            )
        }
    }

    enum ReplyOutcome {
        case sent
        case failed
        case needsPhone
    }

    /// Send an email reply-all from the wrist and wait for the phone's ack.
    @MainActor
    func sendReplyEmail(id: String, account: String?, text: String) async -> ReplyOutcome {
        if let acknowledged = await sendReply(kind: .replyEmail, id: id, account: account, text: text) { return acknowledged ? .sent : .failed }
        return await standaloneReply(on: account) { try await WatchStandalone.replyToEmail(id: id, text: text) }
    }

    /// Send a Teams chat reply from the wrist. Same ack semantics.
    @MainActor
    func sendReplyChat(id: String, account: String?, text: String) async -> ReplyOutcome {
        if let acknowledged = await sendReply(kind: .replyChat, id: id, account: account, text: text) { return acknowledged ? .sent : .failed }
        return await standaloneReply(on: account) { try await WatchStandalone.replyToChat(id: id, text: text) }
    }

    @MainActor
    private func standaloneReply(on account: String?, _ work: () async throws -> Void) async -> ReplyOutcome {
        guard await canActStandalone(on: account) else { return .needsPhone }
        return await standalone(work) != nil ? .sent : .failed
    }

    @MainActor
    private func sendReply(kind: ActionKind, id: String, account: String?, text: String) async -> Bool? {
        guard WCSession.isSupported() else { return nil }
        let session = WCSession.default
        // Same activation/reachability grace window the body fetch uses.
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            if session.activationState == .activated, session.isReachable { break }
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard session.activationState == .activated, session.isReachable else { return nil }
        return await withCheckedContinuation { continuation in
            session.sendMessage(
                Self.tagged([WireKey.actionKind: kind.rawValue, WireKey.id: id, WireKey.text: text], account: account),
                replyHandler: { reply in
                    continuation.resume(returning: reply[WireKey.ok] as? Bool ?? false)
                },
                errorHandler: { _ in
                    continuation.resume(returning: false)
                }
            )
        }
    }

    @MainActor
    private func requestBody(kind: ActionKind, id: String, account: String?) async -> String? {
        guard WCSession.isSupported() else { return nil }
        let session = WCSession.default
        // Same activation/reachability grace window the refresh request uses:
        // the link often comes up a beat after a view appears.
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            if session.activationState == .activated, session.isReachable { break }
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard session.activationState == .activated, session.isReachable else { return nil }
        return await withCheckedContinuation { continuation in
            session.sendMessage(
                Self.tagged([WireKey.actionKind: kind.rawValue, WireKey.id: id], account: account),
                replyHandler: { reply in
                    continuation.resume(returning: reply[WireKey.body] as? String)
                },
                errorHandler: { _ in
                    continuation.resume(returning: nil)
                }
            )
        }
    }

    private static func tagged(_ payload: [String: Any], account: String?) -> [String: Any] {
        guard let account else { return payload }
        return payload.merging([WireKey.account: account]) { current, _ in current }
    }

    private func send(_ payload: [String: Any], account: String? = nil) {
        let payload = Self.tagged(payload, account: account)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            session.transferUserInfo(payload)
            return
        }
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { [weak self] error in
                guard let self else { return }
                Task { @MainActor in
                    self.logger.error("sendMessage failed, falling back to transferUserInfo: \(error.localizedDescription, privacy: .public)")
                    session.transferUserInfo(payload)
                }
            }
        } else {
            nonisolated(unsafe) let payload = payload
            Task { @MainActor in _ = await sendWhilePhoneAway(payload, account: account) }
        }
    }

    @MainActor
    private func sendStatus(_ payload: [String: Any]) async -> String? {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              !WCSession.default.isReachable else {
            send(payload)
            return nil
        }
        return await sendWhilePhoneAway(payload, account: nil)
    }

    @MainActor
    private func sendWhilePhoneAway(_ payload: [String: Any], account: String?) async -> String? {
        guard await canActStandalone(on: account) else {
            announce(Self.needsPhoneText)
            WCSession.default.transferUserInfo(payload)
            return nil
        }
        let own = await watchAccountPresence()
        let wasOutOfOffice = own?.isOutOfOffice ?? snapshot?.isOutOfOffice ?? false
        guard await standalone({ try await WatchStandalone.perform(payload, wasOutOfOffice: wasOutOfOffice) }) != nil else {
            WCSession.default.transferUserInfo(payload)
            return nil
        }
        Task { @MainActor in _ = await refreshStandalone() }
        guard let own, Self.statusKinds.contains(payload[WireKey.actionKind] as? String ?? "") else { return nil }
        announce("Set for \(own.label) only")
        return own.label
    }

    private static let needsPhoneText = "Needs your iPhone"
    private static let statusKinds: Set = [ActionKind.setPresence.rawValue, ActionKind.setOutOfOffice.rawValue]

    @MainActor
    private func canActStandalone(on account: String?) async -> Bool {
        WatchStandaloneScope.canAct(itemAccount: account,
                                    watchAccount: await WatchTokenProvider.shared.accountID,
                                    severalAccounts: snapshot?.accountPresences != nil)
    }

    @MainActor
    private func watchAccountPresence() async -> AccountPresence? {
        guard let account = await WatchTokenProvider.shared.accountID else { return nil }
        return snapshot?.accountPresences?.first { $0.account == account }
    }

    @MainActor
    private func announce(_ text: String) {
        notice = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if notice == text { notice = nil }
        }
    }

    @MainActor
    private func standalone<T>(on account: String?, _ work: () async throws -> T) async -> T? {
        guard await canActStandalone(on: account) else { return nil }
        return await standalone(work)
    }

    @MainActor
    private func standalone<T>(_ work: () async throws -> T) async -> T? {
        guard await WatchStandalone.isAvailable else { return nil }
        do {
            return try await work()
        } catch {
            logger.error("standalone call failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Writes a pushed context to the App Group and reloads the watch widgets
    /// before returning, on the session's delegate queue. A background wake for
    /// WatchConnectivity ends once delivery finishes, so the complications must
    /// be current by then rather than after a hop to the main actor.
    fileprivate func receive(_ context: [String: Any]) {
        guard let data = context[WireKey.snapshot] as? Data else {
            logger.error("receive: missing snapshot payload")
            return
        }
        guard let decoded = try? JSONDecoder().decode(BlickSnapshot.self, from: data) else {
            logger.error("receive: failed to decode snapshot")
            return
        }
        let clock = (context[WireKey.solarClock] as? Data).flatMap { try? JSONDecoder().decode(SolarClock.self, from: $0) }
        SolarClock.save(clock, suite: BlickSnapshot.watchAppGroupIdentifier)
        Self.persist(decoded)
        Task { @MainActor in
            self.solarClock = clock
            self.snapshot = decoded
        }
    }

    @MainActor
    private func apply(_ newSnapshot: BlickSnapshot) {
        snapshot = newSnapshot
        Self.persist(newSnapshot)
    }

    private static func persist(_ snapshot: BlickSnapshot) {
        snapshot.saveToAppGroup(suite: BlickSnapshot.watchAppGroupIdentifier)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Holds a WatchConnectivity background wake open until the session has
    /// activated and handed over everything queued for the watch, capped so a
    /// session that never settles cannot hold the wake past its budget.
    @MainActor
    func receivePending() async {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline, !isActivated || WCSession.default.hasContentPending {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    enum WireKey {
        static let snapshot = "snapshot"
        static let solarClock = "solarClock"
        static let actionKind = "kind"
        static let presence = "presence"
        static let outOfOfficeOn = "on"
        static let id = "id"
        static let body = "body"
        static let flagged = "flagged"
        static let text = "text"
        static let ok = "ok"
        static let items = "items"
        static let account = "account"
    }

    enum ActionKind: String {
        case setPresence
        case setOutOfOffice
        case refresh
        case fetchEmailBody
        case fetchChatBody
        case markEmailRead
        case markChatRead
        case markEmailUnread
        case markChatUnread
        case setEmailFlagged
        case replyEmail
        case replyChat
        case fetchMoreEmails
        case fetchMoreChats
    }
}

extension WatchSessionReceiver: WCSessionDelegate {
    func session(_ session: WCSession,
                 activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        if let error {
            let message = error.localizedDescription
            Task { @MainActor in
                self.logger.error("activation error: \(message, privacy: .public)")
                self.isActivated = (activationState == .activated)
            }
            return
        }
        // Adopt the receivedApplicationContext that was waiting at
        // activation, so a watch launched after the phone has already
        // pushed sees the latest state immediately.
        let pending = session.receivedApplicationContext
        if !pending.isEmpty {
            receive(pending)
        }
        Task { @MainActor in
            self.isActivated = (activationState == .activated)
        }
    }

    func session(_ session: WCSession,
                 didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }

    func session(_ session: WCSession,
                 didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        nonisolated(unsafe) let message = message
        nonisolated(unsafe) let reply = replyHandler
        Task { @MainActor in
            reply(await WatchSignInRelay.shared.handle(message))
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if userInfo[WireKey.snapshot] != nil {
            receive(userInfo)
            return
        }
        nonisolated(unsafe) let userInfo = userInfo
        Task { @MainActor in
            _ = await WatchSignInRelay.shared.handle(userInfo)
        }
    }
}
