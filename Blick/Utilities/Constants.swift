// Constants.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import BlickKit

enum Constants {
    static let redirectURI = "msauth.com.excelano.checkin://auth"
    static let keychainSharingGroup = "com.microsoft.adalcache"

    static let teamsEnabled: Bool = true

    /// Identifier the OS uses for our background refresh task. Must match
    /// the `BGTaskSchedulerPermittedIdentifiers` entry in Info.plist.
    static let backgroundRefreshIdentifier = "com.excelano.checkin.refresh"

    /// Lower bound iOS uses when scheduling our next background run.
    /// Actual run time is at the system's discretion and can be much
    /// later (or never, on a quiet day or after a force-quit).
    static let backgroundRefreshInterval: TimeInterval = 15 * 60

    /// User-supplied client ID if set, otherwise the published default.
    static var effectiveClientID: String {
        AccountRegistration.clientID(UserDefaults.standard.string(forKey: AppStorageKey.customClientID) ?? "")
    }

    /// `https://login.microsoftonline.com/<tenant>` where `<tenant>` is the
    /// user-supplied Directory (tenant) ID, or the published `organizations`
    /// authority when none is set.
    static var effectiveAuthority: String {
        AccountRegistration.authority(tenantID: UserDefaults.standard.string(forKey: AppStorageKey.customTenantID) ?? "")
    }
}

enum AppStorageKey {
    static let customClientID = "customClientID"
    static let customTenantID = "customTenantID"
    static let showingAllEmails = "showingAllEmails"
    static let viewedAccount = "viewedAccount"
    static let lastSenderAccount = "lastSenderAccount"
    static let watchAccount = "watchAccount"
    static let meetingNotifications = "meetingNotifications"
    /// Per-channel `NudgeScope` raw values. Unset reads as the default.
    static let emailNudgeScope = "emailNudgeScope"
    static let chatNudgeScope = "chatNudgeScope"
    static let combinedInbox = "combinedInbox"
    static let offlineOutsideWorkingHours = "offlineOutsideWorkingHours"
    static let dailyBrief = "dailyBrief"
    static let dailyBriefMinute = "dailyBriefMinute"
    static let dailyBriefWeekdaysOnly = "dailyBriefWeekdaysOnly"
    static let bogenzeit = "bogenzeit"
    static let bogenzeitScale = "bogenzeitScale"
    static let bogenzeitPrecision = "bogenzeitPrecision"
    static let bogenzeitHidesCivilTime = "bogenzeitHidesCivilTime"
    static let bogenzeitLatitude = "bogenzeitLatitude"
    static let bogenzeitLongitude = "bogenzeitLongitude"
}
