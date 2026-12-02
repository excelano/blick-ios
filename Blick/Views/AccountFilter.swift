// AccountFilter.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickKit
import SwiftUI

struct AccountFilter: View {
    var workday: Workday

    var body: some View {
        let accounts = workday.accounts.accounts
        if accounts.count > 1 {
            Menu {
                Picker("Show", selection: viewed) {
                    Text("All accounts").tag(Workday.allAccounts)
                    ForEach(accounts) { account in
                        if workday.accountsNeedingSignIn.contains(account) {
                            Label(workday.accounts.label(for: account.id), systemImage: "exclamationmark.triangle")
                                .tag(account.id)
                        } else {
                            Text(workday.accounts.label(for: account.id)).tag(account.id)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(.headline, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Brand.textMuted)
                }
            }
            .accessibilityLabel("Showing \(title)")
            .accessibilityHint("Choose which account to show")
        }
    }

    private var viewed: Binding<String> {
        Binding { workday.viewed } set: { workday.viewed = $0 }
    }

    private var title: String {
        workday.isMerged ? "All accounts" : workday.accounts.label(for: workday.viewed)
    }
}
