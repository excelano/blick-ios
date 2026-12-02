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

    @Test func recordingAForgottenKeyAgainGivesItAnOwner() {
        var memory = OwnerMemory<String>()
        memory.record([(account: "a", keys: ["x"])])
        memory.forget(account: "a")
        memory.record([(account: "b", keys: ["x"])])
        #expect(memory.owner(of: "x") == "b")
        #expect(!memory.isForgotten("x"))
    }
}
