import Foundation

extension Calendar {
    /// Whole days between the starts of the two dates' days (DST-safe, unlike seconds / 86,400).
    public func days(from: Date, to: Date) -> Int {
        dateComponents([.day], from: startOfDay(for: from), to: startOfDay(for: to)).day!
    }

    public func adding(days: Int, to date: Date) -> Date {
        self.date(byAdding: .day, value: days, to: date)!
    }

    /// The wall-clock time `minutes` after midnight on `day`'s day.
    public func date(minutes: Int, on day: Date) -> Date {
        date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: startOfDay(for: day))!
    }

    /// Wall-clock minutes after midnight.
    public func minutes(of date: Date) -> Int {
        let parts = dateComponents([.hour, .minute], from: date)
        return parts.hour! * 60 + parts.minute!
    }
}

extension KeyedDecodingContainer {
    /// A field added after data was saved: missing decodes as `fallback`.
    public func decode<T: Decodable>(_ type: T.Type, forKey key: Key, default fallback: T) throws -> T {
        try decodeIfPresent(type, forKey: key) ?? fallback
    }
}

extension String {
    /// Lower-cased words of letters and digits, apostrophes dropped. `stemmed` also drops a plural "s" from words
    /// over three letters.
    public func words(stemmed: Bool = false) -> Set<String> {
        let plain = lowercased().replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
        return Set(
            plain.split { !$0.isLetter && !$0.isNumber }.map { word in
                stemmed && word.count > 3 && word.hasSuffix("s") ? String(word.dropLast()) : String(word)
            })
    }

    /// Outermost `{…}`, so code fences or chatter around a reply are ignored; nil without one.
    public var outermostJSONObject: Substring? {
        guard let start = firstIndex(of: "{"), let end = lastIndex(of: "}"), start < end else { return nil }
        return self[start...end]
    }
}

extension Set {
    /// Jaccard similarity: shared over combined; 0 when both are empty.
    public func jaccard(_ other: Set) -> Double {
        let all = union(other)
        return all.isEmpty ? 0 : Double(intersection(other).count) / Double(all.count)
    }

    /// Inserts `element`, or removes it if present.
    public mutating func toggle(_ element: Element) {
        if remove(element) == nil { insert(element) }
    }
}

extension Sequence where Element: Equatable {
    /// Each element once, in first-seen order.
    public func uniqued() -> [Element] {
        reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}
