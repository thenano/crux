import Domain
import SwiftUI

/// An exercise the planner couldn't fit this week, the goal it's for, and why.
public struct Skipped: Hashable, Sendable {
    public let goal: String
    public let name: String
    public let reason: String
    /// One item that would let it run, and the place that lacks it.
    public let need: Need?

    public struct Need: Hashable, Sendable {
        public let equipment: Equipment
        public let place: Location.ID
    }

    public init(goal: String, name: String, reason: String, need: Need? = nil) {
        self.goal = goal
        self.name = name
        self.reason = reason
        self.need = need
    }
}

/// Plan tab: every block as a tile, any week stepped with ‹ ›, each day a short focus and its minutes. A day opens
/// as a sheet with its two parts. Edit plan reopens the setup.
public struct PlanView: View {
    let week: PlanWeek?
    let openDay: Weekday?
    let dayPlan: TodayPlan?
    let open: (Weekday) -> Void
    let close: () -> Void
    let step: (Int) -> Void
    let showStage: (Int) -> Void
    let played: () -> Void
    let change: (TodayPlan.Change) -> Void
    let removed: [(slot: Exercise.ID, name: String)]
    let skipped: [Skipped]
    /// The user has what a skipped exercise needs.
    let have: (Skipped) -> Void
    let places: [Location]
    let feedback: () -> Void
    let edit: () -> Void
    /// Opens the calendar screen; none hides its button.
    let calendar: (() -> Void)?
    /// Why some work is held back (finger gate).
    let note: String?

    public init(
        week: PlanWeek?, openDay: Weekday? = nil, dayPlan: TodayPlan? = nil, open: @escaping (Weekday) -> Void,
        close: @escaping () -> Void, step: @escaping (Int) -> Void, showStage: @escaping (Int) -> Void,
        played: @escaping () -> Void, change: @escaping (TodayPlan.Change) -> Void,
        removed: [(slot: Exercise.ID, name: String)] = [], skipped: [Skipped] = [],
        have: @escaping (Skipped) -> Void = { _ in }, places: [Location] = [],
        feedback: @escaping () -> Void,
        edit: @escaping () -> Void, calendar: (() -> Void)? = nil, note: String? = nil
    ) {
        self.calendar = calendar
        self.note = note
        self.places = places
        self.feedback = feedback
        self.week = week
        self.openDay = openDay
        self.dayPlan = dayPlan
        self.open = open
        self.close = close
        self.step = step
        self.showStage = showStage
        self.played = played
        self.change = change
        self.removed = removed
        self.skipped = skipped
        self.have = have
        self.edit = edit
    }

    /// The Plan tab for `model`'s plan; `feedback` and `edit` open their own screens.
    public init(
        model: TodayModel, feedback: @escaping () -> Void, edit: @escaping () -> Void,
        calendar: @escaping () -> Void
    ) {
        self.init(
            week: model.week, openDay: model.openDay, dayPlan: model.dayPlan, open: { model.open($0) },
            close: model.closeDay, step: { model.step($0) }, showStage: { model.show(stage: $0) },
            played: model.videoOpened, change: { change in Task { await model.change(change) } },
            removed: model.removed, skipped: model.skipped, have: { item in Task { await model.have(item) } },
            places: model.setup.profile.locations,
            feedback: feedback, edit: edit, calendar: calendar, note: model.fingerNote)
    }

