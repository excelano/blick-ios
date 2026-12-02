// MergeOrder.swift
// BlickKit
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

public enum MergeOrder {
    public static func newestFirst<T>(_ lists: [[T]], date: (T) -> Date) -> [T] {
        merged(lists, date: date) { $0 > $1 }
    }

    public static func earliestFirst<T>(_ lists: [[T]], date: (T) -> Date) -> [T] {
        merged(lists, date: date) { $0 < $1 }
    }

    private static func merged<T>(_ lists: [[T]], date: (T) -> Date, precedes: (Date, Date) -> Bool) -> [T] {
        let dated = lists.joined().enumerated().map { (offset: $0.offset, date: date($0.element), item: $0.element) }
        return dated.sorted {
            $0.date == $1.date ? $0.offset < $1.offset : precedes($0.date, $1.date)
        }.map(\.item)
    }
}
