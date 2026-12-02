// OwnerMemoryTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickKit

struct OwnerMemoryTests {
    @Test func recordsOwnerPerKey() {
        var memory = OwnerMemory<String>()
        memory.record([(account: "a", keys: ["x"]), (account: "b", keys: ["y"])])
        #expect(memory.owner(of: "x") == "a")
        #expect(memory.owner(of: "y") == "b")
        #expect(memory.owner(of: "z") == nil)
    }

    @Test func firstAccountWinsSharedKey() {
        var memory = OwnerMemory<String>()
        memory.record([(account: "a", keys: ["x"]), (account: "b", keys: ["x"])])
        #expect(memory.owner(of: "x") == "a")
    }

    @Test func ownerSurvivesAbsentFromLaterRecord() {
        var memory = OwnerMemory<String>()
        memory.record([(account: "a", keys: ["x"])])
        memory.record([(account: "a", keys: ["y"])])
        #expect(memory.owner(of: "x") == "a")
        #expect(memory.owner(of: "y") == "a")
    }

    @Test func forgetDropsOnlyThatAccount() {
        var memory = OwnerMemory<String>()
        memory.record([(account: "a", keys: ["x"]), (account: "b", keys: ["y"])])
        memory.forget(account: "a")
        #expect(memory.owner(of: "x") == nil)
        #expect(memory.owner(of: "y") == "b")
    }

    @Test func forgetRemembersTheKeysItDropped() {
        var memory = OwnerMemory<String>()
        memory.record([(account: "a", keys: ["x"]), (account: "b", keys: ["y"])])
        memory.forget(account: "a")
        #expect(memory.isForgotten("x"))
        #expect(!memory.isForgotten("y"))
        #expect(!memory.isForgotten("never-seen"))
    }

    @Test func tombstonesBeyondTheLimitDropTheOldestRemovalFirst() {
        var memory = OwnerMemory<String>(tombstoneLimit: 3)
        memory.record([(account: "a", keys: ["a1", "a2"]), (account: "b", keys: ["b1", "b2"])])
        memory.forget(account: "a")
        memory.forget(account: "b")
        #expect(memory.isForgotten("b1"))
        #expect(memory.isForgotten("b2"))
        #expect([memory.isForgotten("a1"), memory.isForgotten("a2")].filter { $0 }.count == 1)
        memory.record([(account: "c", keys: ["c1", "c2", "c3"])])
        memory.forget(account: "c")
        #expect(["a1", "a2", "b1", "b2"].allSatisfy { !memory.isForgotten($0) })
        #expect(["c1", "c2", "c3"].allSatisfy { memory.isForgotten($0) })
    }

    @Test func tombstonesWithinTheLimitAllStay() {
        var memory = OwnerMemory<String>()
        let keys = (0..<1_000).map { "k\($0)" }
        memory.record([(account: "a", keys: keys)])
        memory.forget(account: "a")
        #expect(keys.allSatisfy { memory.isForgotten($0) })
    }

    @Test func recordingAForgottenKeyAgainGivesItAnOwner() {
        var memory = OwnerMemory<String>()
        memory.record([(account: "a", keys: ["x"])])
        memory.forget(account: "a")
        memory.record([(account: "b", keys: ["x"])])
        #expect(memory.owner(of: "x") == "b")
        #expect(!memory.isForgotten("x"))
    }
}
