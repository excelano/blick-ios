// ChatListView.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickKit
import SwiftUI

/// The full chat list, reached by tapping the summary's Chats header. Browses
/// recent chats — read and unread, newest first — with more room than the
/// glance, each opening the preview on tap. No search in v1 (Graph's chat
/// search is weak). Read state comes from Graph's per-user read timestamp; a
/// mark read/unread swipe flips the row in place.
struct ChatListView: View {
    var workday: Workday
    let onClose: () -> Void

    @State private var chats: [ChatMessage] = []
    @State private var loaded = false
    @State private var failed = false
    @State private var previewTarget: MessagePreviewTarget?
    /// The id of the row whose preview is open, so its read state can be synced
    /// when the sheet closes (the preview auto-marks read on the server).
    @State private var openedId: UUID?
    @State private var starredOnly = false
    @State private var olderCursor: ChatCursor?
    @State private var loadingOlder = false
    @State private var olderFailed = false

    private var isStarredFilterActive: Bool {
        starredOnly && !workday.starredSenders.isEmpty
    }

    private var visibleChats: [ChatMessage] {
        isStarredFilterActive ? chats.filter { workday.isStarredName($0.from) } : chats
    }

    var body: some View {
        NavigationStack {
            BrowseListContent(items: visibleChats, isLoading: !loaded, failed: failed,
                              failedText: "Couldn't load chats. Check your connection and try again.",
                              emptyText: isStarredFilterActive ? "No recent chats from starred senders."
                                                               : "No chats.") { chatList($0) }
                .browseListChrome(title: "Chats", onClose: onClose)
                .starredFilterToggle($starredOnly, available: !workday.starredSenders.isEmpty)
        }
        .task { await load() }
        .preferredColorScheme(.dark)
        .messagePreviewSheet(workday: workday, target: $previewTarget, onDismiss: markOpenedRead)
    }

    private func chatList(_ chats: [ChatMessage]) -> some View {
        List {
            ForEach(chats) { chat in
                ChatRow(chat: chat, isStarred: workday.isStarredName(chat.from),
                        accountTag: chat.chatId.flatMap { workday.tag(forChat: $0) }, onTap: { openedId = chat.id; previewTarget = .chat(chat) })
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if chat.chatId != nil {
                            Button { toggleRead(chat) } label: {
                                Label(chat.isRead ? "Mark Unread" : "Mark Read",
                                      systemImage: chat.isRead ? "bubble.left.and.bubble.right" : "checkmark.bubble")
                            }
                            .tint(chat.isRead ? .blue : .green)
                        }
                    }
            }
            if olderCursor != nil {
                ShowOlderRow(isLoading: loadingOlder, failed: olderFailed) {
                    Task { await loadOlder() }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Brand.bg)
    }

    private func load() async {
        do {
            (chats, olderCursor) = try await workday.recentChats()
            loaded = true
        } catch {
            failed = true
        }
    }

    private func loadOlder() async {
        guard let cursor = olderCursor, !loadingOlder else { return }
        loadingOlder = true
        olderFailed = false
        do {
            let page = try await workday.recentChats(after: cursor)
            let known = Set(chats.compactMap(\.chatId))
            chats += page.chats.filter { $0.chatId.map { !known.contains($0) } ?? true }
            chats.sort { $0.sent > $1.sent }
            olderCursor = page.cursor
        } catch {
            olderFailed = true
        }
        loadingOlder = false
    }

    /// Toggle read/unread: flip the row optimistically, drive Graph through the
    /// browse-safe Inbox path (which keeps the glance unread-styled and in sync),
    /// and revert the row if that call fails.
    private func toggleRead(_ chat: ChatMessage) {
        let target = !chat.isRead
        setLocalRead(chat.id, target)
        Task {
            do {
                try await workday.setChatReadFromBrowse(target, chat: chat)
            } catch {
                setLocalRead(chat.id, !target)
            }
        }
    }

    private func setLocalRead(_ id: UUID, _ isRead: Bool) {
        if let i = chats.firstIndex(where: { $0.id == id }) { chats[i].isRead = isRead }
    }

    /// A tapped chat is auto-marked read by the preview sheet on the server;
    /// reflect that on the row when the sheet closes.
    private func markOpenedRead() {
        guard let id = openedId else { return }
        openedId = nil
        setLocalRead(id, true)
    }
}