    public var body: some View {
        ScrollView {
            content.padding(Space.xl).frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: edit) { Label("Edit plan", systemImage: "slider.horizontal.3") }
                .buttonStyle(.secondary)
                .padding(Space.xl)
                .background(Palette.bg)
        }
        .background(Palette.bg)
        .sheet(isPresented: Binding(get: isOpen, set: dismiss), content: sheet)
    }

    @ViewBuilder var content: some View {
        if let week {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Plan").font(.largeTitle.bold()).foregroundStyle(Palette.text)
                    Spacer()
                    if let calendar {
                        Button(action: calendar) {
                            Image(systemName: "calendar.badge.plus").font(.title3).target()
                        }
                        .foregroundStyle(Palette.text)
                        .accessibilityLabel("Calendar")
                    }
                    Pill(text: "\(week.total) wks", tint: Palette.muted)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s) {
                        ForEach(Array(week.stages.enumerated()), id: \.offset) { k, stage in
                            Button(action: select(stage: k)) { Self.tile(stage) }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollPosition(id: .constant(Self.shown(week)))
                header(week)
                if let note {
                    Label(note, systemImage: "hand.raised").font(.subheadline).foregroundStyle(Palette.muted)
                }
                VStack(spacing: 0) {
                    ForEach(week.days, id: \.weekday) { day in
                        if day.focus != nil {
                            Button(action: select(day.weekday)) { Self.row(day) }
                        } else {
                            Self.row(day)
                        }
                    }
                }
                .padding(.horizontal, Space.l)
                .surface()
                Button(action: feedback) {
                    HStack(spacing: Space.m) {
                        Image(systemName: "text.bubble").foregroundStyle(Palette.cycle)
                        Text("Tell Crux what's off…").foregroundStyle(Palette.muted)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Space.l)
                    .frame(minHeight: Target.standard)
                    .overlay(RoundedRectangle(cornerRadius: Radius.m).stroke(Palette.line))
                }
                skippedRows
                removedRows
            }
        } else {
            VStack(alignment: .leading, spacing: Space.l) {
                Text("No plan").font(.title.bold()).foregroundStyle(Palette.text)
                Text("Nothing is planned. Edit the plan to add a goal or research one.").foregroundStyle(Palette.muted)
            }
        }
    }

    func header(_ week: PlanWeek) -> some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(Self.split(week.block).theme).font(.subheadline.weight(.semibold))
                    .foregroundStyle(week.deload ? Palette.rest : Palette.accent)
                Text("Week \(week.index + 1) of \(week.total)").font(.title3.bold()).foregroundStyle(Palette.text)
            }
            Spacer()
            Button("Previous week", systemImage: "chevron.left", action: back).disabled(week.index == 0)
                .target()
            Button("Next week", systemImage: "chevron.right", action: on).disabled(week.index + 1 == week.total)
                .target()
        }
        .labelStyle(.iconOnly).foregroundStyle(Palette.text)
    }

    @ViewBuilder var skippedRows: some View {
        if !skipped.isEmpty {
            Eyebrow(text: "Didn't fit this week", tint: Palette.muted)
            ForEach(Self.byGoal(skipped), id: \.goal) { group in
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(group.goal).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.muted)
                    ForEach(group.items, id: \.self) { item in
                        HStack(spacing: Space.s) {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text(item.name).foregroundStyle(Palette.text)
                                Text(item.reason).font(.footnote).foregroundStyle(Palette.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                            if item.need != nil {
                                Button("I have one", action: has(item)).foregroundStyle(Palette.accent).target()
                                    .accessibilityLabel("I have one: \(item.reason)")
                            }
                        }
                    }
                }
            }
        }
    }

    func has(_ item: Skipped) -> () -> Void { { have(item) } }

    /// Skipped work by goal, in the order goals first appear.
    static func byGoal(_ skipped: [Skipped]) -> [(goal: String, items: [Skipped])] {
        skipped.map(\.goal).uniqued().map { goal in
            (goal, skipped.filter { $0.goal == goal })
        }
    }

    @ViewBuilder var removedRows: some View {
        if !removed.isEmpty {
            Eyebrow(text: "Removed", tint: Palette.muted)
            ForEach(removed, id: \.slot) { item in
                HStack {
                    Text(item.name).foregroundStyle(Palette.muted)
                    Spacer(minLength: 0)
                    Button("Restore \(item.name)", systemImage: "arrow.uturn.backward", action: restore(item.slot))
                        .labelStyle(.iconOnly).foregroundStyle(Palette.accent)
                        .target()
                }
            }
        }
    }

    /// "wk 1–3".
    static func weeks(_ stage: PlanWeek.Stage) -> String {
        let last = stage.first + stage.weeks
        return stage.weeks == 1 ? "wk \(last)" : "wk \(stage.first + 1)–\(last)"
    }

    /// A block: the current one outlined in lime, recovery in blue, the one on screen filled.
    static func tile(_ stage: PlanWeek.Stage) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(split(stage.name).label).font(.subheadline.weight(.semibold)).lineLimit(1)
                .foregroundStyle(stage.deload ? Palette.rest : stage.current ? Palette.accent : Palette.text)
            Text(weeks(stage))
                .font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, Space.m).padding(.vertical, Space.s)
        .frame(minWidth: 72, minHeight: Target.standard, alignment: .leading)
        .background(stage.shown ? Palette.surface2 : Palette.surface, in: RoundedRectangle(cornerRadius: Radius.s))
        .overlay(RoundedRectangle(cornerRadius: Radius.s).stroke(border(stage), lineWidth: 1.5))
        .accessibilityElement(children: .combine)
        .accessibilityValue(stage.current ? "Current" : "")
        .accessibilityAddTraits(stage.shown ? .isSelected : [])
    }

    /// The tile of the week on screen is outlined, in accent when it's also this week's.
    static func border(_ stage: PlanWeek.Stage) -> Color {
        stage.shown ? (stage.current ? Palette.accent : Palette.text) : .clear
    }

    static func shown(_ week: PlanWeek) -> Int? { week.stages.firstIndex(where: \.shown) }

    /// "Tue  Limit bouldering + max hangs, mobility  105m ›"; rest days ghosted.
    static func row(_ day: PlanWeek.Day) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(day.weekday.short).font(.subheadline.weight(.semibold))
                .foregroundStyle(day.today ? Palette.accent : Palette.muted).frame(width: 40, alignment: .leading)
            if let focus = day.focus {
                Text(
                    "\(Text(focus).foregroundStyle(day.done ? Palette.muted : Palette.text))\(Text(Self.extra(day)).foregroundStyle(Palette.muted))"
                )
                .lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: Space.s)
                if day.done {
                    Image(systemName: "checkmark").foregroundStyle(Palette.accent).accessibilityLabel("Done")
                }
                VStack(alignment: .trailing, spacing: Space.xs) {
                    Text(day.outside ? "open" : "\(day.minutes)m").font(.subheadline.monospacedDigit())
                        .foregroundStyle(Palette.muted)
                    Label(day.place, systemImage: Self.icon(day.place)).font(.caption2.weight(.semibold))
                        .foregroundStyle(day.outside ? Palette.rehab : Palette.muted)
                }
            } else {
                Text("Rest").foregroundStyle(Palette.ghost)
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, Space.m)
        .frame(minHeight: Target.standard)
        .accessibilityElement(children: .combine)
    }

    /// "Block 1: Max finger strength" → tile "Block 1", header "Max finger strength"; other names are both.
    static func split(_ name: String) -> (label: String, theme: String) {
        guard let colon = name.firstIndex(of: ":") else { return (name, name) }
        return (String(name[..<colon]), name[name.index(after: colon)...].trimmingCharacters(in: .whitespaces))
    }

    /// SF Symbol for a place.
    static func icon(_ place: String) -> String {
        switch place {
        case Location.gym: "dumbbell"
        case Location.homeBoard: "house"
        case Location.travelKit: "suitcase"
        case Location.crag: "mountain.2"
        default: "mappin"
        }
    }

    static func extra(_ day: PlanWeek.Day) -> String {
        day.extra.isEmpty ? "" : " + " + day.extra
    }

    /// The opened day: date and block, its focus and minutes, then its parts. Swipe down to close.
    func sheet() -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let week, let day = week.days.first(where: { $0.weekday == openDay }) {
                Eyebrow(
                    text: day.date.formatted(.dateTime.weekday(.abbreviated).day().month()) + " · "
                        + Self.split(week.block).label, tint: Palette.muted)
                HStack(alignment: .firstTextBaseline) {
                    Text(day.focus ?? "").font(.title.bold()).foregroundStyle(Palette.text)
                    Spacer()
                    Pill(text: day.outside ? "open" : "\(day.minutes)m", tint: Palette.accent)
                }
                if let dayPlan, !dayPlan.done {
                    PlaceMenu(plan: dayPlan, day: day.weekday, places: places, change: change)
                }
            }
            if let dayPlan, !dayPlan.rows.isEmpty {
                FitNote(plan: dayPlan, change: change)
                PartsList(plan: dayPlan, played: played, change: change)
            } else {
                Text("Nothing here can be done with the equipment ticked for this place.")
                    .foregroundStyle(Palette.muted)
                Spacer()
            }
        }
        .padding(.horizontal, Space.l).padding(.top, Space.xl)
        .background(Palette.bg)
        .presentationDragIndicator(.visible)
    }

    func isOpen() -> Bool { openDay != nil }

    func dismiss(_ shown: Bool) {
        if !shown { close() }
    }

    func back() { step(-1) }

    func on() { step(1) }

    func select(_ day: Weekday) -> () -> Void {
        { open(day) }
    }

    func select(stage: Int) -> () -> Void {
        { showStage(stage) }
    }

    func restore(_ slot: Exercise.ID) -> () -> Void {
        { change(.restore(slot: slot)) }
    }
}
