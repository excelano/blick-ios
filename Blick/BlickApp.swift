// BlickApp.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import AppIntents
import BackgroundTasks
import BlickKit
import MSAL
import SwiftUI
import UIKit
import UserNotifications

@main
struct BlickApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let workday: Workday

    init() {
        let accounts = Accounts.load()
        let workday = Workday(accounts: accounts) { session in
            let graph = GraphClient(session: session, enableTeams: Constants.teamsEnabled)
            let inbox = Inbox(session: session, graphClient: graph, teamsEnabled: Constants.teamsEnabled)
            inbox.isAppActive = { UIApplication.shared.applicationState == .active }
            return inbox
        }
        self.workday = workday
        // Watch-side relay. Activated here so the WCSession is live by the
        // time the first refresh pushes a snapshot. The closures route
        // watch-originated actions through the same Workday entry points
        // Siri uses — same silent-token preflight, same optimistic
        // mutate-then-revert path, same snapshot patch on completion.
        workday.phoneConnectivity = PhoneConnectivity(
            setPresence: { [workday] in try await workday.applyPresence($0) },
            setOutOfOffice: { [workday] in try await workday.applyOutOfOffice($0) },
            refresh: { [workday] in await workday.refresh() },
            fetchEmailBody: { [workday] in await workday.emailTextForWatch(emailId: $0, account: $1) },
            fetchChatBody: { [workday] in await workday.chatTextForWatch(chatId: $0, account: $1) },
            markEmailRead: { [workday] in await workday.markEmailReadFromWatch(emailId: $0, account: $1) },
            markChatRead: { [workday] in await workday.markChatReadFromWatch(chatId: $0, account: $1) },
            markEmailUnread: { [workday] in await workday.markEmailUnreadFromWatch(emailId: $0, account: $1) },
            markChatUnread: { [workday] in await workday.markChatUnreadFromWatch(chatId: $0, account: $1) },
            setEmailFlagged: { [workday] in await workday.setEmailFlaggedFromWatch(emailId: $0, account: $1, isFlagged: $2) },
            replyEmail: { [workday] in await workday.replyToEmailFromWatch(emailId: $0, account: $1, text: $2) },
            replyChat: { [workday] in await workday.replyToChatFromWatch(chatId: $0, account: $1, text: $2) },
            fetchMoreEmails: { [workday] in await workday.recentEmailsForWatch() },
            fetchMoreChats: { [workday] in await workday.recentChatsForWatch() }
        )
        UNUserNotificationCenter.current().delegate = NotificationCenterDelegate.shared
        // Expose the live services to App Intents. The system runs this
        // init before any intent's perform() — whether the process is
        // launched for the UI or background-launched to run a shortcut —
        // so @Dependency resolution in the intents finds them here.
        AppDependencyManager.shared.add(dependency: workday)
        AppDependencyManager.shared.add(dependency: accounts)
        // The status-mutating intents (Set Status / Set Out of Office)
        // live in BlickKit so the widget extension can reference them.
        // They can't name `Workday`, and AppIntents keys @Dependency by
        // concrete type (not protocol), so they resolve this StatusActions
        // box wired to the live Workday here.
        AppDependencyManager.shared.add(
            dependency: StatusActions(
                presence: { [workday] in try await workday.applyPresence($0) },
                outOfOffice: { [workday] in try await workday.applyOutOfOffice($0) }
            )
        )
    }

    var body: some Scene {
        WindowGroup {
            ContentView(workday: workday)
                .modifier(SolarClockSource(publish: workday.publishSolarClock))
                .onOpenURL { url in
                    // MSAL sign-in / sign-out completion callbacks come
                    // through with our redirect scheme prefix.
                    if url.scheme?.hasPrefix("msauth") == true {
                        MSALPublicClientApplication.handleMSALResponse(
                            url, sourceApplication: nil
                        )
                        return
                    }
                    // Widget Links always route through the host app —
                    // forward any non-MSAL URLs (Teams join links from
                    // the widget's Join pill, etc.) to iOS so the
                    // appropriate target app receives them.
                    UIApplication.shared.open(url)
                }
        }
        .backgroundTask(.appRefresh(Constants.backgroundRefreshIdentifier)) {
            // Schedule the next run first — if the refresh hangs or the
            // task is killed by iOS at its time limit, we still want to
            // be on the schedule. The await hops to the main actor; the
            // closure already does the same for workday.refresh() below.
            await scheduleNextBackgroundRefresh()
            await workday.refresh()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                scheduleNextBackgroundRefresh()
            } else if newPhase == .active {
                workday.accounts.reloadIfEmpty()
                SolarPlace.shared.refresh()
            }
        }
    }

    /// Submit a new request with our identifier. iOS supersedes any
    /// existing pending request with the same identifier, so this is
    /// idempotent. Whether and when it actually runs is at the system's
    /// discretion (usage patterns, battery, time of day).
    private func scheduleNextBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Constants.backgroundRefreshIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: Constants.backgroundRefreshInterval)
        try? BGTaskScheduler.shared.submit(request)
    }
}
