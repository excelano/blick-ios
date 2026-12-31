// MailIntents.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import AppIntents
import BlickKit

@AppIntent(schema: .mail.archiveMail)
struct ArchiveMailIntent: AppIntent {
    var entities: [MailMessageEntity]

    @Dependency var workday: Workday

    @MainActor
    func perform() async throws -> some IntentResult {
        try await workday.changeMail(entities.map(\.id)) { email, inbox in
            try await inbox.fileEmail(email, to: WellKnownFolder.archive)
        }
        return .result()
    }
}

@AppIntent(schema: .mail.deleteMail)
struct DeleteMailIntent: AppIntent, DeleteIntent {
    var entities: [MailMessageEntity]

    @Dependency var workday: Workday

    @MainActor
    func perform() async throws -> some IntentResult {
        try await workday.changeMail(entities.map(\.id)) { email, inbox in
            try await inbox.fileEmail(email, to: WellKnownFolder.deletedItems)
        }
        return .result()
    }
}

@AppIntent(schema: .mail.updateMail)
struct UpdateMailIntent: AppIntent {
    var target: [MailMessageEntity]
    var isRead: Bool?
    var isFlagged: Bool?
    var isJunk: Bool?
    var mailbox: MailboxEntity?

    @Dependency var workday: Workday

    @MainActor
    func perform() async throws -> some IntentResult {
        let destination = mailbox.flatMap { AccountItemID($0.id) }
        if let destination, target.contains(where: { AccountItemID($0.id)?.account != destination.account }) {
            throw MailIntentError.otherAccount
        }
        let folder = destination?.item ?? isJunk.map { $0 ? WellKnownFolder.junk : WellKnownFolder.inbox }

        try await workday.changeMail(target.map(\.id)) { [isRead, isFlagged] email, inbox in
            var email = email
            if let isRead, isRead != email.isRead {
                try await inbox.setEmailReadFromBrowse(isRead, emailId: email.id, wasUnread: !email.isRead)
                email = email.with(isRead: isRead)
            }
            if let isFlagged, isFlagged != email.isFlagged {
                try await inbox.setEmailFlaggedFromBrowse(isFlagged, emailId: email.id)
                email = email.with(isFlagged: isFlagged)
            }
            // Last, because a move gives the message a new id.
            if let folder { try await inbox.fileEmail(email, to: folder) }
        }
        return .result()
    }
}

nonisolated enum MailIntentError: Error, CustomLocalizedStringResourceConvertible {
    case otherAccount
    case notChanged(failed: Int, total: Int)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .otherAccount:
            "A message can only move to a folder in its own account."
        case .notChanged(let failed, let total):
            "\(StatusSpeech.mailChangeFailure(failed: failed, of: total))"
        }
    }
}

extension Workday {
    /// Reads from every open account, whichever one the app has in view. Fails
    /// only when no account answers.
    func mailForIntents<T>(_ read: @MainActor (Account, Inbox) async throws -> [T]) async throws -> [T] {
        guard !openInboxes.isEmpty else { throw AuthError.signInRequired }
        var found: [T] = []
        var errors: [any Error] = []
        for (account, inbox) in openInboxes {
            do {
                found += try await read(account, inbox)
            } catch {
                errors.append(error)
            }
        }
        if errors.count == openInboxes.count, let first = errors.first { throw first }
        return found
    }

    /// Runs one change on each message, going on past a failure so one bad
    /// message does not hold up the rest, then reports how many were left.
    func changeMail(_ ids: [String], _ change: @MainActor (Email, Inbox) async throws -> Void) async throws {
        guard !openInboxes.isEmpty else { throw AuthError.signInRequired }
        var failed = 0
        for id in ids {
            do {
                guard let id = AccountItemID(id), let inbox = inboxes[id.account],
                      let email = try await inbox.email(withId: id.item) else { throw WorkdayError.ownerNotFound }
                try await change(email, inbox)
            } catch {
                failed += 1
            }
        }
        if failed > 0 { throw MailIntentError.notChanged(failed: failed, total: ids.count) }
    }
}
