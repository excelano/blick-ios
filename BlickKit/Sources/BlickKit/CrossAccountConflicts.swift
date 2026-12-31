// CrossAccountConflicts.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

public struct ConflictCandidate: Hashable, Sendable {
    public let account: String
    public let id: String
    public let iCalUId: String?
    public let start: Date
    public let end: Date
    public let isDeclined: Bool
    public let isAllDay: Bool

    public init(account: String, id: String, iCalUId: String?, start: Date, end: Date, isDeclined: Bool,
                isAllDay: Bool = false) {
        self.account = account
        self.id = id
        self.iCalUId = iCalUId
        self.start = start
        self.end = end
        self.isDeclined = isDeclined
        self.isAllDay = isAllDay
    }

    fileprivate func isSameMeeting(as other: ConflictCandidate) -> Bool {
        if account == other.account && id == other.id { return true }
        if let iCalUId, iCalUId == other.iCalUId { return true }
        return false
    }

    fileprivate func conflicts(with other: ConflictCandidate) -> Bool {
        !isDeclined && !other.isDeclined
            && !isAllDay && !other.isAllDay
            && start < other.end && other.start < end
            && !isSameMeeting(as: other)
    }
}

public enum CrossAccountConflicts {
    /// The meetings that overlap at least one other meeting, across all accounts.
    /// A meeting invited to several accounts appears once per account and does not
    /// conflict with its own copies.
    public static func conflicting(_ meetings: [ConflictCandidate]) -> Set<ConflictCandidate> {
        var result = Set<ConflictCandidate>()
        for (index, meeting) in meetings.enumerated() {
            for other in meetings[(index + 1)...] where meeting.conflicts(with: other) {
                result.insert(meeting)
                result.insert(other)
            }
        }
        return result
    }
}
