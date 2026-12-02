// SettingsView.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Bogenzeit
import BlickKit
import SwiftUI

struct SettingsView: View {
    var workday: Workday

    @Environment(\.dismiss) private var dismiss
    @State private var showAddAccount = false
    @State private var removeTarget: Account?

    @AppStorage(AppStorageKey.meetingNotifications) private var meetingNotificationsEnabled: Bool = false
    @AppStorage(AppStorageKey.emailNudgeScope) private var emailNudge: NudgeScope = .default
    @AppStorage(AppStorageKey.chatNudgeScope) private var chatNudge: NudgeScope = .default
    @AppStorage(AppStorageKey.combinedInbox) private var combinedInbox = false
    @AppStorage(AppStorageKey.offlineOutsideWorkingHours) private var offlineOutsideWorkingHours = false
    @AppStorage(AppStorageKey.dailyBrief) private var dailyBrief = false
    @AppStorage(AppStorageKey.dailyBriefMinute) private var dailyBriefMinute = Workday.defaultDailyBriefMinute
    @AppStorage(AppStorageKey.dailyBriefWeekdaysOnly) private var dailyBriefWeekdaysOnly = true
    @AppStorage(AppStorageKey.bogenzeit) private var bogenzeit = false
    @AppStorage(AppStorageKey.bogenzeitScale) private var bogenzeitScale = Scale.standard.rawValue
    @AppStorage(AppStorageKey.bogenzeitPrecision) private var bogenzeitPrecision = Precision.standard.rawValue
    @AppStorage(AppStorageKey.bogenzeitHidesCivilTime) private var bogenzeitHidesCivilTime = false
    #if DEBUG
    @AppStorage(DemoMode.userDefaultsKey) private var demoMode: Bool = false
    #endif

