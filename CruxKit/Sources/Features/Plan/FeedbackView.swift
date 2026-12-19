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
    static func sees(_ health: Bool) -> String {
        "Read on this phone first. If it needs Claude, Claude sees this, your week and your exercises"
            + (health
                ? ", pain ones included by name. Nothing else about your health."
                : ". Nothing about pain or rehab.")
    }

    @ViewBuilder var stage: some View {
        switch flow.stage {
        case .write:
            TextField("Tuesday is too long. No limit bouldering while I travel.", text: $flow.text, axis: .vertical)
                .lineLimit(3...8).padding(Space.m).foregroundStyle(Palette.text)
                .surface()
            if flow.health {
                Toggle("Include pain exercises", isOn: $flow.includeHealth).tint(Palette.accent)
                    .foregroundStyle(Palette.text).frame(minHeight: Target.standard)
            }
            note(Self.sees(flow.health && flow.includeHealth)).font(.footnote)
            primaryButton("Suggest changes", run: run(flow.ask)).disabled(!flow.canAsk).opacity(flow.canAsk ? 1 : 0.4)
        case .thinking:
            ProgressView().tint(Palette.accent).frame(maxWidth: .infinity, minHeight: Target.standard)
            note("Reading it on this phone…")
        case .copy(let prompt):
            if flow.triedHere { note("This phone couldn't turn that into changes.") }
            note("Send this to the Claude app, then copy its whole reply.")
            ClaudeApp.send(prompt)
            secondaryButton("I have the reply", run: flow.copied)
        case .paste:
            note("Paste Claude's reply.")
            ClaudeApp.paste(flow.paste)
        case .review(let advice):
            review(advice)
        case .failed(let reason):
            Text(reason).foregroundStyle(Palette.alert)
            secondaryButton("Start again", run: run(flow.discard))
        case .applied:
            note("Applied. Removed exercises can be restored from the Plan tab.")
            primaryButton("Done", run: done)
        }
    }

    @ViewBuilder func review(_ advice: PlanAdvice) -> some View {
        let context = flow.context(flow.sent ?? false)
        Text(advice.edits.count == 1 ? "1 change · checked" : "\(advice.edits.count) changes · checked")
            .font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(advice.edits.enumerated()), id: \.offset) { _, edit in
                HStack(spacing: Space.m) {
                    Image(systemName: "checkmark.circle").foregroundStyle(Palette.accent)
                    Text(FeedbackFlow.describe(edit, in: context)).foregroundStyle(Palette.text)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: Target.standard)
            }
        }
        .padding(.horizontal, Space.l)
        .surface()
        ForEach(advice.unsupported, id: \.self) { note in
            Label(note, systemImage: "info.circle").font(.subheadline).foregroundStyle(Palette.muted)
        }
        if advice.rejected > 0 {
            note(
                "\(advice.rejected) suggestion\(advice.rejected == 1 ? "" : "s") left out: not something you could pick."
            )
            .font(.footnote)
        }
        if !advice.edits.isEmpty {
            primaryButton("Apply", run: run(flow.approve))
        }
        secondaryButton("Discard", run: run(flow.discard))
    }

}
