# Blick

Blick is a Microsoft 365 status panel for iPhone, iPad and Apple Watch: the next
meeting, the rest of the day's calendar, unread Outlook email, Teams chats with
new activity and Teams presence on one screen. From there you RSVP, reply, triage
mail, and set presence and Out of Office, and the Home Screen widget, Control
Center controls, Siri and Shortcuts, and the watch do the quick ones without
opening the app.

Blick holds any number of Microsoft 365 accounts and shows them as one day:
meetings, mail and chats from every account interleaved and tagged with the
account they came from, with a filter that narrows the screen to one account.
Every action goes through the account its item came from.
The widget adds up the unread counts across accounts and shows "Mixed" in place
of a presence when the accounts disagree; the watch does the same. A presence or
Out of Office change from the widget, Control Center, Siri, Shortcuts or the
watch applies to every account.

It talks only to Microsoft Graph and Microsoft identity, with each account's own
permissions. There is no backend, no analytics and no third-party SDK.

https://excelano.com/blick/ is the product page for every platform.

## Documents

[FEATURES.md](FEATURES.md) maps what the app does to where it is in the UI.
[PRIVACY.md](PRIVACY.md) states what data stays on the device and what leaves it,
and [SECURITY.md](SECURITY.md) how to report a vulnerability.
[IT-APPROVAL.md](IT-APPROVAL.md) is for a user whose employer requires an
administrator to approve the app before it can sign in.
[SELF-HOSTING.md](SELF-HOSTING.md) covers building your own copy against your own
Azure app registration and Apple Developer team.

## Building

The app builds with Xcode from `Blick.xcodeproj`, which fetches MSAL through Swift
Package Manager on first open. The unit tests live in the `BlickKit` package. A
Debug build launched with `--demo` shows two made-up accounts in place of
Microsoft 365 accounts.

> [!WARNING]
> Do NOT submit Blick, or a copy of it under another name, to the App Store. Apple's
> App Review Guideline 4.3 treats copies of other apps as spam, and a 4.3
> finding can flag the developer account that submitted it, so that every app
> the account sends afterwards is flagged too. Build it for your own devices and keep
> it there.

## License

MIT. See [LICENSE](LICENSE).
