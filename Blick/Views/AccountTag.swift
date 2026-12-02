// AccountTag.swift
// Blick
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import BlickKit
import SwiftUI

struct AccountTag: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.caption2.weight(.medium))
            .foregroundStyle(Brand.textMuted)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: 160)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .overlay(Capsule().strokeBorder(Brand.textMuted.opacity(0.4)))
            .accessibilityLabel("Account: \(label)")
    }
}
