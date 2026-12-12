import Domain
import SwiftUI

/// The day's place as a pill; its menu moves this session, every such weekday, or the main place (for travel).
struct PlaceMenu: View {
    let plan: TodayPlan
    let day: Weekday
    let places: [Location]
    let change: (TodayPlan.Change) -> Void

    var body: some View {
        Menu(content: items) {
            Label(plan.location, systemImage: PlanView.icon(plan.location)).font(.footnote.weight(.semibold))
                .foregroundStyle(plan.outside ? Palette.rehab : Palette.muted)
                .padding(.horizontal, Space.m).padding(.vertical, Space.xs)
                .overlay(Capsule().stroke(Palette.line))
                .frame(minHeight: Target.standard)
        }
        .accessibilityLabel("Place: \(plan.location)")
    }

    @ViewBuilder func items() -> some View {
        let name = DayMark.long(day)
        Section("This \(name) only") {
            ForEach(places) { Button($0.name, systemImage: PlanView.icon($0.name), action: once($0.id)) }
        }
        Section("Every \(name)") {
            ForEach(places) { Button($0.name, systemImage: PlanView.icon($0.name), action: every($0.id)) }
            Button("Main place", systemImage: "arrow.uturn.backward", action: every(nil))
        }
        Section("Main place, every day") {
            ForEach(places) { Button($0.name, systemImage: PlanView.icon($0.name), action: main($0.id)) }
        }
    }

    func once(_ place: Location.ID) -> () -> Void {
        { if let session = plan.session { change(.placeOnce(session, place)) } }
    }

    func every(_ place: Location.ID?) -> () -> Void {
        { change(.placeEvery(day, place)) }
    }

    func main(_ place: Location.ID) -> () -> Void {
        { change(.placeMain(place)) }
    }
}
