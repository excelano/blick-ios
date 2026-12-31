// SendFailureTests.swift
// BlickGraphTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickGraph

struct SendFailureTests {
    private func refused(_ status: Int, code: String = "") -> GraphError {
        .httpError(method: "POST", path: "/me/sendMail", status: status,
                   body: #"{"error":{"code":"\#(code)","message":"No."}}"#)
    }

    @Test(arguments: [URLError.Code.notConnectedToInternet, .timedOut, .networkConnectionLost, .cannotFindHost])
    func aLostConnectionSaysSo(code: URLError.Code) {
        #expect(sendFailureText(URLError(code)) == "Couldn't send. Check your internet connection.")
    }

    @Test(arguments: [429, 503])
    func aBusyServiceSaysToTryAgain(status: Int) {
        #expect(sendFailureText(refused(status))
            == "Couldn't send. Microsoft 365 is busy, so try again in a minute.")
    }

    @Test func aRefusalNamesTheOrganization() {
        #expect(sendFailureText(refused(403, code: "ErrorAccessDenied"))
            == "Couldn't send. Your organization doesn't allow it.")
    }

    @Test func aFullMailboxIsNotCalledARefusal() {
        #expect(sendFailureText(refused(403, code: "ErrorQuotaExceeded"))
            == "Couldn't send. Your mailbox is full.")
        #expect(sendFailureText(refused(507)) == "Couldn't send. Your mailbox is full.")
    }

    @Test func anythingElseIsNotRecognized() {
        #expect(sendFailureText(refused(400)) == nil)
        #expect(sendFailureText(URLError(.cancelled)) == nil)
        #expect(sendFailureText(GraphError.invalidResponse) == nil)
    }
}
