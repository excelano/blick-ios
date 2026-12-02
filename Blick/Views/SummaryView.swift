// SummaryView.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickKit
import SwiftUI
import UIKit
#if DEBUG
import os
private let log = Logger(subsystem: "com.excelano.checkin", category: "summary")
#endif

struct SummaryView: View {
    var workday: Workday

    @State private var showSettings = false
    @State private var showCompose = false
    /// Full email screen (with search) and full chat list, opened by tapping
    /// their section headers.
    @State private var showEmailList = false
    @State private var showChatList = false
    /// The week agenda, opened by tapping the "Later today" header.
    @State private var showAgenda = false
    @State private var showNewMeeting = false
    @AppStorage(AppStorageKey.combinedInbox) private var combinedInbox = false
    /// The message the user chose "Move to…" for, driving the folder picker.
    @State private var moveTarget: Email?
    /// The email a context-menu "Forward" targets. Drives a forward-mode
    /// `ComposeView` sheet straight from the list, without opening the preview.
    @State private var forwardEmail: Email?
    @State private var showCustomMessageSheet = false
    /// The meeting whose conflict the user wants to resolve. Driving the
    /// sheet via `.sheet(item:)` (rather than a Bool + separate id) means
    /// the sheet correctly targets whichever meeting was long-pressed.
    @State private var conflictTarget: Meeting?
    /// The chat or email the user tapped to preview. On iPhone (compact)
    /// it drives a `.sheet(item:)`; on iPad (regular) it drives the
    /// split-view detail column instead.
    @State private var previewTarget: MessagePreviewTarget?
    /// Reference clock that drives "which meeting is currently active"
    /// recomputation. A background task nudges this every 30 seconds so
    /// back-to-back meetings transition without waiting for a refresh.
    @State private var clockTick: Date = .now

    /// iPad (regular width) gets a NavigationSplitView; iPhone (compact)
    /// keeps the single-column panel with sheet-based previews.
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isRegularWidth: Bool { horizontalSizeClass == .regular }

    private func openRoutedEmail() {
        guard let routed = NotificationRouter.shared.emailToOpen else { return }
        NotificationRouter.shared.emailToOpen = nil
        let email = routed.email
        if let account = routed.account {
            workday.adopt(emailId: email.id, account: account)
            if !workday.isMerged { workday.viewed = account }
        }
        let covered = showEmailList || showChatList || showAgenda || showCompose || showSettings
            || showNewMeeting || previewTarget != nil
        showEmailList = false
        showChatList = false
        showAgenda = false
        showCompose = false
        showSettings = false
        showNewMeeting = false
        previewTarget = nil
        Task {
            if covered { try? await Task.sleep(for: .milliseconds(600)) }
            previewTarget = .email(email)
        }
    }

