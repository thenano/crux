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
    let opened: (UsageEvent) -> Void
    let change: (TodayPlan.Change) -> Void
    let removed: [(slot: Exercise.ID, name: String)]
    /// Removed or swapped on some days only.
    let dayRemoved: [(edit: DayEdit, name: String)]
    let skipped: [SkippedGoal]
    /// The user has what a skipped exercise needs.
    let have: (Skipped) -> Void
    /// A goal card opened or closed.
    let toggled: () -> Void
    /// Goals whose cards are open.
    @State private var expanded: Set<String> = []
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
        opened: @escaping (UsageEvent) -> Void, change: @escaping (TodayPlan.Change) -> Void,
        removed: [(slot: Exercise.ID, name: String)] = [], dayRemoved: [(edit: DayEdit, name: String)] = [],
        skipped: [SkippedGoal] = [],
        have: @escaping (Skipped) -> Void = { _ in }, toggled: @escaping () -> Void = {}, places: [Location] = [],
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
        self.opened = opened
        self.change = change
        self.removed = removed
        self.dayRemoved = dayRemoved
        self.skipped = skipped
        self.have = have
        self.toggled = toggled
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
            opened: model.opened, change: { change in Task { await model.change(change) } },
            removed: model.removed, dayRemoved: model.dayRemoved, skipped: model.skippedGoals,
            have: { item in Task { await model.have(item) } },
            toggled: model.skippedToggled, places: model.setup.profile.locations,
            feedback: feedback, edit: edit, calendar: calendar, note: model.fingerNote)
    }

    public var body: some View {
        ScrollView {
            content.padding(Space.xl).frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .bottomBar {
            Button(action: edit) { Label("Edit plan", systemImage: "slider.horizontal.3") }.buttonStyle(.secondary)
        }
        .background(Palette.bg)
        .sheet(isPresented: Binding(get: isOpen, set: dismiss), content: sheet)
    }

    @ViewBuilder var content: some View {
        if let week {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Plan").screenTitle()
                    Spacer()
                    if let calendar {
                        iconButton("Calendar", "calendar.badge.plus", run: calendar)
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
                    Label(note, systemImage: "hand.raised").font(.crux(.subheadline)).foregroundStyle(Palette.muted)
                }
                VStack(spacing: 0) {
                    ForEach(week.days, id: \.weekday) { day in
                        if day.focus != nil {
                            Button(action: select(day.weekday)) { DayRow(day: day) }
                        } else {
                            DayRow(day: day)
                        }
                    }
                }
                .padding(.horizontal, Space.l)
                .surface()
                Button(action: feedback) {
                    HStack(spacing: Space.m) {
                        Image(systemName: "text.bubble").foregroundStyle(Palette.accent)
                        Text("Tell Crux what's off…").foregroundStyle(Palette.muted)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Space.l)
                    .frame(minHeight: Target.action)
                    .overlay(RoundedRectangle(cornerRadius: Radius.m).strokeBorder(Palette.line))
                    .contentShape(Rectangle())
                }
                skippedRows
                removedRows
            }
        } else {
            VStack(alignment: .leading, spacing: Space.l) {
                Text("No plan").screenTitle()
                Text("Nothing is planned. Edit the plan to add a goal or research one.").foregroundStyle(Palette.muted)
            }
        }
    }

    func header(_ week: PlanWeek) -> some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(Self.split(week.block).theme).font(.crux(.subheadline, .demi)).textCase(.lowercase)
                    .foregroundStyle(week.deload ? Palette.rest : Palette.accent)
                Text("Week \(week.index + 1) of \(week.total)").font(.crux(.title3, .demi)).textCase(.lowercase)
            }
            Spacer()
            iconButton("Previous week", "chevron.left", run: back).disabled(week.index == 0)
            iconButton("Next week", "chevron.right", run: on).disabled(week.index + 1 == week.total)
        }
    }

    @ViewBuilder var skippedRows: some View {
        if !skipped.isEmpty {
            Eyebrow(text: "Didn't fit this week", tint: Palette.muted)
            ForEach(skipped, id: \.goal) { goal in
                SkippedCard(goal: goal, expanded: expanded.contains(goal.goal), toggle: toggle(goal.goal), have: have)
            }
        }
    }

    func toggle(_ goal: String) -> () -> Void {
        {
            withAnimation(.snappy) { expanded.formSymmetricDifference([goal]) }
            toggled()
        }
    }

    @ViewBuilder var removedRows: some View {
        if !removed.isEmpty || !dayRemoved.isEmpty {
            Eyebrow(text: "Removed", tint: Palette.muted)
            ForEach(removed, id: \.slot) { item in
                restoreRow(item.name, action: restore(item.slot))
            }
            ForEach(dayRemoved, id: \.edit) { item in
                restoreRow(item.name, action: restore(item.edit))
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
            Text(split(stage.name).label).font(.crux(.subheadline, .demi)).textCase(.lowercase).lineLimit(1)
                .foregroundStyle(stage.deload ? Palette.rest : stage.current ? Palette.accent : Palette.text)
            Text(weeks(stage))
                .font(.crux(.caption)).foregroundStyle(Palette.muted)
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

    /// "Block 1: Max finger strength" or "Phase 1 - Calm" → a short tile and its theme in the header; other names are both.
    static func split(_ name: String) -> (label: String, theme: String) {
        guard let gap = [": ", " - ", " – "].compactMap({ name.firstRange(of: $0) }).first else { return (name, name) }
        return (String(name[..<gap.lowerBound]), String(name[gap.upperBound...]))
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
        List {
            day.listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: Space.s, leading: 0, bottom: Space.s, trailing: 0))
        }
        .crux()
        .background(Palette.bg)
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder var day: some View {
        if let week, let day = week.days.first(where: { $0.weekday == openDay }) {
            VStack(alignment: .leading, spacing: Space.s) {
                Eyebrow(
                    text: day.date.formatted(.dateTime.weekday(.abbreviated).day().month()) + " · "
                        + Self.split(week.block).label, tint: Palette.muted)
                Text((day.done ? nil : dayPlan?.title) ?? day.focus ?? "").screenTitle()
                HStack(spacing: Space.s) {
                    Pill(text: day.outside ? "open" : "\(day.minutes) min", tint: Palette.accent)
                    if let dayPlan, !dayPlan.done {
                        PlaceMenu(plan: dayPlan, day: day.weekday, places: places, change: change)
                    }
                }
            }
        }
        if let dayPlan, !dayPlan.rows.isEmpty {
            FitNote(plan: dayPlan, change: change)
            PartSections(plan: dayPlan, opened: opened, change: change)
        } else {
            Text("Nothing here can be done with the equipment ticked for this place.")
                .foregroundStyle(Palette.muted)
        }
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

    func restoreRow(_ name: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(name).foregroundStyle(Palette.muted)
            Spacer(minLength: 0)
            iconButton("Restore \(name)", "arrow.uturn.backward", run: action)
        }
    }

    func restore(_ edit: DayEdit) -> () -> Void {
        { change(.restoreDay(edit)) }
    }

    func restore(_ slot: Exercise.ID) -> () -> Void {
        { change(.restore(slot: slot)) }
    }
}

/// "Tue  Limit bouldering + max hangs, mobility  105m"; rest days ghosted. Accessibility text sizes stack it.
struct DayRow: View {
    let day: PlanWeek.Day
    @Environment(\.dynamicTypeSize) var typeSize

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout =
            stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.m))
        layout {
            Text(day.weekday.short).font(.crux(.subheadline, .demi)).textCase(.lowercase)
                .foregroundStyle(day.today ? Palette.accent : Palette.muted)
                .frame(minWidth: 40, alignment: .leading)
            if let focus = day.focus {
                Text(
                    "\(Text(focus).foregroundStyle(day.done ? Palette.muted : Palette.text))\(Text(PlanView.extra(day)).foregroundStyle(Palette.muted))"
                )
                .lineLimit(stacked ? nil : 2).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if day.done {
                    Image(systemName: "checkmark").foregroundStyle(Palette.accent).accessibilityLabel("Done")
                }
                VStack(alignment: stacked ? .leading : .trailing, spacing: Space.xs) {
                    Text(day.outside ? "open" : "\(day.minutes)m").font(.crux(.subheadline))
                        .foregroundStyle(Palette.muted)
                    HStack(spacing: Space.xs) {
                        Image(systemName: PlanView.icon(day.place))
                        Text(day.place).textCase(.lowercase)
                    }
                    .font(.crux(.caption, .demi)).foregroundStyle(day.outside ? Palette.accent : Palette.muted)
                }
            } else {
                Text("rest").foregroundStyle(Palette.muted).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, Space.m)
        .frame(minHeight: Target.standard)
        .accessibilityElement(children: .combine)
    }
}
