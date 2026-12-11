import Domain
import SwiftUI

/// Plan tab (design 7): where you are in the block and what this week holds. Tapping a session opens its
/// exercises as built for the current place. Edit plan reopens the setup.
public struct PlanView: View {
    let week: PlanWeek?
    let openDay: Weekday?
    let dayPlan: TodayPlan?
    let open: (Weekday) -> Void
    let openBlock: Int?
    let openStage: (Int) -> Void
    let played: () -> Void
    let change: (TodayPlan.Change) -> Void
    let removed: [(slot: Exercise.ID, name: String)]
    let edit: () -> Void

    public init(
        week: PlanWeek?, openDay: Weekday? = nil, dayPlan: TodayPlan? = nil, open: @escaping (Weekday) -> Void,
        openBlock: Int? = nil, openStage: @escaping (Int) -> Void, played: @escaping () -> Void,
        change: @escaping (TodayPlan.Change) -> Void, removed: [(slot: Exercise.ID, name: String)] = [],
        edit: @escaping () -> Void
    ) {
        self.week = week
        self.openDay = openDay
        self.dayPlan = dayPlan
        self.open = open
        self.openBlock = openBlock
        self.openStage = openStage
        self.played = played
        self.change = change
        self.removed = removed
        self.edit = edit
    }

    public var body: some View {
        ScrollView {
            content.padding(Space.xl).frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: edit) {
                Label("Edit plan", systemImage: "slider.horizontal.3").font(.headline)
                    .frame(maxWidth: .infinity, minHeight: Target.standard)
            }
            .foregroundStyle(Palette.text)
            .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.m))
            .padding(Space.xl)
            .background(Palette.bg)
        }
        .background(Palette.bg)
    }

    var content: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if let week {
                Text("\(week.block) · week \(week.week) of \(week.weeks)")
                    .font(.caption.weight(.semibold)).tracking(1.2).textCase(.uppercase)
                    .foregroundStyle(week.deload ? Palette.rest : Palette.accent)
                Text("This week").font(.title.bold()).foregroundStyle(Palette.text)
                HStack(spacing: Space.xs) {
                    ForEach(week.days, id: \.weekday) { DayMark(day: $0) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(week.sessions, id: \.day) { item in
                        Button(action: select(item.day)) { row(item) }
                        if item.day == openDay { detail }
                    }
                }
                .padding(.horizontal, Space.l)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
                Text("Block").font(.caption.weight(.semibold)).tracking(1.2).textCase(.uppercase)
                    .foregroundStyle(Palette.muted)
                HStack(spacing: Space.xs) {
                    ForEach(Array(week.progress.enumerated()), id: \.offset) { _, share in
                        Track(shape: Bar(width: 6), progress: share, tint: Palette.accent, lineWidth: 6)
                            .frame(height: 6)
                    }
                }
                .accessibilityLabel("Week \(week.week) of \(week.weeks)")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(week.stages.enumerated()), id: \.offset) { k, stage in
                        Button(action: select(block: k)) { stageRow(stage, open: k == openBlock) }
                        if k == openBlock {
                            Text(stage.names.joined(separator: ", ")).font(.subheadline)
                                .foregroundStyle(Palette.muted).padding(.bottom, Space.m)
                        }
                    }
                }
                .padding(.horizontal, Space.l)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
                if !removed.isEmpty {
                    Text("Removed").font(.caption.weight(.semibold)).tracking(1).textCase(.uppercase)
                        .foregroundStyle(Palette.muted)
                    ForEach(removed, id: \.slot) { item in
                        HStack {
                            Text(item.name).foregroundStyle(Palette.muted)
                            Spacer(minLength: 0)
                            Button(
                                "Restore \(item.name)", systemImage: "arrow.uturn.backward", action: restore(item.slot)
                            )
                            .labelStyle(.iconOnly).foregroundStyle(Palette.accent)
                            .frame(minWidth: Target.standard, minHeight: Target.standard)
                        }
                    }
                }
            } else {
                Text("No plan").font(.title.bold()).foregroundStyle(Palette.text)
                Text("Nothing is planned. Edit the plan to add a goal or research one.").foregroundStyle(Palette.muted)
            }
        }
    }

    func select(_ day: Weekday) -> () -> Void {
        { open(day) }
    }

    func select(block: Int) -> () -> Void {
        { openStage(block) }
    }

    func restore(_ slot: Exercise.ID) -> () -> Void {
        { change(.restore(slot: slot)) }
    }

    func stageRow(_ stage: PlanWeek.Stage, open: Bool) -> some View {
        HStack(spacing: Space.m) {
            Circle().fill(stage.current ? Palette.accent : stage.deload ? Palette.rest : Palette.ghost)
                .frame(width: 8, height: 8)
            Text(stage.name).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Text(stage.weeks == 1 ? "1 week" : "\(stage.weeks) weeks").font(.subheadline.monospacedDigit())
                .foregroundStyle(Palette.muted)
            Image(systemName: open ? "chevron.up" : "chevron.down").foregroundStyle(Palette.muted)
        }
        .padding(.vertical, Space.m)
        .frame(minHeight: Target.standard)
        .accessibilityElement(children: .combine)
        .accessibilityValue(stage.current ? "Current" : "")
    }

    func row(_ item: PlanWeek.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(DayMark.short(item.day)).font(.headline).foregroundStyle(Palette.muted)
                .frame(width: 44, alignment: .leading)
            Text(item.names).foregroundStyle(item.done ? Palette.muted : Palette.text)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if item.done {
                Image(systemName: "checkmark").foregroundStyle(Palette.accent).accessibilityLabel("Done")
            }
            Image(systemName: item.day == openDay ? "chevron.up" : "chevron.down").foregroundStyle(Palette.muted)
        }
        .padding(.vertical, Space.m)
        .frame(minHeight: Target.standard)
        .accessibilityElement(children: .combine)
    }

    /// The opened day's exercises, or why there are none.
    @ViewBuilder var detail: some View {
        if let dayPlan, !dayPlan.rows.isEmpty {
            Text("\(dayPlan.minutes) min at \(dayPlan.location)").font(.subheadline).foregroundStyle(Palette.muted)
            ForEach(Array(dayPlan.rows.enumerated()), id: \.offset) { _, row in
                TodayRow(row: row, played: played, change: change)
            }
        } else {
            Text("Nothing here can be done with the equipment ticked for this place.").font(.subheadline)
                .foregroundStyle(Palette.muted).padding(.vertical, Space.m)
        }
    }
}

/// One day in the week strip: filled when planned, ticked when done, outlined today.
struct DayMark: View {
    let day: PlanWeek.Day

    var body: some View {
        Text(Self.short(day.weekday).prefix(1))
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: Target.standard)
            .foregroundStyle(day.planned ? Palette.bg : Palette.muted)
            .background(
                day.done ? Palette.muted : day.planned ? Palette.accent : Palette.surface2,
                in: RoundedRectangle(cornerRadius: Radius.s)
            )
            .overlay(RoundedRectangle(cornerRadius: Radius.s).stroke(day.today ? Palette.text : .clear, lineWidth: 2))
            .accessibilityLabel(Self.short(day.weekday) + (day.planned ? (day.done ? ", done" : ", planned") : ""))
    }

    static func short(_ day: Weekday) -> String {
        ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][day.rawValue - 1]
    }
}
