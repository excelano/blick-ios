// MergeOrderTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickKit

struct MergeOrderTests {
    private struct Item: Equatable {
        let name: String
        let date: Date
    }

    private func item(_ name: String, _ seconds: Double) -> Item {
        Item(name: name, date: Date(timeIntervalSince1970: seconds))
    }

    @Test func newestFirstOrdersAcrossLists() {
        let merged = MergeOrder.newestFirst([[item("a1", 10), item("a2", 5)], [item("b1", 7)]], date: \.date)
        #expect(merged.map(\.name) == ["a1", "b1", "a2"])
    }

    @Test func newestFirstIsStableOnTies() {
        let merged = MergeOrder.newestFirst([[item("a1", 10), item("a2", 10)], [item("b1", 10)]], date: \.date)
        #expect(merged.map(\.name) == ["a1", "a2", "b1"])
    }

    @Test func earliestFirstOrdersAcrossLists() {
        let merged = MergeOrder.earliestFirst([[item("a1", 5), item("a2", 10)], [item("b1", 7)]], date: \.date)
        #expect(merged.map(\.name) == ["a1", "b1", "a2"])
    }

    @Test func earliestFirstIsStableOnTies() {
        let merged = MergeOrder.earliestFirst([[item("a1", 10)], [item("b1", 10), item("b2", 10)]], date: \.date)
        #expect(merged.map(\.name) == ["a1", "b1", "b2"])
    }
}