    var body: some View {
        NavigationStack {
            Form {
                if isSignedIn {
                    accountsSection
                }
                notificationsSection
                dailyBriefSection
                starredSendersSection
                layoutSection
                if isSignedIn && Constants.teamsEnabled {
                    workingHoursSection
                }
                bogenzeitSection
                if isSignedIn {
                    WatchSignInSection(accounts: workday.accounts.accounts)
                }
                #if DEBUG
                demoSection
                #endif
                versionSection
            }
            .scrollContentBackground(.hidden)
            .background(Brand.bg)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Brand.accent)
                        .accessibilityLabel("Close settings")
                }
            }
            .confirmationDialog(removeTarget.map { isOnlyAccount ? "Sign out of \($0.address)?" : "Remove \($0.address) from Blick?" } ?? "",
                                isPresented: isConfirmingRemoval,
                                titleVisibility: .visible,
                                presenting: removeTarget) { account in
                Button(isOnlyAccount ? "Sign Out" : "Remove", role: .destructive) { remove(account) }
                Button("Cancel", role: .cancel) { }
            } message: { _ in
                Text("Blick signs out of it on this device and cancels its reminders.")
            }
            .sheet(isPresented: $showAddAccount) {
                AddAccountSheet(accounts: workday.accounts)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var isSignedIn: Bool { !workday.accounts.accounts.isEmpty }

    private var isOnlyAccount: Bool { workday.accounts.accounts.count == 1 }

    private var isConfirmingRemoval: Binding<Bool> {
        Binding { removeTarget != nil } set: { if !$0 { removeTarget = nil } }
    }

    private var accountsSection: some View {
        Section {
            ForEach(workday.accounts.accounts) { account in
                AccountRow(workday: workday, account: account,
                           onSignOut: isOnlyAccount ? { removeTarget = account } : nil)
                    .listRowBackground(Brand.bgDarker)
                    .swipeActions(edge: .trailing) {
                        Button("Remove") { removeTarget = account }
                            .tint(.red)
                    }
                    .contextMenu {
                        Button(role: .destructive) {
                            removeTarget = account
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
            }
            Button {
                showAddAccount = true
            } label: {
                Label("Add account", systemImage: "person.badge.plus")
            }
            .foregroundStyle(Brand.accent)
            .listRowBackground(Brand.bgDarker)
        } header: {
            Text("Accounts")
        } footer: {
            Text(isOnlyAccount
                 ? "To change the account's registration, sign out and add it again."
                 : "Swipe an account to remove it. To change an account's registration, remove it and add it again.")
        }
    }

    #if DEBUG
    private var demoSection: some View {
        Section {
            Toggle("Demo mode", isOn: $demoMode)
        } header: {
            Text("Developer")
        } footer: {
            Text("Replaces your account with generic sample data for App Store screenshots. Relaunch the app to apply. Your real account is left untouched.")
        }
    }
    #endif

    private var notificationsSection: some View {
        Section {
            Toggle("Meeting reminders", isOn: $meetingNotificationsEnabled)
                .tint(Brand.accent)
                .listRowBackground(Brand.bgDarker)
                .onChange(of: meetingNotificationsEnabled) { _, newValue in
                    if newValue {
                        Task {
                            let ok = await workday.enableMeetingNotifications()
                            if !ok { meetingNotificationsEnabled = false }
                        }
                    } else {
                        Task { await workday.disableMeetingNotifications() }
                    }
                }
            nudgePicker("New email", selection: $emailNudge)
            nudgePicker("New chats", selection: $chatNudge)
        } header: {
            Text("Notifications")
        } footer: {
            Text("Meeting reminders arrive 1 minute before each meeting; tap one to open it in Teams. New-message alerts arrive when iOS lets Blick refresh in the background, typically every 15 to 60 minutes and less often overnight or on low battery. Real-time delivery would need a server, and Blick has none.")
        }
    }

    /// One channel's scope. Leaving Off asks for alert permission and drops
    /// back to Off if it is refused, mirroring the meeting toggle.
    private func nudgePicker(_ title: String, selection: Binding<NudgeScope>) -> some View {
        Picker(title, selection: selection) {
            ForEach(NudgeScope.allCases) { scope in
                Text(scope.label).tag(scope)
            }
        }
        .tint(Brand.accent)
        .listRowBackground(Brand.bgDarker)
        .onChange(of: selection.wrappedValue) { old, new in
            guard old == .off, new != .off else { return }
            Task {
                if await !workday.enableMessageNudges() { selection.wrappedValue = .off }
            }
        }
    }

    private var starredSendersSection: some View {
        Section {
            NavigationLink {
                StarredSendersView(workday: workday)
            } label: {
                HStack {
                    Text("Starred senders")
                    Spacer()
                    Text("\(workday.starredSenders.count)")
                        .foregroundStyle(Brand.textMuted)
                }
            }
            .listRowBackground(Brand.bgDarker)
        } footer: {
            Text("The people whose mail you never want to miss. Long-press a message to star its sender, or add someone from Contacts. New-message notifications can be limited to starred senders.")
        }
    }

    private var dailyBriefSection: some View {
        Section {
            Toggle("Morning brief", isOn: $dailyBrief)
                .tint(Brand.accent)
                .listRowBackground(Brand.bgDarker)
                .onChange(of: dailyBrief) { _, newValue in
                    Task {
                        if newValue {
                            if !(await workday.enableDailyBrief()) { dailyBrief = false }
                        } else {
                            await workday.rescheduleDailyBrief()
                        }
                    }
                }
            if dailyBrief {
                DatePicker("Time", selection: dailyBriefTime, displayedComponents: .hourAndMinute)
                    .listRowBackground(Brand.bgDarker)
                Toggle("Weekdays only", isOn: $dailyBriefWeekdaysOnly)
                    .tint(Brand.accent)
                    .listRowBackground(Brand.bgDarker)
                    .onChange(of: dailyBriefWeekdaysOnly) { Task { await workday.rescheduleDailyBrief() } }
            }
        } footer: {
            Text("One notification a day with your first meeting, how many meetings the day holds, and your unread email and chat counts. It is written at Blick's last refresh before that time, so the counts can trail what arrived since.")
        }
    }

    private var dailyBriefTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: dailyBriefMinute / 60, minute: dailyBriefMinute % 60,
                                  second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            dailyBriefMinute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            Task { await workday.rescheduleDailyBrief() }
        }
    }

    private var workingHoursSection: some View {
        Section {
            Toggle("Offline outside working hours", isOn: $offlineOutsideWorkingHours)
                .tint(Brand.accent)
                .listRowBackground(Brand.bgDarker)
                .onChange(of: offlineOutsideWorkingHours) { Task { await workday.reconcileAutomaticPresence() } }
        } footer: {
            Text(workingHoursFooter)
        }
        .task { await workday.loadWorkingHours() }
    }

    private var workingHoursFooter: String {
        let hours = workday.workingHours.map { "Your Outlook working hours: \($0.summary())." } ?? ""
        return "\(hours) Blick shows you Offline outside them and releases it when they start, checking on each refresh, so a change can lag by up to an hour while Blick is closed. A status you pick yourself and a Focus both take precedence. Outlook reports its default hours for a mailbox that never set any, so check them in Outlook's calendar settings."
            .trimmingCharacters(in: .whitespaces)
    }

    private var layoutSection: some View {
        Section {
            Toggle("Mail and chats in one list", isOn: $combinedInbox)
                .tint(Brand.accent)
                .listRowBackground(Brand.bgDarker)
        } footer: {
            Text("Shows unread email and chats together, newest first, in a single Inbox section in place of the separate Chats and Email sections.")
        }
    }

    private var bogenzeitSection: some View {
        Section {
            Toggle("Use Bogenzeit", isOn: $bogenzeit)
                .tint(Brand.accent)
                .listRowBackground(Brand.bgDarker)
                .onChange(of: bogenzeit) { _, newValue in
                    if newValue {
                        Task {
                            if await !SolarPlace.shared.enable() { SolarPlace.shared.disable() }
                        }
                    } else {
                        SolarPlace.shared.disable()
                    }
                }
            if bogenzeit {
                Picker("Scale", selection: $bogenzeitScale) {
                    ForEach(Scale.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .tint(Brand.accent)
                .listRowBackground(Brand.bgDarker)
                Picker("Precision", selection: $bogenzeitPrecision) {
                    ForEach(Precision.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .tint(Brand.accent)
                .listRowBackground(Brand.bgDarker)
                Toggle("Hide civil time", isOn: $bogenzeitHidesCivilTime)
                    .tint(Brand.accent)
                    .listRowBackground(Brand.bgDarker)
            }
        } header: {
            Text("Bogenzeit")
        } footer: {
            Text("Shows meeting times as Bogenzeit, solar time read from the Sun's arc: spans or kiloseconds before or after solar noon or solar midnight where you are. Blick uses your approximate location, reads it only while open, and keeps it on this iPhone and your Apple Watch.")
        }
    }

    private var versionSection: some View {
        Section {
            HStack {
                Spacer()
                Text(versionString)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Brand.textMuted)
                Spacer()
            }
            .listRowBackground(Color.clear)
        }
    }

    private var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (build \(build))"
    }

    private func remove(_ account: Account) {
        let isLast = isOnlyAccount
        if isLast { dismiss() }
        Task { @MainActor in
            if isLast { try? await Task.sleep(for: .milliseconds(50)) }
            await workday.removeAccount(account.id)
        }
    }
}

private struct AccountRow: View {
    var workday: Workday
    let account: Account
    let onSignOut: (() -> Void)?

    @State private var signInError: String?

    private var needsSignIn: Bool { workday.accountsNeedingSignIn.contains(account) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(account.address)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if needsSignIn {
                    AccountSignInButton(workday: workday, account: account, error: $signInError)
                        .buttonStyle(.borderless)
                        .foregroundStyle(Brand.accent)
                }
                if let onSignOut {
                    Button("Sign Out", role: .destructive, action: onSignOut)
                        .buttonStyle(.borderless)
                }
            }
            if account.isCustomRegistration {
                Group {
                    Text("Client ID: \(account.clientID)")
                    Text(tenantLine)
                }
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Brand.textMuted)
            }
            if needsSignIn {
                Text("Needs you to sign in again.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if let signInError {
                SignInErrorText(message: signInError)
            }
        }
    }

    private var tenantLine: String {
        guard account.authority != PublishedConfig.authority,
              let tenant = URL(string: account.authority)?.lastPathComponent else { return "Tenant: any" }
        return "Tenant ID: \(tenant)"
    }
}
