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
                    Text(context.state.label.lowercased()).font(.crux(.caption, .demi))
                        .foregroundStyle(context.state.resting ? Palette.rest : Palette.accent)
                }
                DynamicIslandExpandedRegion(.trailing) { LiveTimer(state: context.state).font(.crux(.title2, .demi)) }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.title).font(.crux(.headline, .demi)).lineLimit(1)
                }
            } compactLeading: {
                Image.climber.resizable().scaledToFit().frame(height: 22)
                    .foregroundStyle(context.state.resting ? Palette.rest : Palette.accent)
            } compactTrailing: {
                LiveTimer(state: context.state).font(.crux(.subheadline, .demi)).frame(maxWidth: 48)
            } minimal: {
                LiveTimer(state: context.state).font(.crux(.caption, .demi))
            }
        }
    }
}
