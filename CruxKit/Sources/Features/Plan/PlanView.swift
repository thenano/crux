import Domain
import SwiftUI

/// Plan tab (design 7): where you are in the block and what this week holds. Tapping a session opens its
/// exercises as built for the current place. Edit plan reopens the setup.
public struct PlanView: View {
    let week: PlanWeek?
    let openDay: Weekday?
    let dayPlan: TodayPlan?
    let open: (Weekday) -> Void
    let played: () -> Void
    let edit: () -> Void

    public init(
        week: PlanWeek?, openDay: Weekday? = nil, dayPlan: TodayPlan? = nil, open: @escaping (Weekday) -> Void,
        played: @escaping () -> Void, edit: @escaping () -> Void
    ) {
        self.week = week
        self.openDay = openDay
        self.dayPlan = dayPlan
        self.open = open
        self.played = played
        self.edit = edit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if let week {
                Text("\(week.block) · week \(week.week) of \(week.weeks)")
                    .font(.caption.weight(.semibold)).tracking(1.2).textCase(.uppercase)
                    .foregroundStyle(week.deload ? Palette.rest : Palette.accent)
                Text("This week").font(.title.bold()).foregroundStyle(Palette.text)
                HStack(spacing: Space.xs) {
                    ForEach(week.days, id: \.weekday) { DayMark(day: $0) }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(week.sessions, id: \.day) { item in
                            Button(action: select(item.day)) { row(item) }
                            if item.day == openDay { detail }
                        }
                    }
                    .padding(.horizontal, Space.l)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
                }
                Text("Block").font(.caption.weight(.semibold)).tracking(1.2).textCase(.uppercase)
                    .foregroundStyle(Palette.muted)
                HStack(spacing: Space.xs) {
                    ForEach(Array(week.progress.enumerated()), id: \.offset) { _, share in
                        Track(shape: Bar(width: 6), progress: share, tint: Palette.accent, lineWidth: 6)
                            .frame(height: 6)
                    }
                }
                .accessibilityLabel("Week \(week.week) of \(week.weeks)")
            } else {
                Text("No plan").font(.title.bold()).foregroundStyle(Palette.text)
                Text("Nothing is planned. Edit the plan to add a goal or research one.").foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
            Button(action: edit) {
                Label("Edit plan", systemImage: "slider.horizontal.3").font(.headline)
                    .frame(maxWidth: .infinity, minHeight: Target.standard)
            }
            .foregroundStyle(Palette.text)
            .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.m))
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.bg)
    }

    func select(_ day: Weekday) -> () -> Void {
        { open(day) }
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
                TodayRow(row: row, played: played)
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
