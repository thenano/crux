import SwiftUI

/// Today (design 2): the session before it starts. One action: Start.
public struct TodayView: View {
    let plan: TodayPlan
    let start: () -> Void

    public init(plan: TodayPlan, start: @escaping () -> Void) {
        self.plan = plan
        self.start = start
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text(plan.title).font(.title.bold()).foregroundStyle(Palette.text)
            HStack(spacing: Space.s) {
                Pill(text: "\(plan.minutes) min", tint: Palette.accent)
                Pill(text: plan.location, tint: Palette.muted)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(plan.rows.enumerated()), id: \.offset) { _, row in
                        TodayRow(row: row)
                    }
                }
                .padding(.horizontal, Space.l)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
            }
            Button(action: start) {
                Text("Start").font(.headline).frame(maxWidth: .infinity, minHeight: Target.workout)
            }
            .foregroundStyle(Palette.bg)
            .background(Palette.accent, in: RoundedRectangle(cornerRadius: Radius.m))
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.bg)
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
