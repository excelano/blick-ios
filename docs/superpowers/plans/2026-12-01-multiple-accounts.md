# Multiple accounts (iOS) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Blick for iOS holds several Microsoft 365 accounts, each with its own Entra registration, and shows them as one integrated workday filterable to one account, across the app, widgets, Control Center, Shortcuts and the watch.

**Architecture:** Each account keeps its own `Inbox` over its own `AccountSession` (MSAL) and `GraphClient`. A concrete `@Observable` `Workday` sits between the views and the inboxes: with one inbox in scope it passes through, with several it merges reads and routes each action to the owning inbox. The pure logic (accounts list, short names, key namespacing, the upgrade's key moves, conflicts, owner memory, presence agreement, snapshot merging, fan-out results) lives in BlickKit with tests; the app target holds the glue.

**Tech Stack:** Swift, SwiftUI with Observation, MSAL for iOS, WidgetKit, AppIntents, WatchConnectivity, Swift Testing in BlickKit.

**Spec:** `docs/superpowers/specs/2026-12-01-multiple-accounts-design.md`. The desktop implementation in `~/repos/m365/blick-dart` (`packages/blick_core/lib/src/accounts/`, `app/lib/state/`) is the reference for behavior.

## Global Constraints

- Published registration: client `0ce3820d-db53-4b2e-9621-6c4ccc086d5a`, authority `https://login.microsoftonline.com/organizations` (`PublishedConfig`). A custom tenant ID gives authority `https://login.microsoftonline.com/<tenant>`.
- Persisted identifiers never renamed: `group.com.excelano.checkin`, `group.com.excelano.checkin.watch`, the keychain group `com.microsoft.adalcache`, `msauth.com.excelano.checkin://auth`, the widget and control kinds, the notification prefixes `blick.meeting.`, `blick.message.`, `blick.reminder.`, and `blick.brief.next`. New identifiers go after the existing prefixes.
- No new network destination, SDK, Graph scope or telemetry. Tokens stay in the shared MSAL keychain cache.
- Short name: the address's domain without its last label (`david@contoso.com` → `contoso`, `a@x.co.uk` → `x.co`); the full address when another account has the same short name.
- An action whose owner account cannot be found does nothing and shows the "couldn't complete" transient error; it never runs on another account.
- Every Swift source file carries `// Author: David M. Anderson` then `// Built with AI assistance (Claude, Anthropic)` in its header; new files too.
- Commits follow Conventional Commits with no trailers of any kind.
- BlickKit tests use Swift Testing (`import Testing`, `@Test`, `#expect`), written before the code, run with `xcremote test BlickKit` from the worktree root; the app builds with `xcremote build`, the widget with `XCREMOTE_SCHEME=BlickWidgetExtension xcremote build`. `xcremote` takes the repo name from the directory's basename, so the worktree directory is named `blick-ios`: `/media/anderix/overflow/worktrees/multi-accounts/blick-ios`.
- User-facing strings are plain English literals, as the app has them today.
- The app target stops building at Task 6 and builds again at Task 11; Tasks 6–10 report their remaining compile errors, which must all lie in files a later task (7–11) changes. BlickKit tests run green throughout.

## Decisions this plan makes (the spec leaves them open)

- Account ID: a lowercased UUID string generated when the account is added. Namespaced key: `account.<id>.<key>` in the App Group suite.
- The accounts list is JSON under App Group key `accounts`. The viewed filter is `UserDefaults.standard` key `viewedAccount`, holding an account ID or `*` for All accounts. The last sender is `UserDefaults.standard` key `lastSenderAccount`.
- Notification identifiers gain the account ID after the prefix: `blick.meeting.<accountId>.<meetingId>`, `blick.reminder.<accountId>.<emailId>`, `blick.message.<accountId>.mail.<emailId>` and `.chat.<chatId>|<epoch>`. userInfo gains the key `account`. Each per-account scheduler clears only `<prefix><accountId>.`; the legacy unscoped forms are swept by the upgrade.
- A silent token failure that needs interaction marks the account as needing sign-in; interactive sign-in runs only from a user action (the sign-in prompt, Settings, adding an account). Background refresh never presents a web view.
- `Workday.pendingUndo` is the most recent undo registered by any inbox in scope, or the combined undo of the last fan-out bulk action. `Workday.transientMessage` is the most recent from any inbox in scope or from the Workday itself.
- Merged email browsing pages by date: each in-scope inbox's `recentInbox(before:)` page is fetched, the union is sorted newest first and trimmed to the page size, and the next cursor is the oldest kept item's date. Merged chat browsing keeps one `nextLink` per account in a `ChatCursor` and each "more" fetches every account that still has one, merging the results by time.
- Watch relay actions resolve their owner by item ID through `Workday`; the wire format is unchanged.

## Review Focus

- Two accounts hold the same Teams chat or receive the same meeting invite (same `chatId`, same `iCalUId`): ownership resolves to the first account in list order, the two meeting copies never mark each other as conflicts, and a third overlapping meeting conflicts with both. Tests in Tasks 4 and 9.
- An account's token expires while the app runs: only that account shows the sign-in prompt and banner; the others keep refreshing; nothing presents a web view from the background task. Tests in Task 6 (session state) and verification in Task 13.
- Upgrade interrupted after the accounts list was saved but before legacy keys were deleted: the next launch finishes without losing starred senders, presence pins or the new-message ledger, and does not create a second account. Test in Task 3.
- A row's owner inbox closes (account removed or signed out) while its row is on screen: the action does nothing and shows the error; it never routes elsewhere. Test in Task 4 (owner memory) and review in Task 10.
- A widget presence tap with one account needing sign-in and one Graph failure among three accounts: the snapshot shows what succeeded, the tap reports success, and the failed account keeps its old presence. Test in Task 14.

---

## Pass 1: the app

### Task 1: Accounts and short names

**Files:**
- Create: `BlickKit/Sources/BlickKit/Account.swift`
- Test: `BlickKit/Tests/BlickKitTests/AccountTests.swift`

**Interfaces:**
- Produces: `public struct Account: Codable, Equatable, Identifiable, Sendable { id: String; clientID: String; authority: String; homeAccountID: String; address: String; displayName: String; var isCustomRegistration: Bool }` (custom when either differs from `PublishedConfig`); `public struct AccountsStore: Sendable { init(suite: String = BlickSnapshot.appGroupIdentifier); func load() -> [Account]; func save(_ accounts: [Account]) }` (key `accounts`); `public enum AccountLabel { static func shortName(for account: Account, among all: [Account]) -> String }`; `public enum AccountRegistration { static func authority(tenantID: String) -> String; static func clientID(_ entered: String) -> String }` (blank or whitespace → published).

- [ ] **Step 1: Write the failing tests**

```swift
@Test func shortNameDropsLastLabel() {
    let a = account(address: "david@contoso.com")
    #expect(AccountLabel.shortName(for: a, among: [a]) == "contoso")
    let b = account(address: "d@fabrikam.co.uk")
    #expect(AccountLabel.shortName(for: b, among: [b]) == "fabrikam.co")
}
@Test func shortNameFallsBackToAddressOnCollision() {
    let a = account(id: "1", address: "d@contoso.com"), b = account(id: "2", address: "d@contoso.org")
    #expect(AccountLabel.shortName(for: a, among: [a, b]) == "d@contoso.com")
}
@Test func storeRoundTripsInOrder() { /* save [a, b] to a test suite, load == [a, b]; empty suite loads [] */ }
@Test func blankRegistrationFieldsMeanPublished() {
    #expect(AccountRegistration.clientID("  ") == PublishedConfig.clientID)
    #expect(AccountRegistration.authority(tenantID: "") == PublishedConfig.authority)
    #expect(AccountRegistration.authority(tenantID: "t1") == "https://login.microsoftonline.com/t1")
}
@Test func customRegistrationDetected() { /* clientID != published → true; both published → false */ }
```

Tests use a unique suite name per test (`"test.\(UUID())"`) and remove it with `UserDefaults().removePersistentDomain(forName:)`.

- [ ] **Step 2: Run `xcremote test BlickKit`; expect the new tests to fail to compile**
- [ ] **Step 3: Implement `Account.swift`.** `Constants.effectiveClientID`/`effectiveAuthority` in the app use `AccountRegistration` for their trimming so the rule lives once.
- [ ] **Step 4: Run `xcremote test BlickKit`; expect PASS**
- [ ] **Step 5: Commit** `feat: accounts list and short names`

### Task 2: Per-account stores

**Files:**
- Modify: `BlickKit/Sources/BlickKit/{StarredSenderStore,PreferredPresenceStore,AutomaticPresence,NewMessageTracker}.swift`
- Create: `BlickKit/Sources/BlickKit/AccountKeys.swift`
- Test: `BlickKit/Tests/BlickKitTests/AccountKeysTests.swift`, plus cases in the existing store tests

**Interfaces:**
- Produces: `public enum AccountKeys { static func key(_ base: String, account: String?) -> String }` (`nil` → `base`, else `account.<id>.<base>`); `static let accountScopedKeys: [String]` = `["starredSenders", "preferredPresence", "preferredPresenceExpiry", "focusPresence", "automaticPresenceExpiry", "newMessageTracker"]`. Each store gains `account: String? = nil` in its init after `suite`; `nil` keeps today's keys, so the widget and watch builds that pass nothing are unchanged until Pass 2.

- [ ] **Step 1: Write the failing tests:** `keyNamespacesByAccount` (`AccountKeys.key("starredSenders", account: "a1") == "account.a1.starredSenders"`, nil → unchanged); `storesForTwoAccountsDoNotShareState` for each of the four stores (star on account `a` is not starred on `b`; `PreferredPresenceStore` pin on `a` reads nil on `b`; `NewMessageTracker` record on `a` leaves `b` fresh); `nilAccountReadsLegacyKey` (a value written under the bare key is read by a store built with `account: nil`).
- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Implement** by routing every key the four stores use through `AccountKeys.key(_:account:)`. `PreferredPresenceStore.record(watchReport:)` is unchanged.
- [ ] **Step 4: Run, expect PASS** (the existing store tests still pass)
- [ ] **Step 5: Commit** `feat: per-account preference keys`

### Task 3: The upgrade's key moves

**Files:**
- Create: `BlickKit/Sources/BlickKit/SingleAccountUpgrade.swift`
- Test: `BlickKit/Tests/BlickKitTests/SingleAccountUpgradeTests.swift`

**Interfaces:**
- Consumes: `Account`, `AccountsStore`, `AccountKeys` (Tasks 1–2).
- Produces: `public enum SingleAccountUpgrade { static func run(existing: () -> Account?, suite: String = BlickSnapshot.appGroupIdentifier, standard: UserDefaults = .standard) -> Account? }`. `existing` is called only when the stored list is empty and builds the first account from the cached MSAL account (Task 6 supplies it). Order: copy each of `AccountKeys.accountScopedKeys` to its namespaced key unless the namespaced key already holds a value; save the list `[account]`; then delete the legacy keys and `customClientID`/`customTenantID` from `standard`. When the list is non-empty it deletes any legacy key whose namespaced copy exists under the first account and returns nil. Returns the account it created.

- [ ] **Step 1: Write the failing tests:** `movesEveryScopedKey` (all six legacy keys present → present under `account.<id>.` and gone from bare keys; list holds one account; custom keys gone from `standard`); `noCachedAccountDoesNothing` (`existing` returns nil → list stays empty, legacy keys untouched); `interruptedAfterSaveFinishesWithoutSecondAccount` (list already `[a]`, legacy keys still present, namespaced copies present → legacy deleted, list still `[a]`, `existing` never called); `doesNotOverwriteNewerNamespacedValue`; `runsOnceOnly` (second run returns nil and changes nothing).
- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Implement**
- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Commit** `feat: move the single account's keys on upgrade`

### Task 4: Merge logic

**Files:**
- Create: `BlickKit/Sources/BlickKit/{CrossAccountConflicts,OwnerMemory,PresenceAgreement,MergeOrder}.swift`
- Test: `BlickKit/Tests/BlickKitTests/{CrossAccountConflictsTests,OwnerMemoryTests,PresenceAgreementTests,MergeOrderTests}.swift`

**Interfaces:**
- Produces:
  - `public struct ConflictCandidate: Hashable, Sendable { account: String; id: String; iCalUId: String?; start: Date; end: Date; isDeclined: Bool }` and `public enum CrossAccountConflicts { static func conflicting(_ meetings: [ConflictCandidate]) -> Set<ConflictCandidate> }`. Two meetings conflict when neither is declined, they overlap (`a.start < b.end && b.start < a.end`), and they are not the same meeting: same account and id, or equal non-nil `iCalUId`.
  - `public struct OwnerMemory<Key: Hashable & Sendable>: Sendable { mutating func record(_ owners: [(account: String, keys: [Key])]); func owner(of key: Key) -> String?; mutating func forget(account: String) }`. `record` takes accounts in list order; a key already owned by an earlier account in the same call keeps that owner; a remembered key absent from the new call keeps its old owner.
  - `public enum PresenceAgreement { case agreed(Presence, isOutOfOffice: Bool), mixed([AccountPresence]) ; static func of(_ presences: [AccountPresence]) -> PresenceAgreement? }` (nil for an empty list) with `public struct AccountPresence: Codable, Equatable, Sendable { account: String; label: String; presence: Presence; isOutOfOffice: Bool }`.
  - `public enum MergeOrder { static func newestFirst<T>(_ lists: [[T]], date: (T) -> Date) -> [T]; static func earliestFirst<T>(_ lists: [[T]], date: (T) -> Date) -> [T] }`, both stable: equal dates keep account list order.

- [ ] **Step 1: Write the failing tests**, including: `sameICalUIdAcrossAccountsDoesNotConflict` plus a third meeting overlapping both is in the result along with both copies; `declinedNeverConflicts`; `touchingMeetingsDoNotConflict` (end == start); `crossAccountOverlapConflicts`; `firstAccountWinsSharedKey`; `ownerSurvivesAbsentFromLaterRecord`; `forgetDropsOnlyThatAccount`; `agreementNeedsPresenceAndOutOfOfficeEqual`; `mixedListsEveryAccountInOrder`; `newestFirstIsStableOnTies`.
- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Implement**
- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Commit** `feat: conflicts, ownership and presence across accounts`

### Task 5: Snapshot and brief across accounts

**Files:**
- Modify: `BlickKit/Sources/BlickKit/BlickSnapshot.swift`, `BlickKit/Sources/BlickKit/DailyBrief.swift`
- Test: `BlickKit/Tests/BlickKitTests/SnapshotMergeTests.swift`, `DailyBriefTests.swift`

**Interfaces:**
- Consumes: `AccountPresence`, `PresenceAgreement`, `MergeOrder` (Task 4).
- Produces: optional added fields, decoded tolerantly like the rest: `SnapshotEmail.account: String?`, `SnapshotChat.account: String?`, `BlickSnapshot.accountPresences: [AccountPresence]?`. `public static func merged(_ parts: [(account: String, label: String, snapshot: BlickSnapshot)], now: Date) -> BlickSnapshot`: next meeting earliest not-yet-ended across parts, later meetings merged earliest first, counts summed, top emails and chats merged newest first and capped to the largest part's count, each tagged with its account; `presence`/`isOutOfOffice` hold the agreed value or else the first part's; `accountPresences` lists every part (nil when one part). `public static func patchAndReload(account: String, presence: Presence, isOutOfOffice: Bool, suite:)` updates that account's entry and recomputes `presence`/`isOutOfOffice` the same way; with no `accountPresences` it behaves as today's `patchAndReload(presence:isOutOfOffice:)`. `public var isMixed: Bool` (true when `accountPresences` disagree). `DailyBrief.Meeting` gains `label: String? = nil`; the title becomes `First up: <subject> (<label>) at <time>` when the label is set.
- [ ] **Step 1: Write the failing tests:** `mergedSumsCountsAndTagsItems`; `mergedNextMeetingIsEarliestAcrossAccounts`; `mergedPresenceMixedFallsBackToFirst` (`isMixed` true, `presence` = first part's); `singlePartHasNoAccountPresences`; `oldSnapshotWithoutNewFieldsDecodes` (JSON from today's encoder decodes); `patchRecomputesAgreement`; `briefTitleCarriesLabel` (`"First up: Standup (contoso) at 9:00"`) and unchanged without a label.
- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Implement**
- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Commit** `feat: merge the widget snapshot and brief across accounts`

### Task 6: Account sessions replace the single sign-in

**Files:**
- Create: `Blick/Services/AccountSession.swift`, `Blick/Services/Accounts.swift`
- Modify: `Blick/Services/AuthService.swift` (removed; its `AuthError` and the admin-consent helpers move to `AccountSession.swift`), `Blick/Services/GraphClient.swift`, `Blick/Utilities/Constants.swift`

**Interfaces:**
- Consumes: `Account`, `AccountsStore`, `AccountRegistration`, `SingleAccountUpgrade` (Tasks 1, 3).
- Produces:
  - `@MainActor @Observable final class AccountSession { let account: Account; private(set) var needsSignIn: Bool; var homeTenantId: String?; func accessToken(enableTeams: Bool) async throws -> String` (silent only; an interaction-required or missing MSAL account sets `needsSignIn` and throws `AuthError.signInRequired`); `func signIn() async throws` (interactive with `loginHint = account.address`; a result whose `homeAccountId.identifier` differs from `account.homeAccountID` removes that MSAL account and throws `AuthError.wrongAccount`); `func remove()` (removes the MSAL account) }`.
  - `@MainActor @Observable final class Accounts { private(set) var accounts: [Account]; private(set) var sessions: [String: AccountSession]; func add(clientID: String, tenantID: String) async throws -> Account` (interactive with `promptType = .selectAccount`; reads `/me` for address and display name; throws `AuthError.alreadyAdded` when an account has the same `homeAccountID`, removing the new MSAL account only when it is not that existing one's); `func remove(_ id: String)`; `func label(for id: String) -> String`; `static func load() -> Accounts` (runs `SingleAccountUpgrade` with the first cached MSAL account of the legacy effective registration) }`. One `MSALPublicClientApplication` per distinct `clientID|authority`, cached in `Accounts`, all with redirect `Constants.redirectURI`.
  - `GraphClient.init(session: AccountSession, enableTeams: Bool)`; `AppTokenProvider` wraps the session.
  - `AuthError` gains `.wrongAccount` ("That sign-in was for a different account. Sign in as <address>.") and `.alreadyAdded` ("That account is already added.").

- [ ] **Step 1: Implement**, porting the admin-consent detection unchanged. The App Group keys `effectiveClientID`/`effectiveAuthority` are no longer written; Pass 2 replaces their reader.
- [ ] **Step 2: Build with `xcremote build`** (expect failures only in `BlickApp`, `Inbox` and views that Tasks 7–11 change; note them in the report)
- [ ] **Step 3: Commit** `feat: a session per account`

### Task 7: An inbox per account

**Files:**
- Modify: `Blick/Services/Inbox.swift`, `Blick/Services/{MeetingNotifications,MessageNotifications,EmailReminders,NotificationRouter}.swift`

**Interfaces:**
- Consumes: `AccountSession`, `GraphClient(session:)`, the stores' `account:` parameter.
- Produces: `Inbox.init(session: AccountSession, graphClient: GraphClient, teamsEnabled: Bool)`; `let accountID: String`; `var notificationLabel: String?` (set by `Workday`; prefixed to notification titles as `"<label>: "` when non-nil); `func snapshotPart() -> BlickSnapshot?` (today's snapshot builder without saving); `var onChange: (() -> Void)?` called where `publishStatusSnapshot()` was; `func takePendingUndo() -> UndoableBulkAction?`; `UndoableBulkAction.registeredAt: Date` and `TransientMessage.shownAt: Date`; `func close() async` (ends the presence session with `clearSessionPresence(sessionId: account.clientID)` when the token still works, clears its pending notifications, the four stores' keys and its reminders). `presenceSessionId` becomes `session.account.clientID`. The daily brief, the badge and snapshot saving leave `Inbox` (Task 9 owns them); `Inbox.rescheduleDailyBrief` is removed. Notification schedulers take `accountID` and use the identifiers in Decisions; userInfo carries `account`. `NotificationRouter.emailToOpen` becomes `(email: Email, account: String?)?`; a legacy notification without `account` opens in whatever is in view.

- [ ] **Step 1: Implement.** `refreshForIntent` and the `apply*` paths call `session.accessToken`.
- [ ] **Step 2: Build;** remaining errors only in `BlickApp` and views
- [ ] **Step 3: Commit** `feat: an inbox per account`

### Task 8: Upgrade wiring for notifications

**Files:**
- Modify: `Blick/Services/Accounts.swift`, `Blick/Services/EmailReminders.swift`, `Blick/Services/MeetingNotifications.swift`, `Blick/Services/MessageNotifications.swift`

**Interfaces:**
- Produces: `EmailReminders.adoptLegacy(accountID: String) async` re-adds each pending `blick.reminder.<emailId>` request under `blick.reminder.<accountID>.<emailId>` with the same trigger and content plus `account`, then removes the legacy ones. `MeetingNotifications.clearLegacy()` and `MessageNotifications.clearLegacy()` remove pending and delivered requests whose identifier after the prefix does not start with a known account ID. `Accounts.load()` calls all three when the upgrade created an account.
- [ ] **Step 1: Implement**
- [ ] **Step 2: Build**
- [ ] **Step 3: Commit** `feat: carry pending reminders through the upgrade`

### Task 9: The workday, reading

**Files:**
- Create: `Blick/Services/Workday.swift`
- Modify: `Blick/Models/{Meeting,InboxItem}.swift` only if a helper is needed

**Interfaces:**
- Consumes: `Accounts`, `Inbox`, `CrossAccountConflicts`, `OwnerMemory`, `PresenceAgreement`, `MergeOrder`, `BlickSnapshot.merged`, `DailyBrief`.
- Produces: `@MainActor @Observable final class Workday` with `init(accounts: Accounts, makeInbox: (AccountSession) -> Inbox)`; `private(set) var inboxes: [String: Inbox]` (open inboxes of signed-in accounts); `var viewed: String` (`*` or an account ID, persisted to `viewedAccount`, defaulting to `*` once a second account exists and to the only account otherwise); `var isMerged: Bool`; `var inScope: [Inbox]`. The read surface of `Inbox` that the views use (section 1 and the computed accessors in `Inbox`), with the same names and types: one inbox in scope returns its values; several merge them (`summary` merged with `MergeOrder.newestFirst` and `totalUnreadEmails` summed; `meetingsById` union keyed by `"<account>/<id>"` only inside `Workday`, while `nextMeeting`, `laterToday`, `agendaMeetings`, `allKnownMeetings` return `Meeting` values whose `hasConflict` comes from `CrossAccountConflicts` over every in-scope meeting; `currentPresence`/`isOutOfOffice` from the agreement, with `presenceAgreement: PresenceAgreement?` exposed for the menu). `func owner(ofEmail id: String) -> Inbox?`, `owner(ofChat chatId: String)`, `owner(ofMeeting id: String)` backed by three `OwnerMemory`s recorded on every inbox `onChange`; `func tag(forEmail:)`, `tag(forChat:)`, `tag(forMeeting:) -> String?` (the short name, nil unless merged). On every inbox change it publishes `BlickSnapshot.merged` over every signed-in inbox (whatever `viewed` is), saves it, reloads the status surfaces and pushes to the watch; sets the badge to the summed unread emails and chats; and reschedules the one daily brief across every inbox with labels when there is more than one account. `func refresh(fetchAllEmails: Bool = false) async` refreshes every open inbox in parallel; `refreshIfStale`, `refreshForIntent` likewise. Accounts needing sign-in have no inbox and are listed in `var accountsNeedingSignIn: [Account]`. `var totals: WorkdayTotals` (`unreadEmails`, `unreadChats`, `remainingMeetings`, `nextMeeting`, `laterToday`, `summary`, `presence: PresenceAgreement?`) is computed over every signed-in inbox whatever `viewed` is, for the intents. The class is verified by building and by Task 13; its merge rules are the BlickKit helpers tested in Tasks 4–5.

- [ ] **Step 1: Implement**
- [ ] **Step 2: Build**
- [ ] **Step 3: Commit** `feat: the workday merges every account's reads`

### Task 10: The workday, acting

**Files:**
- Modify: `Blick/Services/Workday.swift`

**Interfaces:**
- Produces: every `Inbox` method the views, intents and watch closures call (section 2 of the map: email, chat, meeting, presence, compose, browse, undo/bulk, reminders, stars, watch relay), with the same signatures, on `Workday`. Item actions route through `owner(of…)` and fail closed. Fan-out actions (`markAllVisibleRead`, the `mark…Read` filters, `setFlaggedAllVisible`, `markTodayUnread`, `markFlaggedUnread`, `markTodayChatsUnread`, `markAllFromSenderRead`, `markAllWithSubjectRead`) run on every in-scope inbox in parallel, then collect each inbox's `takePendingUndo()` into one combined `UndoableBulkAction` whose summary sums the counts (`"Marked 7 read"`). Presence, Out of Office and the status message run on every signed-in inbox whatever `viewed` is; failures produce one transient error `"Couldn't update <labels joined by ", ">"."`. `star(displayName:address:)` and `unstar(address:)` from Settings run on every inbox; `star(_ email:)` and row unstars run on the owner. `starredSenders` is the union by normalized address. Compose methods gain `from account: String?` (nil = the viewed account, or `lastSenderAccount` when merged; sending records `lastSenderAccount`). `recentInbox(before:)` and `recentChats(after: ChatCursor?) -> (chats: [ChatMessage], cursor: ChatCursor?)` follow Decisions. `freeBusy` uses the sending account. `func removeAccount(_ id: String) async` closes the inbox, forgets its owners, calls `accounts.remove`, and resets `viewed` when it was that account. `func signIn(_ id: String) async` runs the session's interactive sign-in and opens its inbox.
- [ ] **Step 1: Implement**
- [ ] **Step 2: Build**
- [ ] **Step 3: Commit** `feat: the workday routes actions to their account`

### Task 11: The app runs on the workday

**Files:**
- Modify: `Blick/BlickApp.swift`, every view in the map's section 4 that takes `inbox: Inbox` (rename the parameter to `workday: Workday`), `Blick/Intents/*.swift` (`@Dependency var workday: Workday`), `Blick/Services/PhoneConnectivity.swift` wiring, `Blick/Services/NotificationCenterDelegate.swift`, `Blick/Views/SummaryView.swift` (routed email opens through the owner and moves `viewed` to the email's account unless merged)

**Interfaces:**
- Consumes: `Accounts.load()`, `Workday`.
- Produces: the app builds and runs with one account exactly as before. The count, next-meeting, workday-summary, unread-from-sender and current-presence intents read `workday.totals` (and `unreadCount(fromSenderMatching:)` summed over every signed-in inbox), so they answer for every account whatever the filter. `AppDependencyManager` registers `workday`, `accounts` and the `StatusActions` box over `workday.applyPresence`/`applyOutOfOffice`.
- [ ] **Step 1: Implement**
- [ ] **Step 2: Build; expect success**
- [ ] **Step 3: Commit** `refactor: views and intents read the workday`

### Task 12: Accounts in the interface

**Files:**
- Create: `Blick/Views/AccountFilter.swift`, `Blick/Views/AddAccountSheet.swift`, `Blick/Views/AccountTag.swift`
- Modify: `Blick/Views/{SettingsView,SummaryView,EmailRow,ChatRow,MeetingCard,LaterMeetingRow,PresenceMenu,ComposeView,NewMeetingView,ConflictResolutionSheet,InboxBanners,ContentView}.swift`

**Interfaces:**
- Produces: Settings' "Custom Azure registration" section becomes "Accounts": each account by address, its client and tenant shown when custom, "Sign in" when it needs sign-in, swipe or button Remove with a confirmation naming the address, and "Add account" opening `AddAccountSheet` (client ID and tenant ID fields, blank means published; errors shown inline). `AccountFilter` is a menu at the top of the summary, hidden with one account, listing "All accounts" then each short name. Rows and cards show `AccountTag` (the short name in a small capsule) when `workday.tag(...)` is non-nil. The presence menu shows "Mixed" with each account's presence beneath it when the agreement is mixed. Compose and New meeting show a From picker when merged, defaulting to `lastSenderAccount`. With the filter on an account needing sign-in, the summary shows a sign-in prompt for it; merged, a banner names the accounts needing sign-in with a Sign in button each. The first-run sign-in screen calls `accounts.add(clientID: "", tenantID: "")` unless the custom fields are filled.
- [ ] **Step 1: Implement**
- [ ] **Step 2: Build**
- [ ] **Step 3: Commit** `feat: accounts in settings, the filter and account tags`

### Task 13: Demo accounts, verification and the docs

**Files:**
- Modify: `Blick/DemoData.swift`, `Blick/Services/Workday.swift` (demo builds two inboxes), `README.md`, `FEATURES.md`, `PRIVACY.md`, `SECURITY.md`, `SELF-HOSTING.md`, `IT-APPROVAL.md` where they describe the single account or the custom registration, `CLAUDE.md` (the `Workday` layer and the new persisted identifiers in the do-not-rename list)
- [ ] **Step 1:** Demo runs two accounts, `northwind.example` and `tailspin.example`, with one meeting in each overlapping the other and one meeting with the same `iCalUId` in both.
- [ ] **Step 2: Verify on the simulator** with `xcremote build` and `xcremote shot`: demo merged view shows tags, the cross-account conflict on both copies' neighbor and none between the copies, the filter narrows to one account, the presence menu shows Mixed after setting one account's demo presence differently. Save screenshots under the scratchpad and list them in the report.
- [ ] **Step 3: Update the docs** per `~/notes/doc_standards.md` (present tense, each fact once).
- [ ] **Step 4: Commit** `docs: multiple accounts`

## Pass 2: widgets, Control Center, Shortcuts and the watch

### Task 14: The extension acts for every account

**Files:**
- Create: `BlickKit/Sources/BlickKit/StatusFanOut.swift`
- Modify: `BlickWidget/WidgetTokenProvider.swift`, `BlickWidget/WidgetStatusActions.swift`
- Test: `BlickKit/Tests/BlickKitTests/StatusFanOutTests.swift`

**Interfaces:**
- Consumes: `AccountsStore`, `BlickSnapshot.patchAndReload(account:…)`.
- Produces: `public enum StatusFanOut { enum Outcome: Equatable { case applied(Presence, isOutOfOffice: Bool), needsSignIn, failed }; static func run(_ accounts: [Account], _ action: (Account) async -> Outcome) async -> [String: Outcome]; static func succeeded(_ outcomes: [String: Outcome]) -> Bool }` (true when any applied, or when none failed and at least one applied; false when every attempted account failed). `WidgetTokenProvider(account: Account)` builds the MSAL client from the account's registration and finds the MSAL account by `homeAccountID`; a missing account or interaction-required maps to `.needsSignIn`. `WidgetStatusActions` loads the accounts, fans out with per-account `PreferredPresenceStore(account:)` and `sessionId: account.clientID`, patches each applied account into the snapshot, and throws only when `succeeded` is false. With no stored accounts it acts as today on the legacy keys.
- [ ] **Step 1: Write the failing tests:** `oneAppliedOneNeedsSignInOneFailedSucceeds`; `allFailedFails`; `allNeedSignInFails`; `runsEveryAccount`.
- [ ] **Step 2–4: Run FAIL, implement, run PASS; build the widget scheme**
- [ ] **Step 5: Commit** `feat: widget and Control Center status for every account`

### Task 15: Mixed presence on the widget and Control Center

**Files:**
- Modify: `BlickWidget/BlickWidget.swift`, `BlickWidget/BlickControls.swift`, `BlickKit/Sources/BlickKit/PresenceStyle.swift`
- [ ] **Step 1:** When `snapshot.isMixed`, the widget's presence shows "Mixed" with the neutral style `PresenceStyle.mixed` (add it); the presence control's toggle reads the first account's state as today, and its label reads "Mixed".
- [ ] **Step 2: Build the widget scheme**
- [ ] **Step 3: Commit** `feat: mixed presence on the widget`

### Task 16: Shortcuts across accounts

**Files:**
- Modify: `Blick/Intents/{CurrentPresenceIntent,IntentSpeech,UnreadFromSenderIntent,PresenceFocusFilter}.swift`, `BlickKit/Sources/BlickKit/StatusSpeech.swift`
- Test: `BlickKit/Tests/BlickKitTests/BlickKitTests.swift` (status speech cases)
- [ ] **Step 1: Write the failing test** `mixedPresenceSpeech`: `StatusSpeech` for `.mixed([contoso available, fabrikam busy])` speaks `"Your status is mixed: contoso is Available, fabrikam is Busy."`.
- [ ] **Step 2–4: FAIL, implement, PASS.** `CurrentPresenceIntent` speaks from `workday.totals.presence`. The Focus filter applies to every signed-in account.
- [ ] **Step 5: Commit** `feat: Shortcuts answer for every account`

### Task 17: The watch

**Files:**
- Modify: `BlickKit/Sources/BlickKit/WatchSignInWire.swift` (field `accountID`), `Blick/Services/WatchSignIn.swift`, `Blick/Views/WatchSignInSection.swift`, `BlickWatch Watch App/{WatchSignInRelay,WatchSessionReceiver,WatchStandalone,WatchGlanceView,WatchMessageLists}.swift`, `BlickWatchWidget/BlickWatchWidget.swift`, `Blick/Services/Workday.swift` (removal tells the watch to sign out), `Blick/Services/PhoneConnectivity.swift` (a watch presence-pin report records on the watch's account's store)
- Test: `BlickKit/Tests/BlickKitTests/WatchStandaloneScopeTests.swift`

**Interfaces:**
- Produces: `public enum WatchStandaloneScope { static func canAct(itemAccount: String?, watchAccount: String?) -> Bool }` (true when either is nil or they are equal). The phone stores the watch's account ID (`UserDefaults.standard` key `watchAccount`) and sends it with the `begin` step; the watch stores it beside its token. With more than one account, the watch section shows an account picker before "Sign in". Removing that account sends `Step.signOut` and clears `watchAccount`. On the watch, when the phone is unreachable, actions on an item where `canAct` is false do not run and show "Needs your iPhone"; a standalone presence or Out of Office change applies to the watch's account and the watch shows "Set for <label> only" (the label from the snapshot's `accountPresences`, or nothing with one account). The glance and the complications render "Mixed" from `snapshot.isMixed`.
- [ ] **Step 1: Write the failing test** `canActOnlyOnOwnAccountItems` (nil item account → true; mismatch → false; nil watch account → true).
- [ ] **Step 2–4: FAIL, implement, PASS;** build the app and the watch scheme (`XCREMOTE_SCHEME="BlickWatch Watch App" xcremote build`)
- [ ] **Step 5: Commit** `feat: the watch with several accounts`

### Task 18: Verify the second pass and update the docs

- [ ] **Step 1:** On the simulator with demo accounts, the widget shows summed counts and Mixed; record screenshots.
- [ ] **Step 2:** `FEATURES.md`, `README.md` and `SECURITY.md` describe the widget, Shortcuts and watch behavior with several accounts.
- [ ] **Step 3: Commit** `docs: widgets, Shortcuts and the watch with several accounts`
