// DayRangeTests.swift
// BlickKitTests
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation
import Testing
@testable import BlickKit

struct DayRangeTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }()

    private func at(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func covered(_ start: Date, _ end: Date) -> [Date] {
        daysCovered(from: start, to: end, today: at(11, 26, 22), count: 7, calendar: calendar)
    }

    @Test func aMeetingCoversTheDayItIsOn() {
        #expect(covered(at(11, 27, 9), at(11, 27, 10)) == [at(11, 27)])
        #expect(covered(at(11, 27, 23), at(11, 28)) == [at(11, 27)])
        #expect(covered(at(11, 27, 9), at(11, 27, 9)) == [at(11, 27)])
    }

    @Test func aLongEventCoversEveryDayFromToday() {
        #expect(covered(at(11, 24), at(11, 28)) == [at(11, 26), at(11, 27)])
        #expect(covered(at(11, 27, 9), at(11, 28, 17)) == [at(11, 27), at(11, 28)])
    }

    @Test func daysOutsideTheWindowAreLeftOut() {
        #expect(covered(at(12, 2), at(12, 5)) == [at(12, 2)])
        #expect(covered(at(11, 24), at(11, 26)).isEmpty)
        #expect(covered(at(12, 3), at(12, 4)).isEmpty)
    }

    @Test func allDayTextNamesTheDays() {
        func text(_ from: Int, _ to: Int) -> String {
            allDayText(from: at(11, from), to: at(11, to), now: at(11, 26, 8),
                       calendar: calendar, locale: Locale(identifier: "en_US"))
        }
        #expect(text(26, 27) == "Today, all day")
        #expect(text(27, 28) == "Tomorrow, all day")
        #expect(text(28, 29) == "Nov 28, 2026, all day")
        #expect(text(26, 29) == "Today \u{2013} Nov 28, 2026, all day")
    }
}
