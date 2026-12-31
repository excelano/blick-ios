// SendFailure.swift
// BlickGraph
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

/// What the composer says when sending fails with `error`, or nil for a
/// failure it does not recognize.
public func sendFailureText(_ error: Error) -> String? {
    if let error = error as? URLError {
        return connectionFailures.contains(error.code)
            ? "Couldn't send. Check your internet connection." : nil
    }
    guard case GraphError.httpError(_, _, let status, let body) = error else { return nil }
    if status == 507 || graphErrorCode(body) == "ErrorQuotaExceeded" {
        return "Couldn't send. Your mailbox is full."
    }
    switch status {
    case 429, 503: return "Couldn't send. Microsoft 365 is busy, so try again in a minute."
    case 403: return "Couldn't send. Your organization doesn't allow it."
    default: return nil
    }
}

private let connectionFailures: Set<URLError.Code> = [
    .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
    .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive
]

private func graphErrorCode(_ body: String) -> String? {
    struct Response: Decodable {
        struct Detail: Decodable { let code: String }
        let error: Detail
    }
    return try? JSONDecoder().decode(Response.self, from: Data(body.utf8)).error.code
}
