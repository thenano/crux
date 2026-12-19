import Foundation

extension Calendar {
    /// Whole days between the starts of the two dates' days (DST-safe, unlike seconds / 86,400).
    public func days(from: Date, to: Date) -> Int {
        dateComponents([.day], from: startOfDay(for: from), to: startOfDay(for: to)).day!
    }

    public func adding(days: Int, to date: Date) -> Date {
        self.date(byAdding: .day, value: days, to: date)!
    }
}

extension KeyedDecodingContainer {
    /// A field added after data was saved: missing decodes as `fallback`.
    public func decode<T: Decodable>(_ type: T.Type, forKey key: Key, default fallback: T) throws -> T {
        try decodeIfPresent(type, forKey: key) ?? fallback
    }
}
