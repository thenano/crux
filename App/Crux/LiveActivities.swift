import ActivityKit
import Features

/// Starts, updates and ends the workout's Live Activity (System adapter). Keeps only the id: `Activity` isn't
/// Sendable, so each change looks it up off the main actor.
@MainActor final class LiveActivities: LivePresenter {
    private var id: String?

    func show(_ state: LiveState?) {
        guard let state else {
            if let id { Task.detached { await Self.find(id)?.end(nil, dismissalPolicy: .immediate) } }
            id = nil
            return
        }
        let content = ActivityContent(state: state, staleDate: nil)
        if let id {
            Task.detached { await Self.find(id)?.update(content) }
        } else {
            id = (try? Activity.request(attributes: WorkoutAttributes(), content: content))?.id
        }
    }

    nonisolated private static func find(_ id: String) -> Activity<WorkoutAttributes>? {
        Activity<WorkoutAttributes>.activities.first { $0.id == id }
    }
}