    var body: some View {
        Group {
            if isRegularWidth {
                NavigationSplitView {
                    panel
                        .toolbar(.hidden, for: .navigationBar)
                } detail: {
                    SummaryDetailPane(
                        workday: workday,
                        target: previewTarget,
                        onClose: { previewTarget = nil }
                    )
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                panel
                    .sheet(item: $previewTarget) { target in
                        MessagePreviewSheet(
                            workday: workday,
                            target: target,
                            onClose: { previewTarget = nil }
                        )
                    }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            SettingsView(workday: workday)
        }
        .sheet(isPresented: $showCompose) {
            ComposeView(workday: workday, onClose: { showCompose = false })
        }
        .sheet(isPresented: $showEmailList) {
            EmailListView(workday: workday, onClose: { showEmailList = false })
        }
        .sheet(isPresented: $showChatList) {
            ChatListView(workday: workday, onClose: { showChatList = false })
        }
        .sheet(isPresented: $showAgenda) {
            AgendaView(workday: workday, onClose: { showAgenda = false })
        }
        .sheet(isPresented: $showNewMeeting) {
            NewMeetingView(workday: workday, onClose: { showNewMeeting = false })
        }
        .sheet(item: $moveTarget) { email in
            MoveToFolderSheet(workday: workday, email: email, onClose: { moveTarget = nil })
        }
        .sheet(item: $forwardEmail) { email in
            ComposeView(
                workday: workday,
                onClose: { forwardEmail = nil },
                mode: .forward(emailId: email.id, subject: email.subject)
            )
        }
        .sheet(isPresented: $showCustomMessageSheet) {
            CustomMessageSheet(
                initialMessage: workday.customStatusMessage,
                onSave: { text in
                    Task { await workday.setCustomStatusMessage(text) }
                },
                onClear: {
                    Task { await workday.setCustomStatusMessage("") }
                }
            )
        }
        .sheet(item: $conflictTarget) { target in
            ConflictResolutionSheet(workday: workday, primaryMeetingId: target.id)
        }
        .onChange(of: NotificationRouter.shared.emailToOpen?.email.id, initial: true) {
            openRoutedEmail()
        }
        .task {
            // Re-evaluate "current meeting" every 30 seconds so a
            // just-ended meeting transitions to the back-to-back one
            // without waiting for the next Graph refresh. Cheap — the
            // helpers read from already-cached state.
            while !Task.isCancelled {
                clockTick = .now
                try? await Task.sleep(for: .seconds(30))
            }
        }
        #if DEBUG
        // Demo/screenshot mode on iPad: open the top email in the detail pane so
        // the split view shows a real reader instead of the empty state. Runs
        // once the sample summary is loaded; iPhone (compact) is left on the
        // list, since there the preview is a sheet.
        .task(id: workday.summary != nil) {
            guard DemoMode.isActive, isRegularWidth, previewTarget == nil,
                  let email = workday.summary?.emails.first else { return }
            previewTarget = .email(email)
        }
        // Demo/screenshot capture: open the full email list on launch when asked.
        .task {
            guard DemoMode.opensEmailList, !showEmailList else { return }
            showEmailList = true
        }
        #endif
    }

    /// The status panel: title bar, failure banner, the item list, and the
    /// floating undo / error banners. Rendered bare on iPhone and as the
    /// sidebar of the split view on iPad.
    private var panel: some View {
        ZStack {
            Brand.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                if workday.isMerged && !workday.accountsNeedingSignIn.isEmpty {
                    AccountsNeedingSignInBanner(workday: workday)
                        .padding(.top, 8)
                }
                if workday.lastRefreshFailed {
                    failureBanner
                        .padding(.top, 8)
                }
                summaryContent
                Spacer()
            }
            .padding(.horizontal, 16)
            .ignoresSafeArea(.container, edges: .bottom)

            InboxBanners(workday: workday)
        }
    }

    private var failureBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote)
            Text(failureText)
                .font(.footnote.weight(.medium))
            Spacer()
        }
        .foregroundStyle(.orange)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var failureText: String {
        let failing = workday.isMerged ? workday.accountsFailingRefresh : []
        guard !failing.isEmpty else { return "Couldn't reach Microsoft \u{2014} pull to retry" }
        return "Couldn't reach Microsoft for \(failing.joined(separator: ", ")) \u{2014} pull to retry"
    }

    private var topBar: some View {
        ZStack {
            if workday.accounts.accounts.count > 1 {
                AccountFilter(workday: workday)
                    .padding(.horizontal, 52)
            } else {
                Text("Blick")
                    .font(.system(.headline, design: .monospaced))
                    .foregroundStyle(.white)
            }

            HStack {
                Button {
                    showCompose = true
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.title2)
                        .foregroundStyle(Brand.accent)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("New message")
                Spacer()
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.title2)
                        .foregroundStyle(Brand.accent)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Settings")
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var summaryContent: some View {
        if let account = viewedAccountNeedingSignIn {
            AccountSignInPrompt(workday: workday, account: account)
        } else if let summary = workday.summary {
            itemsList(summary: summary)
        } else if workday.inScope.isEmpty && !workday.accountsNeedingSignIn.isEmpty {
            EmptyView()
        } else {
            notFetchedState
        }
    }

    private var viewedAccountNeedingSignIn: Account? {
        guard !workday.isMerged else { return nil }
        return workday.accountsNeedingSignIn.first { $0.id == workday.viewed }
    }

    private func itemsList(summary: BlickSummary) -> some View {
        // Precompute the per-sender and per-subject counts once rather
        // than filtering the email list inside the ForEach. With "Show
        // all" the visible list can grow to ~200 emails, where the
        // O(N²) inline version became measurable.
        let senderCounts: [String: Int] = summary.emails.reduce(into: [:]) { acc, e in
            guard !e.fromAddress.isEmpty else { return }
            acc[e.fromAddress, default: 0] += 1
        }
        let subjectCounts: [String: Int] = summary.emails.reduce(into: [:]) { acc, e in
            let key = e.subject.normalizedSubjectKey
            guard !key.isEmpty else { return }
            acc[key, default: 0] += 1
        }
        // Pick the current meeting and the remaining "Later today" list
        // from the cached meeting set using `clockTick` — a background
        // task in `body` advances it every 30 seconds, so back-to-back
        // meetings rotate cleanly without a refresh. Pass each meeting's
        // explicit id to `respondToMeeting` so RSVPs target the rotated
        // meeting, not whatever `nextMeeting` happens to be.
        let activeMeeting = workday.currentMeeting(at: clockTick)
        let laterMeetings = workday.remainingLaterToday(at: clockTick)
        return List {
            if let meeting = activeMeeting {
                Section {
                    MeetingCard(meeting: meeting,
                                accountTag: workday.tag(forMeeting: meeting.id),
                                onTap: { openMeetingInTeams(joinUrl: meeting.joinUrl) },
                                onRsvp: { response in
                                    Task { await workday.respondToMeeting(response, meetingId: meeting.id) }
                                },
                                onConflictTap: { conflictTarget = meeting })
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 16, leading: 0, bottom: 6, trailing: 0))
                        .contextMenu {
                            meetingContextMenu(for: meeting, workday: workday,
                                               onResolveConflict: { conflictTarget = $0 })
                        }
                }
            }
            // Rendered even when nothing is left today, because this header
            // is the only route to the week agenda and "what does tomorrow
            // look like" gets asked most at the end of a day — exactly when
            // an only-when-populated section would have disappeared.
            Section {
                if laterMeetings.isEmpty {
                    emptyStateButton(label: "Nothing else today — see the week",
                                     icon: "calendar") {
                        showAgenda = true
                    }
                }
                ForEach(laterMeetings) { meeting in
                    LaterMeetingRow(meeting: meeting,
                                    accountTag: workday.tag(forMeeting: meeting.id),
                                    onTap: { openMeetingInTeams(joinUrl: meeting.joinUrl) },
                                    onConflictTap: { conflictTarget = meeting })
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                        .contextMenu {
                            meetingContextMenu(for: meeting, workday: workday,
                                               onResolveConflict: { conflictTarget = $0 })
                        }
                }
            } header: {
                sectionHeader(title: "Later today", count: laterMeetings.count,
                              onOpen: { showAgenda = true }) {
                    Button { showNewMeeting = true } label: {
                        Image(systemName: "calendar.badge.plus")
                            .foregroundStyle(Brand.accent)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New meeting")
                }
            }
            if combinedInbox {
                combinedSection(summary: summary, senderCounts: senderCounts, subjectCounts: subjectCounts)
            } else {
                Section {
                    if summary.chats.isEmpty {
                        emptyStateButton(label: "Mark unread: today's chats",
                                         icon: "bubble.left.fill",
                                         isBusy: workday.activeBulkActivity == .todaysChats) {
                            Task { await workday.markTodayChatsUnread() }
                        }
                    }
                    ForEach(summary.chats) { chat in
                        chatRow(chat)
                    }
                } header: {
                    sectionHeader(title: "Chats", count: summary.chats.count,
                                  onOpen: { showChatList = true }) {
                        presenceControls
                    }
                }
                let extras = summary.totalUnreadEmails - summary.emails.count
                Section {
                    if summary.emails.isEmpty {
                        emptyStateButton(label: "Mark unread: today's emails",
                                         icon: "envelope.badge",
                                         isBusy: workday.activeBulkActivity == .todaysEmails) {
                            Task { await workday.markTodayUnread() }
                        }
                    }
                    ForEach(summary.emails) { email in
                        emailRow(email,
                                 senderCount: email.fromAddress.isEmpty ? 0 : senderCounts[email.fromAddress, default: 0],
                                 subjectCount: subjectCounts[email.subject.normalizedSubjectKey, default: 0])
                    }
                    } header: {
                        sectionHeader(
                            title: "Email",
                            count: summary.emails.count,
                            onOpen: { showEmailList = true },
                            subtitle: {
                                if extras > 0 {
                                    Text("+ \(extras) more unread")
                                        .font(.footnote)
                                        .foregroundStyle(Brand.textMuted)
                                }
                            },
                            trailing: {
                                bulkActionsMenu(summary)
                            }
                        )
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Brand.bg)
        .refreshable { await workday.refresh() }
    }

    private var presenceControls: some View {
        HStack(spacing: 8) {
            Button {
                showCustomMessageSheet = true
            } label: {
                Text(workday.customStatusMessage.isEmpty
                    ? "Set message…"
                    : workday.customStatusMessage)
                    .font(.caption.italic())
                    .foregroundStyle(Brand.textMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .accessibilityLabel(workday.customStatusMessage.isEmpty
                ? "Set custom status message"
                : "Custom status message: \(workday.customStatusMessage)")
            .accessibilityHint("Tap to edit")
            PresenceMenu(
                presence: workday.currentPresence,
                isOutOfOffice: everyAccountOutOfOffice,
                mixed: mixedPresences,
                onSelect: { selection in
                    Task { await workday.setPresence(selection) }
                },
                onSelectOutOfOffice: {
                    Task { await workday.setOutOfOffice(!everyAccountOutOfOffice) }
                }
            )
        }
    }

    private var mixedPresences: [AccountPresence] {
        if case .mixed(let presences) = workday.presenceAgreement { return presences }
        return []
    }

    private var everyAccountOutOfOffice: Bool {
        let mixed = mixedPresences
        return mixed.isEmpty ? workday.isOutOfOffice : mixed.allSatisfy(\.isOutOfOffice)
    }

    private func bulkActionsMenu(_ summary: BlickSummary) -> some View {
        BulkActionsMenu(
            emails: summary.emails,
            totalUnread: summary.totalUnreadEmails,
            isShowingAll: workday.showingAllEmails,
            mailDomain: { workday.userMailDomain(forEmail: $0.id) },
            isBusy: workday.activeBulkActivity == .todaysEmails
                || workday.activeBulkActivity == .flaggedEmails,
            onMarkAllRead: { Task { await workday.markAllVisibleRead() } },
            onMarkOtherRead: { Task { await workday.markOtherInboxRead() } },
            onMarkMeetingNoticesRead: { Task { await workday.markMeetingNoticesRead() } },
            onMarkMailingListsRead: { Task { await workday.markMailingListsRead() } },
            onMarkExternalRead: { Task { await workday.markExternalSendersRead() } },
            onFlagAll: { Task { await workday.setFlaggedAllVisible(true) } },
            onUnflagAll: { Task { await workday.setFlaggedAllVisible(false) } },
            onShowAll: { Task { await workday.setShowingAllEmails(true) } },
            onShowCapped: { Task { await workday.setShowingAllEmails(false) } },
            onMarkTodayUnread: { Task { await workday.markTodayUnread() } },
            onMarkFlaggedUnread: { Task { await workday.markFlaggedUnread() } }
        )
    }

    @ViewBuilder
    private func combinedSection(summary: BlickSummary, senderCounts: [String: Int],
                                 subjectCounts: [String: Int]) -> some View {
        let items = InboxItem.merged(emails: summary.emails, chats: summary.chats)
        Section {
            if items.isEmpty {
                emptyStateButton(label: "Mark unread: today's emails",
                                 icon: "envelope.badge",
                                 isBusy: workday.activeBulkActivity == .todaysEmails) {
                    Task { await workday.markTodayUnread() }
                }
            }
            ForEach(items) { item in
                switch item {
                case .chat(let chat):
                    chatRow(chat)
                case .email(let email):
                    emailRow(email,
                             senderCount: email.fromAddress.isEmpty ? 0 : senderCounts[email.fromAddress, default: 0],
                             subjectCount: subjectCounts[email.subject.normalizedSubjectKey, default: 0])
                }
            }
        } header: {
            HStack {
                Menu {
                    Button { showEmailList = true } label: { Label("All email", systemImage: "envelope") }
                    Button { showChatList = true } label: { Label("All chats", systemImage: "bubble.left") }
                } label: {
                    titleCluster(title: "Inbox", count: items.count, tappable: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Open the full email or chat list")
                Spacer(minLength: 8)
                presenceControls
                bulkActionsMenu(summary)
            }
            .transaction { $0.animation = nil }
        }
    }

    @ViewBuilder
    private func chatRow(_ chat: ChatMessage) -> some View {
    ChatRow(chat: chat, isStarred: workday.isStarredName(chat.from),
            accountTag: chat.chatId.flatMap { workday.tag(forChat: $0) }, onTap: {
        #if DEBUG
        log.info("chat tap chatId=\(chat.chatId ?? "nil", privacy: .public)")
        #endif
        previewTarget = .chat(chat)
    })
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if chat.chatId != nil {
                Button {
                    Task { await workday.markChatRead(chat) }
                } label: {
                    Label("Mark Read", systemImage: "checkmark.bubble")
                }
                .tint(.green)
            }
        }
        .contextMenu {
            if chat.chatId != nil {
                Button {
                    previewTarget = .chat(chat, openComposer: true)
                } label: {
                    Label("Reply", systemImage: "arrowshape.turn.up.left")
                }
                Button {
                    Task { await workday.markChatRead(chat) }
                } label: {
                    Label("Mark read", systemImage: "checkmark.bubble")
                }
            }
            if let url = chat.webUrl {
                // Divider only when there's actual content
                // above it — otherwise a webUrl-only chat
                // would render with a leading separator.
                if chat.chatId != nil { Divider() }
                Button {
                    UIPasteboard.general.string = url
                } label: {
                    Label("Copy chat link", systemImage: "doc.on.doc")
                }
                Button {
                    openChat(chat)
                } label: {
                    Label("Open in Teams", systemImage: "arrow.up.forward.app")
                }
            }
        }
    }

    @ViewBuilder
    private func emailRow(_ email: Email, senderCount: Int, subjectCount: Int) -> some View {
        // Look up the meeting only for actionable invites —
        // skips the search for the common non-invite case.
        let matchingMeeting = email.isInvite ? workday.meetingMatching(email) : nil
        EmailRow(
            email: email,
            isStarred: workday.isStarred(email),
            reminder: workday.reminders[email.id],
            accountTag: workday.tag(forEmail: email.id),
            matchingMeeting: matchingMeeting,
            onTap: {
                #if DEBUG
                log.info("email tap id=\(email.id, privacy: .public)")
                #endif
                previewTarget = .email(email)
            },
            onRsvp: { response in
                if let id = matchingMeeting?.id {
                    Task { await workday.respondToMeeting(response, meetingId: id) }
                }
            },
            onConflictTap: {
                if let m = matchingMeeting { conflictTarget = m }
            }
        )
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button {
                    Task { await workday.markRead(emailId: email.id) }
                } label: {
                    Label("Mark Read", systemImage: "envelope.open")
                }
                .tint(.green)
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button {
                    Task { await workday.setFlagged(!email.isFlagged, emailId: email.id) }
                } label: {
                    Label(email.isFlagged ? "Unflag" : "Flag",
                          systemImage: email.isFlagged ? "flag.slash" : "flag")
                }
                .tint(.orange)
            }
            .contextMenu {
                Button {
                    previewTarget = .email(email, openComposer: true)
                } label: {
                    Label("Reply", systemImage: "arrowshape.turn.up.left")
                }
                Button {
                    forwardEmail = email
                } label: {
                    Label("Forward", systemImage: "arrowshape.turn.up.right")
                }
                Button {
                    Task { await workday.markRead(emailId: email.id) }
                } label: {
                    Label("Mark read", systemImage: "envelope.open")
                }
                if senderCount > 1 {
                    Button {
                        Task { await workday.markAllFromSenderRead(email.fromAddress) }
                    } label: {
                        Label("Mark read: \(senderCount) from this sender",
                              systemImage: "envelope.open")
                    }
                }
                if subjectCount > 1 {
                    Button {
                        Task { await workday.markAllWithSubjectRead(email.subject) }
                    } label: {
                        Label("Mark read: \(subjectCount) with this subject",
                              systemImage: "envelope.open")
                    }
                }
                Button {
                    Task { await workday.setFlagged(!email.isFlagged, emailId: email.id) }
                } label: {
                    Label(email.isFlagged ? "Unflag" : "Flag",
                          systemImage: email.isFlagged ? "flag.slash" : "flag")
                }
                if !email.fromAddress.isEmpty {
                    Button {
                        if workday.isStarred(email) {
                            workday.unstar(email)
                        } else {
                            workday.star(email)
                        }
                    } label: {
                        Label(workday.isStarred(email) ? "Unstar sender" : "Star sender",
                              systemImage: workday.isStarred(email) ? "star.slash" : "star")
                    }
                }
                emailReminderMenu(for: email, workday: workday)
                Divider()
                emailDispositionMenu(for: email, workday: workday,
                                     onMove: { moveTarget = $0 })
                if !email.fromAddress.isEmpty {
                    Divider()
                    Button {
                        UIPasteboard.general.string = email.fromAddress
                    } label: {
                        Label("Copy sender address", systemImage: "doc.on.doc")
                    }
                }
            }
    }

    /// Inline action shown inside a section when there are no rows to
    /// display. Subtle styling (muted text, footnote font) so the empty
    /// state doesn't shout louder than the populated state.
    private func emptyStateButton(label: String,
                                  icon: String,
                                  isBusy: Bool = false,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(label)
            } icon: {
                if isBusy {
                    ProgressView().controlSize(.small).tint(Brand.textMuted)
                } else {
                    Image(systemName: icon)
                }
            }
            .font(.footnote)
            .foregroundStyle(Brand.textMuted)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }

    private func sectionHeader(title: String, count: Int) -> some View {
        sectionHeader(title: title, count: count, subtitle: { EmptyView() }, trailing: { EmptyView() })
    }

    private func sectionHeader<Trailing: View>(
        title: String,
        count: Int,
        onOpen: (() -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        sectionHeader(title: title, count: count, onOpen: onOpen,
                      subtitle: { EmptyView() }, trailing: trailing)
    }

    private func sectionHeader<Subtitle: View, Trailing: View>(
        title: String,
        count: Int,
        onOpen: (() -> Void)? = nil,
        @ViewBuilder subtitle: () -> Subtitle,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack {
            if let onOpen {
                Button(action: onOpen) {
                    titleCluster(title: title, count: count, tappable: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Open the full \(title.lowercased()) list")
            } else {
                titleCluster(title: title, count: count, tappable: false)
            }
            subtitle()
            Spacer(minLength: 8)
            trailing()
        }
        .transaction { $0.animation = nil }
    }

    /// The title + count badge, with a trailing chevron when the header opens
    /// a full list on tap.
    private func titleCluster(title: String, count: Int, tappable: Bool) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Brand.textMuted)
                .textCase(.uppercase)
            Text("\(count)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Brand.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 1)
                .background(Brand.bgDarker)
                .clipShape(Capsule())
            if tappable {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Brand.textMuted)
            }
        }
    }

    private func openChat(_ chat: ChatMessage) {
        openChatInTeams(webUrl: chat.webUrl)
    }

    @ViewBuilder
    private var notFetchedState: some View {
        if workday.lastRefreshFailed {
            VStack(spacing: 12) {
                Spacer(minLength: 80)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.orange)
                Text("Couldn't load")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                Text("Pull down to retry.")
                    .font(.callout)
                    .foregroundStyle(Brand.textMuted)
                Spacer(minLength: 80)
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 12) {
                Spacer(minLength: 80)
                ProgressView().tint(Brand.accent)
                Text("Loading your day…")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 80)
            }
            .frame(maxWidth: .infinity)
        }
    }

}
