import Features
import SwiftUI
import WidgetKit

@main struct CruxLive: WidgetBundle {
    var body: some Widget { WorkoutLiveActivity() }
}

/// The runner on the lock screen and in the Dynamic Island. Views live in Features, where they are tested.
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutAttributes.self) { context in
            LiveActivityView(state: context.state).activityBackgroundTint(Palette.bg)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.state.label.uppercased()).font(.caption.weight(.semibold))
                        .foregroundStyle(context.state.resting ? Palette.rest : Palette.accent)
                }
                DynamicIslandExpandedRegion(.trailing) { LiveTimer(state: context.state).font(.title2.bold()) }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.title).font(.headline).lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: context.state.resting ? "pause.circle.fill" : "mountain.2.fill")
                    .foregroundStyle(context.state.resting ? Palette.rest : Palette.accent)
            } compactTrailing: {
                LiveTimer(state: context.state).frame(maxWidth: 48)
            } minimal: {
                LiveTimer(state: context.state)
            }
        }
    }
}
