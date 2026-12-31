// AllDayEventTests.swift
// BlickGraphTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickGraph

struct AllDayEventTests {
    private static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private static let zones = ["America/Chicago", "Asia/Tokyo"]

    @Test(arguments: zones)
    func anAllDayEventKeepsItsDate(zone: String) {
        let calendar = Self.calendar(zone)
        let start = parseGraphDate("2026-11-26T00:00:00.0000000", timeZone: "UTC", isAllDay: true, calendar: calendar)
        #expect(start == calendar.date(from: DateComponents(year: 2026, month: 11, day: 26)))
    }

    @Test(arguments: zones)
    func anInvitationMatchesItsAllDayEvent(zone: String) {
        let calendar = Self.calendar(zone)
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 26))!
        let sent = parseGraphDate("2026-11-26T00:00:00.0000000", timeZone: "UTC")
        #expect(invitationStarts(at: start, isAllDay: true, invitationStart: sent, calendar: calendar))
        #expect(!invitationStarts(at: start, isAllDay: true, invitationStart: sent.addingTimeInterval(86_400),
                                  calendar: calendar))
        #expect(!invitationStarts(at: start, isAllDay: false, invitationStart: sent, calendar: calendar))
    }

    @Test func theSnapshotLeavesOutAllDayEvents() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CalendarStub.self]
        let core = GraphCore(tokenProvider: StubToken(), session: URLSession(configuration: configuration))
        let meetings = try await core.fetchTodayMeetings()
        #expect(meetings.map(\.subject) == ["Standup"])
    }
}

private struct StubToken: GraphTokenProvider {
    func graphAccessToken() async throws -> String { "token" }
}

/// Answers every request with one all-day event and one meeting, sending
/// `isAllDay` only when it is asked for, as Graph does.
private final class CalendarStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let asked = request.url!.absoluteString.contains("isAllDay")
        func event(_ subject: String, _ start: String, _ end: String, allDay: Bool) -> [String: Any] {
            var event: [String: Any] = [
                "subject": subject,
                "organizer": ["emailAddress": ["name": "Ada", "address": "ada@contoso.com"]],
                "start": ["dateTime": start, "timeZone": "UTC"],
                "end": ["dateTime": end, "timeZone": "UTC"]
            ]
            if asked { event["isAllDay"] = allDay }
            return event
        }
        let body: [String: Any] = ["value": [
            event("Holiday", "2026-11-26T00:00:00.0000000", "2026-11-27T00:00:00.0000000", allDay: true),
            event("Standup", "2026-11-26T15:00:00.0000000", "2026-11-26T16:00:00.0000000", allDay: false)
        ]]
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: body))
        client?.urlProtocolDidFinishLoading(self)
    }
}
