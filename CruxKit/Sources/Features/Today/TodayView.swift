import Domain
import SwiftUI

/// Today (design 2): today's session before it starts. One action: Start. The location pill changes where sessions
/// are built for. With nothing planned today it says rest (or done), names the next session and offers it anyway.
public struct TodayView: View {
    let model: TodayModel
    let start: (TodaySession) -> Void
    let research: (Goal) -> Void

    public init(model: TodayModel, start: @escaping (TodaySession) -> Void, research: @escaping (Goal) -> Void) {
        self.model = model
        self.start = start
        self.research = research
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if let today = model.today, today.isToday {
                session(today)
            } else if let next = model.today {
                rest(next)
            } else {
                Text("Nothing planned").font(.title.bold()).foregroundStyle(Palette.text)
                Text(Self.empty(model.needsResearch)).foregroundStyle(Palette.muted)
                researchRows
                Spacer()
            }
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.bg)
        .task(model.refresh)
    }

    @ViewBuilder func rest(_ next: TodaySession) -> some View {
        Text("Today").font(.caption.weight(.semibold)).tracking(1.2).textCase(.uppercase)
            .foregroundStyle(Palette.accent)
        Text(model.trainedToday ? "Done for today" : "Rest day").font(.title.bold()).foregroundStyle(Palette.text)
        Text(Self.next(next)).foregroundStyle(Palette.muted)
        researchRows
        Spacer()
        if next.canStart {
            Button(action: anyway(next)) {
                Text("Train anyway").font(.headline).frame(maxWidth: .infinity, minHeight: Target.standard)
            }
            .foregroundStyle(Palette.accent)
            .overlay(RoundedRectangle(cornerRadius: Radius.m).stroke(Palette.accent.opacity(0.5)))
        }
    }

    /// "Next: Wednesday · Finger strength, 60 min".
    static func next(_ session: TodaySession) -> String {
        "Next: \(session.date.formatted(.dateTime.weekday(.wide))) · \(session.plan.title), \(session.plan.minutes) min"
    }

    func anyway(_ next: TodaySession) -> () -> Void {
        {
            model.trainAnyway()
            start(next)
        }
    }

    @ViewBuilder func session(_ today: TodaySession) -> some View {
        Text("Today")
            .font(.caption.weight(.semibold)).tracking(1.2).textCase(.uppercase).foregroundStyle(Palette.accent)
        Text(today.plan.title).font(.title.bold()).foregroundStyle(Palette.text)
        HStack(spacing: Space.s) {
            Pill(text: "\(today.plan.minutes) min", tint: Palette.accent)
            Button(action: model.togglePlaces) {
                Pill(text: today.plan.location, tint: model.choosingPlace ? Palette.accent : Palette.muted)
            }
            .frame(minHeight: Target.standard)
        }
        if model.choosingPlace {
            ChoiceRow(
                options: model.setup.profile.locations.map { ($0.id, $0.name) }, selected: model.setup.location?.id,
                columns: 2, select: use)
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(today.plan.rows.enumerated()), id: \.offset) { _, row in
                    TodayRow(row: row, played: model.videoOpened, change: change)
                }
            }
            .padding(.horizontal, Space.l)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
        }
        researchRows
        Button(action: begin(today)) {
            Text("Start").font(.headline).frame(maxWidth: .infinity, minHeight: Target.workout)
        }
        .foregroundStyle(Palette.bg)
        .background(today.canStart ? Palette.accent : Palette.ghost, in: RoundedRectangle(cornerRadius: Radius.m))
        .disabled(!today.canStart)
    }

    /// Typed goals no seed fits, each one tap from its research.
    var researchRows: some View {
        ForEach(model.needsResearch) { goal in
            Button(action: pick(goal)) {
                HStack(spacing: Space.m) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Palette.accent)
                    Text("Research \(goal.text)").foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(Palette.muted)
                }
                .padding(.horizontal, Space.l)
                .frame(minHeight: Target.standard)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
            }
        }
    }

    func pick(_ goal: Goal) -> () -> Void {
        { research(goal) }
    }

    func begin(_ today: TodaySession) -> () -> Void {
        { start(today) }
    }

    func change(_ change: TodayPlan.Change) {
        Task { await model.change(change) }
    }

    func use(_ id: Location.ID) {
        Task { await model.use(id) }
    }

    static func empty(_ research: [Goal]) -> String {
        research.isEmpty
            ? "Your plan has no more sessions."
            : "Research your goal to add it to the plan."
    }
}

struct Pill: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(tint)
            .padding(.horizontal, Space.m).padding(.vertical, Space.xs)
            .overlay(Capsule().stroke(tint.opacity(0.5)))
    }
}

struct TodayRow: View {
    let row: TodayPlan.Row
    let played: () -> Void
    let change: (TodayPlan.Change) -> Void
    @State var playing = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Circle().fill(row.inRest ? Palette.rest : Palette.accent).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(row.inRest ? "In rest · \(row.name)" : row.name).foregroundStyle(Palette.text)
                Text([row.dose, row.load].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.muted)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if row.swap != nil {
                Button("Swap \(row.name)", systemImage: "arrow.triangle.2.circlepath", action: exchange)
                    .labelStyle(.iconOnly).foregroundStyle(Palette.muted)
                    .frame(minWidth: Target.standard, minHeight: Target.standard)
            }
            if row.video != nil {
                Button("Watch \(row.name) demo", systemImage: "play.circle", action: play).labelStyle(.iconOnly)
                    .foregroundStyle(Palette.accent).frame(minWidth: Target.standard, minHeight: Target.standard)
            }
        }
        .padding(.vertical, Space.m)
        .frame(minHeight: Target.standard)
        .sheet(isPresented: $playing, content: player)
        .contextMenu(menuItems: menu)
    }

    func play() {
        playing = true
        played()
    }

    /// Swaps to the slot's next alternative, for the rest of the plan.
    func exchange() {
        if let s = row.swap { change(.swap(s)) }
    }

    /// Takes the slot out of the plan; the Plan tab can restore it.
    func remove() {
        if let slot = row.slot { change(.remove(slot: slot)) }
    }

    func lack(_ item: Equipment) -> () -> Void {
        { change(.lacks(item)) }
    }

    @ViewBuilder func menu() -> some View {
        ForEach(row.needs, id: \.self) { item in
            Button("No \(Equipment.label(item).lowercased()) here", systemImage: "xmark.circle", action: lack(item))
        }
        if row.slot != nil {
            Button("Remove from plan", systemImage: "minus.circle", role: .destructive, action: remove)
        }
    }

    func player() -> VideoSheet { VideoSheet(url: row.video) }
}
