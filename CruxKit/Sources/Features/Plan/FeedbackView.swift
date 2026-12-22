import Domain
import SwiftUI

/// "What's off?": the user's words, Claude's suggested edits, then Apply or Discard. One action per stage.
public struct FeedbackView: View {
    @Bindable var flow: FeedbackFlow
    let done: () -> Void

    public init(flow: FeedbackFlow, done: @escaping () -> Void) {
        self.flow = flow
        self.done = done
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Eyebrow(text: "Adjust plan", tint: Palette.cycle)
                Text("What's off?").font(.title.bold()).foregroundStyle(Palette.text)
                stage
            }
            .padding(Space.xl)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Palette.bg)
        .presentationDragIndicator(.visible)
    }

    /// What leaves the device. Pain exercises' names are health data: only when included, this time.
    static func sees(_ health: Bool, here: Bool) -> String {
        if here { return "Read on this phone; nothing leaves it. You can ask Claude after." }
        return "Claude sees this, your week and your exercises"
            + (health
                ? ", pain ones included by name. Nothing else about your health." : ". Nothing about pain or rehab.")
    }

    @ViewBuilder var stage: some View {
        switch flow.stage {
        case .write:
            TextField("Tuesday is too long. No limit bouldering while I travel.", text: $flow.text, axis: .vertical)
                .lineLimit(3...8).padding(Space.m).foregroundStyle(Palette.text)
                .surface()
            if flow.health {
                Toggle("Include pain exercises", isOn: Binding(get: { flow.includeHealth }, set: flow.include(health:)))
                    .tint(Palette.accent)
                    .foregroundStyle(Palette.text).frame(minHeight: Target.standard)
            }
            note(Self.sees(flow.health && flow.includeHealth, here: flow.readsHere)).font(.footnote)
            primaryButton(flow.readsHere ? "Suggest changes" : "Ask Claude", run: run(flow.ask))
                .disabled(!flow.canAsk).opacity(Self.dim(flow.canAsk))
        case .thinking(let source):
            ProgressView().tint(Palette.accent).frame(maxWidth: .infinity, minHeight: Target.standard)
            note(source == .phone ? "Reading it on this phone…" : "Asking Claude…")
        case .copy(let prompt):
            note("Send this to the Claude app, then copy its whole reply.")
            ClaudeApp.send(prompt)
            secondaryButton("I have the reply", run: run(flow.copied))
        case .paste:
            note("Paste Claude's reply.")
            ClaudeApp.paste(flow.paste)
        case .review(let advice, let source):
            review(advice, from: source)
        case .failed(let reason):
            Text(reason).foregroundStyle(Palette.alert)
            secondaryButton("Start again", run: run(flow.discard))
        case .applied:
            note("Applied. Removed exercises can be restored from the Plan tab.")
            primaryButton("Done", run: done)
        }
    }

    /// Changes by the day they touch, each ticked to apply; Ask Claude when the phone read it.
    @ViewBuilder func review(_ advice: PlanAdvice, from source: FeedbackFlow.Source) -> some View {
        if flow.edits.isEmpty {
            note(source == .phone ? "This phone couldn't turn that into changes." : "No changes to suggest.")
        }
        ForEach(Array(flow.changes.enumerated()), id: \.offset) { _, day in
            VStack(alignment: .leading, spacing: Space.s) {
                Eyebrow(text: day.title, tint: Palette.muted)
                VStack(alignment: .leading, spacing: 0) {
                    if let before = day.before, let after = day.after, before != after {
                        Text("\(before) → \(after) min").font(.caption).foregroundStyle(Palette.muted)
                            .padding(.top, Space.s)
                    }
                    ForEach(day.lines, id: \.edit) { line in
                        tick(line)
                    }
                }
                .padding(.horizontal, Space.l)
                .surface()
            }
        }
        ForEach(advice.unsupported, id: \.self) { note in
            Label(note, systemImage: "info.circle").font(.subheadline).foregroundStyle(Palette.muted)
        }
        if advice.rejected > 0 {
            note(
                "\(advice.rejected) suggestion\(advice.rejected == 1 ? "" : "s") left out: not something you could pick."
            )
            .font(.footnote)
        }
        if !flow.picked.isEmpty {
            primaryButton(Self.apply(flow.picked.count), run: run(flow.approve))
        }
        if source == .phone {
            secondaryButton("Ask Claude instead", run: run(flow.askClaude))
        }
        secondaryButton("Discard", run: run(flow.discard))
    }

    func tick(_ line: DayChange.Line) -> some View {
        let on = flow.picked.contains(line.edit)
        return Button(action: toggle(line.edit)) {
            HStack(spacing: Space.m) {
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .foregroundStyle(on ? Palette.accent : Palette.muted)
                Text(line.text).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: Target.standard)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    func toggle(_ edit: Int) -> () -> Void { run { await flow.toggle(edit) } }

    /// Full strength when it can be tapped.
    static func dim(_ ready: Bool) -> Double { ready ? 1 : 0.4 }

    static func apply(_ n: Int) -> String { n == 1 ? "Apply 1 change" : "Apply \(n) changes" }
}
