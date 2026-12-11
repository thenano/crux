import SwiftUI

/// The lock screen and Dynamic Island copy of the runner. A running timer is a date range the system counts down
/// itself, so the app only updates it when the phase changes.
public struct LiveState: Codable, Hashable, Sendable {
    public var title: String
    public var label: String
    /// Shown when no timer runs: reps, or a paused countdown.
    public var big: String
    public var detail: String
    public var from: Date
    public var ends: Date?
    public var resting: Bool
}

/// Shows the runner outside the app (Adapter: ActivityKit in the app, a recorder in tests). nil ends it.
@MainActor public protocol LivePresenter {
    func show(_ state: LiveState?)
}

/// The countdown, or the static number when nothing runs.
public struct LiveTimer: View {
    let state: LiveState

    public init(state: LiveState) { self.state = state }

    public var body: some View {
        Group {
            if let ends = state.ends, ends > state.from {
                Text(timerInterval: state.from...ends, countsDown: true)
            } else {
                Text(state.big)
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .foregroundStyle(state.resting ? Palette.rest : Palette.accent)
    }
}

/// Lock screen banner.
public struct LiveActivityView: View {
    let state: LiveState

    public init(state: LiveState) { self.state = state }

    public var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(state.label.uppercased()).font(.caption.weight(.semibold)).tracking(1.2)
                    .foregroundStyle(state.resting ? Palette.rest : Palette.accent)
                Text(state.title).font(.headline).foregroundStyle(Palette.text).lineLimit(1)
                Text(state.detail).font(.subheadline).foregroundStyle(Palette.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            LiveTimer(state: state).font(.system(size: 40, weight: .bold, design: .rounded))
        }
        .padding(Space.m)
        .background(Palette.bg)
    }
}

#if os(iOS)
    import ActivityKit

    /// Shared by the app (starts and updates it) and the widget extension (draws it).
    public struct WorkoutAttributes: ActivityAttributes {
        public typealias ContentState = LiveState
        public init() {}
    }
#endif
