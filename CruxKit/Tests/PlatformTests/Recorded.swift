import Domain
import Foundation

final class Recorded: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [AIUsage] = []

    var all: [AIUsage] { lock.withLock { items } }

    func add(_ usage: AIUsage) {
        lock.withLock { items.append(usage) }
    }
}
