// DayRange.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

/// The days, as midnights in `calendar`, that a meeting covers among the
/// `count` days from `today`. A meeting ending at midnight does not cover the
/// day it ends on.
public func daysCovered(from start: Date, to end: Date, today: Date, count: Int,
                        calendar: Calendar = .current) -> [Date] {
    let first = calendar.startOfDay(for: start)
    let last = lastDay(from: start, to: end, calendar: calendar)
    let window = calendar.startOfDay(for: today)
    return (0..<count)
        .compactMap { calendar.date(byAdding: .day, value: $0, to: window) }
        .filter { first <= $0 && $0 <= last }
}

/// An all-day event's days: "Today, all day", "May 26, 2026, all day",
/// "Today \u{2013} May 28, 2026, all day".
public func allDayText(from start: Date, to end: Date, now: Date = Date(),
                       calendar: Calendar = .current, locale: Locale = .current) -> String {
    func name(_ day: Date) -> String {
        let today = calendar.startOfDay(for: now)
        if day == today { return "Today" }
        if day == calendar.date(byAdding: .day, value: 1, to: today) { return "Tomorrow" }
        return day.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale,
                                              calendar: calendar, timeZone: calendar.timeZone))
    }
    let first = calendar.startOfDay(for: start)
    let last = lastDay(from: start, to: end, calendar: calendar)
    return first == last ? "\(name(first)), all day" : "\(name(first)) \u{2013} \(name(last)), all day"
}

private func lastDay(from start: Date, to end: Date, calendar: Calendar) -> Date {
    calendar.startOfDay(for: max(start, end.addingTimeInterval(-1)))
}
