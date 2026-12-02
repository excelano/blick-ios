// AddAccountSheet.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickKit
import SwiftUI

struct AddAccountSheet: View {
    var workday: Workday
    let title: String

    @Environment(\.dismiss) private var dismiss
    @State private var clientID: String
    @State private var tenantID: String
    @State private var isAdding = false
    @State private var errorMessage: String?

    init(workday: Workday, title: String = "Add Account", clientID: String = "", tenantID: String = "") {
        self.workday = workday
        self.title = title
        _clientID = State(initialValue: clientID)
        _tenantID = State(initialValue: tenantID)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    registrationField("Application (client) ID", text: $clientID)
                    registrationField("Directory (tenant) ID", text: $tenantID)
                } header: {
                    Text("Registration")
                } footer: {
                    Text("Leave both blank to use Excelano's published registration. Leave the Directory (tenant) ID blank to sign in against any tenant. Your registration must accept msauth.com.excelano.checkin://auth and msauth.com.excelano.checkin.CheckInWidget://auth as redirect URIs.")
                }
                if let errorMessage {
                    Section {
                        SignInErrorText(message: errorMessage)
                            .listRowBackground(Brand.bgDarker)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Brand.bg)
            .disabled(isAdding)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Brand.accent)
                        .disabled(isAdding)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isAdding {
                        ProgressView().tint(Brand.accent)
                    } else {
                        Button("Sign in", action: add)
                            .foregroundStyle(Brand.accent)
                            .disabled(workday.signingIn != nil)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isAdding)
    }

    private func registrationField(_ label: String, text: Binding<String>) -> some View {
        TextField(label, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .font(.system(.body, design: .monospaced))
            .listRowBackground(Brand.bgDarker)
    }

    private func add() {
        guard !isAdding else { return }
        isAdding = true
        errorMessage = nil
        Task {
            do {
                try await workday.addAccount(clientID: clientID, tenantID: tenantID)
                dismiss()
            } catch {
                errorMessage = signInFailureText(error)
            }
            isAdding = false
        }
    }
}
