// AccountSignIn.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickKit
import MSAL
import SwiftUI

func signInFailureText(_ error: any Error) -> String? {
    let nsError = error as NSError
    if nsError.domain == MSALErrorDomain && nsError.code == MSALError.userCanceled.rawValue { return nil }
    return error.localizedDescription
}

struct SignInErrorText: View {
    let message: String

    var body: some View {
        Text(LocalizedStringKey(message))
            .font(.footnote)
            .foregroundStyle(.orange)
            .tint(Brand.accent)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct AccountSignInButton: View {
    var workday: Workday
    let account: Account
    @Binding var error: String?

    var body: some View {
        Button {
            error = nil
            Task {
                do {
                    try await workday.signIn(account.id)
                } catch {
                    self.error = signInFailureText(error)
                }
            }
        } label: {
            if workday.signingIn == account.id {
                ProgressView()
            } else {
                Text("Sign in")
            }
        }
        .disabled(workday.signingIn != nil)
        .accessibilityLabel("Sign in to \(account.address)")
    }
}

struct AccountSignInPrompt: View {
    var workday: Workday
    let account: Account
    @State private var error: String?

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 80)
            Image(systemName: "person.crop.circle.badge.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text("\(account.address) needs you to sign in again.")
                .font(.callout)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            AccountSignInButton(workday: workday, account: account, error: $error)
                .buttonStyle(.borderedProminent)
                .tint(Brand.accent)
            if let error {
                SignInErrorText(message: error)
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: 80)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
    }
}

struct AccountsNeedingSignInBanner: View {
    var workday: Workday

    var body: some View {
        VStack(spacing: 8) {
            ForEach(workday.accountsNeedingSignIn) { account in
                Row(workday: workday, account: account)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private struct Row: View {
        var workday: Workday
        let account: Account
        @State private var error: String?

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "person.crop.circle.badge.exclamationmark")
                        .font(.footnote)
                    Text("\(account.address) needs you to sign in again.")
                        .font(.footnote.weight(.medium))
                    Spacer(minLength: 8)
                    AccountSignInButton(workday: workday, account: account, error: $error)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Brand.accent)
                        .buttonStyle(.plain)
                }
                .foregroundStyle(.orange)
                if let error {
                    SignInErrorText(message: error)
                }
            }
        }
    }
}
