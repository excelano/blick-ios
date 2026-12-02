// MessageNotifications.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import UserNotifications
import os

/// Posts one local notification per genuinely new message, immediately.
/// `Inbox` decides what is new (via `NewMessageTracker`) and who qualifies
/// (the per-channel scope and the starred set); this only builds and
/// delivers the content.
///
/// Identifiers carry the `blick.message.` prefix, a sibling of the meeting
/// reminders' `blick.meeting.`, so each service can find its own requests
/// and neither touches the other's. Mail and chat get separate thread
/// identifiers so Notification Center stacks them as two groups.
@MainActor
final class MessageNotifications {
    let accountPrefix: String
    private let accountID: String
    private let logger = Logger(subsystem: "com.excelano.checkin", category: "notifications")

    init(accountID: String) {
        self.accountID = accountID
        accountPrefix = "blick.message.\(accountID)."
    }

    func post(emails: [Email], chats: [ChatMessage], label: String?) async {
        guard await NotificationAuthorization.isGranted() else { return }
        let center = UNUserNotificationCenter.current()
        for email in emails {
            let content = UNMutableNotificationContent()
            content.title = email.from.prefixed(byLabel: label)
            content.subtitle = email.subject
            content.body = email.preview
            content.sound = .default
            content.threadIdentifier = "blick.mail"
            content.userInfo = email.notificationUserInfo(account: accountID)
            await add(content, id: "mail." + email.id, to: center)
        }
        for chat in chats {
            guard let key = Self.key(for: chat) else { continue }
            let content = UNMutableNotificationContent()
            content.title = chat.from.prefixed(byLabel: label)
            if !chat.topic.isEmpty { content.subtitle = chat.topic }
            content.body = chat.preview
            content.sound = .default
            content.threadIdentifier = "blick.chat"
            content.userInfo["account"] = accountID
            if let chatId = chat.chatId { content.userInfo["chatId"] = chatId }
            await add(content, id: "chat." + key, to: center)
        }
    }

    func removeAll() async {
        await UNUserNotificationCenter.current().removePendingAndDelivered(withPrefix: accountPrefix)
    }

    static func clearLegacy(knownAccountIDs: Set<String>) async {
        await UNUserNotificationCenter.current()
            .removePendingAndDelivered(withLegacyPrefix: "blick.message.", knownAccountIDs: knownAccountIDs)
    }

    /// A chat's identity for dedupe. `ChatMessage.id` is a per-instance
    /// UUID, so the thread plus the last message's timestamp stands in: a
    /// new message in the same thread has a new timestamp. Chats without a
    /// thread id cannot be keyed and are never nudged.
    static func key(for chat: ChatMessage) -> String? {
        guard let chatId = chat.chatId else { return nil }
        return "\(chatId)|\(Int(chat.sent.timeIntervalSince1970))"
    }

    private func add(_ content: UNMutableNotificationContent, id: String, to center: UNUserNotificationCenter) async {
        let request = UNNotificationRequest(identifier: accountPrefix + id, content: content, trigger: nil)
        do {
            try await center.add(request)
        } catch {
            logger.error("post failed for \(content.title, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}
