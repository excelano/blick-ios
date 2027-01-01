// MailEntities.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import AppIntents
import BlickKit
import Foundation

@AppEntity(schema: .mail.account)
struct MailAccountEntity: AppEntity {
    static let defaultQuery = MailAccountQuery()

    let id: String
    var name: String
    var emailAddress: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(emailAddress)")
    }

    init(_ account: Account) {
        id = account.id
        name = account.displayName
        emailAddress = account.address
    }

    struct MailAccountQuery: EntityQuery {
        @Dependency var workday: Workday

        @MainActor
        func entities(for identifiers: [String]) async throws -> [MailAccountEntity] {
            workday.accounts.accounts.filter { identifiers.contains($0.id) }.map(MailAccountEntity.init)
        }

        @MainActor
        func suggestedEntities() async throws -> [MailAccountEntity] {
            workday.accounts.accounts.map(MailAccountEntity.init)
        }
    }
}

@AppEntity(schema: .mail.mailbox)
struct MailboxEntity: AppEntity {
    static let defaultQuery = MailboxQuery()

    let id: String
    var name: String
    var account: MailAccountEntity

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(account.emailAddress)")
    }

    init(_ folder: MailFolder, of account: Account) {
        id = AccountItemID(account: account.id, item: folder.id).rawValue
        name = folder.displayName
        self.account = MailAccountEntity(account)
    }

    struct MailboxQuery: EntityStringQuery {
        @Dependency var workday: Workday

        @MainActor
        func entities(for identifiers: [String]) async throws -> [MailboxEntity] {
            var found: [MailboxEntity] = []
            for id in identifiers.compactMap(AccountItemID.init) {
                guard let open = workday.openInboxes.first(where: { $0.account.id == id.account }) else { continue }
                found.append(MailboxEntity(try await open.inbox.mailFolder(id.item), of: open.account))
            }
            return found
        }

        @MainActor
        func entities(matching string: String) async throws -> [MailboxEntity] {
            try await suggestedEntities().filter { $0.name.localizedCaseInsensitiveContains(string) }
        }

        @MainActor
        func suggestedEntities() async throws -> [MailboxEntity] {
            try await workday.mailForIntents { account, inbox in
                try await inbox.mailFolders().map { MailboxEntity($0, of: account) }
            }
        }
    }
}

// The category schema is new in the iOS 27 SDK, which requires it of a message.
#if compiler(>=6.4)
@AppEnum(schema: .mail.category)
enum MailCategory: String, AppEnum {
    case focused
    case other

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .focused: "Focused",
        .other: "Other"
    ]
}
#else
enum MailCategory: String, AppEnum {
    case focused
    case other

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Category"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .focused: "Focused",
        .other: "Other"
    ]
}
#endif

@AppEntity(schema: .mail.message)
struct MailMessageEntity: AppEntity {
    static let defaultQuery = MailMessageQuery()

    let id: String
    var to: [IntentPerson]
    var cc: [IntentPerson]
    var bcc: [IntentPerson]
    var subject: String?
    var body: AttributedString?
    var attachments: [IntentFile]
    var sender: IntentPerson
    var dateSent: Date
    var dateReceived: Date
    var isRead: Bool
    var isJunk: Bool
    var isFlagged: Bool
    var category: MailCategory?
    var account: MailAccountEntity
    var mailbox: MailboxEntity

    private let senderName: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(subject ?? "")", subtitle: "\(senderName)")
    }

    init(_ email: Email, in folder: MailFolder, isJunk: Bool, of account: Account) {
        id = AccountItemID(account: account.id, item: email.id).rawValue
        senderName = email.from.isEmpty ? email.fromAddress : email.from
        to = email.toRecipients.map { IntentPerson(name: $0.name, address: $0.address) }
        cc = email.ccRecipients.map { IntentPerson(name: $0.name, address: $0.address) }
        bcc = []
        subject = email.subject
        body = AttributedString(email.preview)
        attachments = []
        sender = IntentPerson(name: email.from, address: email.fromAddress)
        dateSent = email.sent ?? email.received
        dateReceived = email.received
        isRead = email.isRead
        self.isJunk = isJunk
        isFlagged = email.isFlagged
        category = email.inferenceClassification.flatMap(MailCategory.init)
        self.account = MailAccountEntity(account)
        mailbox = MailboxEntity(folder, of: account)
    }

    struct MailMessageQuery: EntityStringQuery {
        @Dependency var workday: Workday

        @MainActor
        func entities(for identifiers: [String]) async throws -> [MailMessageEntity] {
            var found: [MailMessageEntity] = []
            for id in identifiers.compactMap(AccountItemID.init) {
                guard let open = workday.openInboxes.first(where: { $0.account.id == id.account }),
                      let email = try await open.inbox.email(withId: id.item) else { continue }
                found.append(try await Self.entity(email, open.account, open.inbox))
            }
            return found
        }

        @MainActor
        func entities(matching string: String) async throws -> [MailMessageEntity] {
            try await workday.mailForIntents { account, inbox in
                try await Self.entities(inbox.searchEmails(string), account, inbox)
            }
        }

        @MainActor
        func suggestedEntities() async throws -> [MailMessageEntity] {
            try await workday.mailForIntents { account, inbox in
                try await Self.entities(inbox.recentInbox(), account, inbox)
            }
            .sorted { $0.dateReceived > $1.dateReceived }
        }

        @MainActor
        private static func entities(_ emails: [Email], _ account: Account, _ inbox: Inbox) async throws -> [MailMessageEntity] {
            var entities: [MailMessageEntity] = []
            for email in emails { entities.append(try await entity(email, account, inbox)) }
            return entities
        }

        @MainActor
        private static func entity(_ email: Email, _ account: Account, _ inbox: Inbox) async throws -> MailMessageEntity {
            let folder = try await inbox.mailFolder(email.folderId ?? WellKnownFolder.inbox)
            let junk = try await inbox.mailFolder(WellKnownFolder.junk)
            return MailMessageEntity(email, in: folder, isJunk: folder.id == junk.id, of: account)
        }
    }
}

nonisolated private extension IntentPerson {
    init(name: String, address: String) {
        self.init(
            identifier: .applicationDefined(address),
            name: name.isEmpty ? .unknown : .displayName(name),
            handle: Handle(emailAddress: address)
        )
    }
}
