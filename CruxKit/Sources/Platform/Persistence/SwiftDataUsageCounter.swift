import Domain
import Foundation
import SwiftData

/// One counter per event name. Defaults on every attribute, nothing unique, for CloudKit.
@Model
final class StoredUsageCount {
    var event = ""
    var count = 0

    init(event: String, count: Int) {
        self.event = event
        self.count = count
    }
}

@ModelActor
public actor SwiftDataUsageCounter: UsageCounter {
    /// Counting never fails a control: a failed save is dropped.
    public func record(_ event: UsageEvent) {
        let name = event.rawValue
        let match = FetchDescriptor<StoredUsageCount>(predicate: #Predicate { $0.event == name })
        if let stored = try? modelContext.fetch(match).first {
            stored.count += 1
        } else {
            modelContext.insert(StoredUsageCount(event: name, count: 1))
        }
        try? modelContext.save()
    }

    /// Rows for events since removed are ignored.
    public func counts() -> [UsageEvent: Int] {
        var counts: [UsageEvent: Int] = [:]
        try? modelContext.fetch(FetchDescriptor<StoredUsageCount>()).forEach { row in
            UsageEvent(rawValue: row.event).map { counts[$0] = row.count }
        }
        return counts
    }

    public func deleteAll() {
        try? modelContext.delete(model: StoredUsageCount.self)
        try? modelContext.save()
    }
}
