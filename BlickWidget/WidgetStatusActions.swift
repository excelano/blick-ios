// WidgetStatusActions.swift
// BlickWidget
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickGraph
import BlickKit
import Foundation
import os

private let log = Logger(subsystem: "com.excelano.checkin", category: "widget")

/// Backs the `StatusActions` the widget extension registers for its
/// interactive presence / Out-of-Office controls. Each action builds a
/// `GraphCore` over `WidgetTokenProvider` (so all of its Graph work shares one
/// token acquire), issues the mutation, then patches the App Group snapshot so
/// the widget reflects the change. On failure the prior snapshot is left
/// untouched and a reload lets the toggle settle back to it.
struct WidgetStatusActions: Sendable {
    /// Set the user's preferred presence (or clear to auto for `.unknown`),
    /// keeping Blick's presence session alive so Graph honors the override.
    /// Mirrors `Inbox.setPresence`, including turning Out of Office off when a
    /// presence is explicitly chosen.
    func applyPresence(_ presence: Presence) async throws {
        let accounts = AccountsStore().load()
        guard !accounts.isEmpty else {
            let outcome = await Self.apply(
                presence,
                core: GraphCore(tokenProvider: WidgetTokenProvider()),
                sessionId: legacyRegistration().clientID,
                store: PreferredPresenceStore(),
                wasOutOfOffice: BlickSnapshot.loadFromAppGroup()?.isOutOfOffice == true
            )
            try Self.finishLegacy(outcome)
            return
        }
        let current = Self.currentStatus(of: accounts)
        let outcomes = await StatusFanOut.run(accounts) { account in
            await Self.apply(
                presence,
                core: GraphCore(tokenProvider: WidgetTokenProvider(account: account)),
                sessionId: account.clientID,
                store: PreferredPresenceStore(account: account.id),
                wasOutOfOffice: current[account.id]?.isOutOfOffice == true
            )
        }
        try Self.finish(outcomes)
    }

    /// Turn Outlook automatic replies on or off. Snapshot written once on
    /// success, left untouched on failure.
    func applyOutOfOffice(_ on: Bool) async throws {
        let accounts = AccountsStore().load()
        guard !accounts.isEmpty else {
            let outcome = await Self.apply(
                outOfOffice: on,
                core: GraphCore(tokenProvider: WidgetTokenProvider()),
                presence: BlickSnapshot.loadFromAppGroup()?.presence ?? .unknown
            )
            try Self.finishLegacy(outcome)
            return
        }
        let current = Self.currentStatus(of: accounts)
        let outcomes = await StatusFanOut.run(accounts) { account in
            await Self.apply(
                outOfOffice: on,
                core: GraphCore(tokenProvider: WidgetTokenProvider(account: account)),
                presence: current[account.id]?.presence ?? .unknown
            )
        }
        try Self.finish(outcomes)
    }

    private static func apply(
        _ presence: Presence,
        core: GraphCore,
        sessionId: String,
        store: PreferredPresenceStore,
        wasOutOfOffice: Bool
    ) async -> StatusFanOut.Outcome {
        do {
            // Choosing a presence also clears Out of Office, matching the
            // picker. Do it first so the presence read-back isn't tinted by
            // the Out-of-Office overlay.
            if wasOutOfOffice {
                do {
                    try await core.disableAutomaticReplies()
                } catch {
                    log.error("OOO disable failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            let result = try await core.applyPreferredPresence(presence, sessionId: sessionId, store: store)
            guard result.honored else {
                log.error("applyPresence not honored")
                return .failed
            }
            return .applied(result.effective, isOutOfOffice: false)
        } catch {
            log.error("applyPresence failed: \(error.localizedDescription, privacy: .public)")
            return outcome(for: error)
        }
    }

    private static func apply(outOfOffice on: Bool, core: GraphCore, presence: Presence) async -> StatusFanOut.Outcome {
        do {
            if on {
                try await core.enableAutomaticReplies(defaultMessage: BlickSnapshot.defaultOutOfOfficeMessage)
            } else {
                try await core.disableAutomaticReplies()
            }
            return .applied(presence, isOutOfOffice: on)
        } catch {
            log.error("applyOutOfOffice failed: \(error.localizedDescription, privacy: .public)")
            return outcome(for: error)
        }
    }

    private static func outcome(for error: Error) -> StatusFanOut.Outcome {
        (error as? WidgetTokenError) == .needsSignIn ? .needsSignIn : .failed
    }

    private static func currentStatus(of accounts: [Account]) -> [String: (presence: Presence, isOutOfOffice: Bool)] {
        let snapshot = BlickSnapshot.loadFromAppGroup()
        let overall = (presence: snapshot?.presence ?? .unknown, isOutOfOffice: snapshot?.isOutOfOffice ?? false)
        return Dictionary(uniqueKeysWithValues: accounts.map { account in
            let own = snapshot?.accountPresences?.first { $0.account == account.id }
            return (account.id, own.map { (presence: $0.presence, isOutOfOffice: $0.isOutOfOffice) } ?? overall)
        })
    }

    private static func finish(_ outcomes: [String: StatusFanOut.Outcome]) throws {
        guard StatusFanOut.succeeded(outcomes) else {
            BlickSnapshot.reloadStatusSurfaces()
            throw StatusActionError.applyFailed
        }
        for case let (account, .applied(presence, isOutOfOffice)) in outcomes {
            BlickSnapshot.patchAndReload(account: account, presence: presence, isOutOfOffice: isOutOfOffice)
        }
    }

    private static func finishLegacy(_ outcome: StatusFanOut.Outcome) throws {
        guard case .applied(let presence, let isOutOfOffice) = outcome else {
            BlickSnapshot.reloadStatusSurfaces()
            throw StatusActionError.applyFailed
        }
        BlickSnapshot.patchAndReload(presence: presence, isOutOfOffice: isOutOfOffice)
    }
}
