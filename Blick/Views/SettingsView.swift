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
    @State private var showSignOutConfirm = false

    @AppStorage(AppStorageKey.customClientID) private var storedClientID: String = ""
    @AppStorage(AppStorageKey.customTenantID) private var storedTenantID: String = ""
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

    /// Edits go into the draft fields; they only land in `@AppStorage` when
    /// the user taps Save or Reset, so dismissing without saving discards.
    @State private var draftClientID: String = ""
    @State private var draftTenantID: String = ""

    var body: some View {
        NavigationStack {
            Form {
                notificationsSection
                dailyBriefSection
                starredSendersSection
                layoutSection
                if isSignedIn && Constants.teamsEnabled {
                    workingHoursSection
                }
                bogenzeitSection
                if isSignedIn {
                    WatchSignInSection()
                    signOutSection
                } else {
                    advancedSection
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
            .confirmationDialog("Sign out of Blick?",
                                isPresented: $showSignOutConfirm,
                                titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { signOut() }
                Button("Cancel", role: .cancel) { }
            }
            .onAppear {
                draftClientID = storedClientID
                draftTenantID = storedTenantID
            }
        }
        .preferredColorScheme(.dark)
    }

    private var isSignedIn: Bool { !workday.accounts.accounts.isEmpty }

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

    private var advancedSection: some View {
        Section {
            TextField("Application (client) ID", text: $draftClientID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .font(.system(.body, design: .monospaced))
                .listRowBackground(Brand.bgDarker)
            TextField("Directory (tenant) ID", text: $draftTenantID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .font(.system(.body, design: .monospaced))
                .listRowBackground(Brand.bgDarker)
            Button("Save") {
                save()
            }
            .foregroundStyle(Brand.accent)
            .frame(maxWidth: .infinity, alignment: .center)
            .listRowBackground(Brand.bgDarker)
            Button("Reset to defaults", role: .destructive) {
                resetToDefaults()
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .listRowBackground(Brand.bgDarker)
        } header: {
            Text("Custom Azure registration")
        } footer: {
            Text("Leave both blank to use Excelano's published registration. Leave the Directory (tenant) ID blank to sign in against any tenant. Your registration must accept msauth.com.excelano.checkin://auth as a redirect URI.")
        }
    }

    private var signOutSection: some View {
        Section {
            Button(role: .destructive) {
                showSignOutConfirm = true
            } label: {
                Text("Sign Out")
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .listRowBackground(Brand.bgDarker)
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

    private func save() {
        storedClientID = draftClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        storedTenantID = draftTenantID.trimmingCharacters(in: .whitespacesAndNewlines)
        dismiss()
    }

    private func resetToDefaults() {
        draftClientID = ""
        draftTenantID = ""
        storedClientID = ""
        storedTenantID = ""
        dismiss()
    }

    private func signOut() {
        dismiss()
        // Let the sheet dismissal animate before the parent view swaps;
        // otherwise the cross-fade looks chopped.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            WatchSignIn.shared.signOut()
            for account in workday.accounts.accounts {
                await workday.removeAccount(account.id)
            }
        }
    }
}
