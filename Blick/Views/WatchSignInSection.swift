// WatchSignInSection.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import AuthenticationServices
import BlickKit
import SwiftUI

/// Settings section for signing the Apple Watch in on its own, so it can fetch
/// from Microsoft Graph when the iPhone is away. Off until the user signs the
/// watch in; shown only when a watch with Blick installed is paired.
struct WatchSignInSection: View {
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    let accounts: [Account]
    private let watchSignIn = WatchSignIn.shared
    @State private var chosenID: String?

    private var chosen: Account? {
        accounts.first { $0.id == chosenID } ?? accounts.first
    }

    private var signedInAccount: Account? {
        let id = watchSignIn.accountID(among: accounts)
        return accounts.first { $0.id == id }
    }

    var body: some View {
        if watchSignIn.isWatchAvailable {
            Section {
                switch watchSignIn.state {
                case .signedIn:
                    Label(signedInText, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Brand.textMuted)
                    Button("Remove from Apple Watch", role: .destructive) { watchSignIn.signOut() }
                case .working:
                    HStack {
                        Text("Signing in the watch")
                        Spacer()
                        ProgressView()
                    }
                case .notSignedIn:
                    signInButton
                case .failed(let message):
                    signInButton
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            } header: {
                Text("Apple Watch")
            } footer: {
                Text(footerText)
            }
            .listRowBackground(Brand.bgDarker)
        }
    }

    private var footerText: String {
        let base = "Signs the watch in on its own so it can refresh and act when your iPhone is away. This iPhone runs the Microsoft sign-in and passes the watch a one-time code. The watch exchanges it for its own token, which stays on the watch."
        guard accounts.count > 1 else { return base }
        return base + " The watch signs in to one account; with your iPhone away, it acts only on that account's mail and chats."
    }

    private var signedInText: String {
        guard accounts.count > 1, let account = signedInAccount else { return "Signed in on Apple Watch" }
        return "Signed in on Apple Watch as \(account.address)"
    }

    @ViewBuilder
    private var signInButton: some View {
        if accounts.count > 1 {
            Picker("Account", selection: Binding(get: { chosen?.id }, set: { chosenID = $0 })) {
                ForEach(accounts) { account in
                    Text(account.address).tag(Optional(account.id))
                }
            }
        }
        Button("Sign in on Apple Watch") {
            guard let account = chosen else { return }
            Task { await watchSignIn.signIn(account, using: webAuthenticationSession) }
        }
        .disabled(chosen == nil)
    }
}
