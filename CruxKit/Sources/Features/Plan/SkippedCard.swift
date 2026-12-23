import Domain
import SwiftUI

/// A goal's week: how many of its exercises landed, why the rest didn't, and those exercises.
public struct SkippedGoal: Hashable, Sendable {
    public let goal: String
    /// Distinct exercises of the goal on the week's days.
    public let scheduled: Int
    /// Those plus the ones that didn't fit.
    public let total: Int
    /// The causes, each once with its count.
    public let summary: String
    public let items: [Skipped]

    public init(goal: String, scheduled: Int, total: Int, summary: String, items: [Skipped]) {
        self.goal = goal
        self.scheduled = scheduled
        self.total = total
        self.summary = summary
        self.items = items
    }

    /// The goal without how a bundled one is programmed: "Core strength for climbing, periodised base to strength…" loses
    /// its tail; a typed goal keeps its commas.
    var title: String {
        [", periodised", ": dynamic"].reduce(goal) { $0.components(separatedBy: $1)[0] }
    }

    var coverage: Double { Double(scheduled) / Double(total) }

    /// "Finger strength, 4 of 6 exercises this week, 2 didn't fit".
    var spoken: String { "\(title), \(scheduled) of \(total) exercises this week, \(items.count) didn't fit" }
}

/// One goal's card on the Plan tab: coverage and why, collapsed; each skipped exercise and its fix, expanded.
struct SkippedCard: View {
    let goal: SkippedGoal
    let expanded: Bool
    let toggle: () -> Void
    let have: (Skipped) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Button(action: toggle) { header }
                .buttonStyle(.plain)
                .accessibilityLabel(goal.spoken)
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .accessibilityHint(expanded ? "Hides the exercises" : "Shows the exercises")
            if expanded {
                ForEach(goal.items, id: \.self, content: row)
            }
        }
        .padding(Space.l)
        .surface()
    }

    var header: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(goal.title).heading(verbatim: true).multilineTextAlignment(.leading)
                Spacer(minLength: Space.s)
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.crux(.subheadline, .demi))
                    .foregroundStyle(Palette.muted)
            }
            Track(shape: Bar(width: 6), progress: goal.coverage, tint: Palette.accent, lineWidth: 6).frame(height: 6)
            Text("\(goal.scheduled) of \(goal.total) this week · \(goal.summary)").multilineTextAlignment(.leading)
                .font(.crux(.footnote)).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, minHeight: Target.standard, alignment: .leading)
        .contentShape(Rectangle())
    }

    func row(_ item: Skipped) -> some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(item.name).foregroundStyle(Palette.text)
                Text(item.reason).font(.crux(.footnote)).foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if item.need != nil {
                Button("I have one", action: has(item)).buttonStyle(.pill())
                    .accessibilityLabel("I have one, for \(item.name): \(item.reason)")
            }
        }
    }

    func has(_ item: Skipped) -> () -> Void { { have(item) } }
}
