import Domain
import SwiftUI

/// Today (design 2): the next session before it starts. One action: Start. The location pill changes where sessions
/// are built for; a missing-equipment question shows above the list, answered in one tap.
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
            if let today = model.today {
                session(today)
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

    @ViewBuilder func session(_ today: TodaySession) -> some View {
        Text(today.isToday ? "Today" : today.date.formatted(.dateTime.weekday(.wide)))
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
        if let item = today.question {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Do you have \(Self.name(item)) at \(today.plan.location)?").foregroundStyle(Palette.text)
                ChoiceRow(options: [(true, "Yes"), (false, "No")], selected: nil, columns: 2, select: answer)
            }
            .padding(Space.m)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(today.plan.rows.enumerated()), id: \.offset) { _, row in
                    TodayRow(row: row)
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

    func use(_ id: Location.ID) {
        Task { await model.use(id) }
    }

    func answer(_ has: Bool) {
        Task { await model.answer(has: has) }
    }

    /// "pull-up-bar" → "a pull up bar".
    static func name(_ item: Equipment) -> String {
        "a " + item.id.replacingOccurrences(of: "-", with: " ")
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

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Circle().fill(row.inRest ? Palette.rest : Palette.accent).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(row.inRest ? "In rest · \(row.name)" : row.name).foregroundStyle(Palette.text)
                Text([row.dose, row.load].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Space.m)
        .frame(minHeight: Target.standard)
        .accessibilityElement(children: .combine)
    }
}
