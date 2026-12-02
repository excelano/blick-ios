# Security Policy

## Reporting a vulnerability

Please report suspected vulnerabilities privately, using the **Report a vulnerability** button on the Security tab of this repository. If that button is not there, or you would rather not go through GitHub, email david.anderson@excelano.com instead. I aim to respond within seven days.

Please do not open public issues for security problems.

## Supported versions

The latest release receives security fixes. Older versions are not supported. A fix ships in a new App Store release.

## What Blick can access

Blick connects only to Microsoft Graph and Microsoft identity endpoints, with the delegated permissions in `BlickKit/Sources/BlickKit/GraphScopes.swift` and each signed-in account's own token. It writes to a Microsoft 365 account only in response to an action the user takes, and an action on an item goes through the account the item came from; an item whose account cannot be found is not acted on. The widget, Control Center controls and App Intents make the same calls from the same device with the same tokens, and a presence or Out of Office change from them goes to every signed-in account with that account's own token.

The Apple Watch app receives non-credential status data from the iPhone over WatchConnectivity and relays actions back to it. If Sign in on Apple Watch is turned on, the watch obtains its own token from Microsoft through a single-use code the iPhone relays; no token moves between devices. The watch signs into one account, and while the iPhone is away it acts only on items from that account; actions on other accounts' items wait for the iPhone.

With permission, and only while Bogenzeit is turned on, Blick reads approximate location while the app is open.

## What Blick stores

Each account's Microsoft sign-in token is in the iOS Keychain, with iCloud sync off. The list of accounts (each one's address, display name and app registration), a snapshot of the last summary, and for each account its starred senders, pinned presence and the identifiers used to tell new messages from seen ones sit in an App Group container shared only with Blick's own extensions. Removing an account removes its token and its entries there. The app's preferences hold the display settings and the latest coordinates while Bogenzeit is on. Removing the app removes the container and the preferences. [PRIVACY.md](PRIVACY.md) describes each in full.
