// ContentView.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickKit
import SwiftUI

struct ContentView: View {
    var workday: Workday

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if DemoMode.isActive || !workday.accounts.accounts.isEmpty {
                SummaryView(workday: workday)
                    .task {
                        // .task re-fires when sheets dismiss; the nil-guard
                        // keeps subsequent re-mounts from re-fetching.
                        if workday.summary == nil {
                            await workday.refresh()
                        }
                    }
            } else {
                SignInView(workday: workday)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active && !workday.accounts.accounts.isEmpty {
                Task { await workday.refreshIfStale() }
            }
        }
    }
}

private struct SignInView: View {
    var workday: Workday

    @State private var isSigningIn = false
    @State private var errorMessage: String?
    @State private var showSettings = false
    @State private var showCustomRegistration = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.title2)
                        .foregroundStyle(Brand.accent)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Settings")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            VStack(spacing: 24) {
                Spacer()
                Text("Blick")
                    .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                    .foregroundStyle(.white)
                Text("Sign in with your Microsoft 365 account to get started.")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(Brand.textMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button(action: signIn) {
                    HStack(spacing: 8) {
                        if isSigningIn { ProgressView().tint(.white) }
                        Text(isSigningIn ? "Signing In\u{2026}" : "Sign In with Microsoft")
                    }
                    .font(.system(.body, design: .monospaced).weight(.medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: 280)
                    .padding(.vertical, 14)
                    .background(Brand.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .disabled(isSigningIn)
                Button("Use a custom registration") { showCustomRegistration = true }
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Brand.accent)
                    .disabled(isSigningIn)
                if let errorMessage {
                    Text(.init(errorMessage))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.red)
                        .tint(Brand.accent)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                Spacer()
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            SettingsView(workday: workday)
        }
        .sheet(isPresented: $showCustomRegistration) {
            AddAccountSheet(
                accounts: workday.accounts,
                title: "Custom Registration",
                clientID: UserDefaults.standard.string(forKey: AppStorageKey.customClientID) ?? "",
                tenantID: UserDefaults.standard.string(forKey: AppStorageKey.customTenantID) ?? "")
        }
    }

    private func signIn() {
        guard !isSigningIn else { return }
        isSigningIn = true
        errorMessage = nil
        Task {
            do {
                _ = try await workday.accounts.add(
                    clientID: UserDefaults.standard.string(forKey: AppStorageKey.customClientID) ?? "",
                    tenantID: UserDefaults.standard.string(forKey: AppStorageKey.customTenantID) ?? "")
            } catch {
                #if DEBUG
                let ns = error as NSError
                print("[Blick AuthError] domain=\(ns.domain) code=\(ns.code) localized=\(ns.localizedDescription) userInfo=\(ns.userInfo)")
                #endif
                errorMessage = signInFailureText(error)
            }
            isSigningIn = false
        }
    }
}
