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
                Text("Adjust plan").font(.caption.weight(.semibold)).tracking(1.2).textCase(.uppercase)
                    .foregroundStyle(Palette.cycle)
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
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
            if flow.health {
                Toggle("Include pain exercises", isOn: $flow.includeHealth).tint(Palette.accent)
                    .foregroundStyle(Palette.text).frame(minHeight: Target.standard)
            }
            note(Self.sees(flow.health && flow.includeHealth)).font(.footnote)
            primary("Suggest changes", run: run(flow.ask)).disabled(!flow.canAsk).opacity(flow.canAsk ? 1 : 0.4)
        case .thinking:
            ProgressView().tint(Palette.accent).frame(maxWidth: .infinity, minHeight: Target.standard)
            note("Reading it on this phone…")
        case .copy(let prompt):
            if flow.triedHere { note("This phone couldn't turn that into changes.") }
            note("Send this to the Claude app, then copy its whole reply.")
            ShareLink(item: prompt) {
                Label("Send to Claude", systemImage: "square.and.arrow.up")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: Target.standard)
            }
            .foregroundStyle(Palette.bg)
            .background(Palette.accent, in: RoundedRectangle(cornerRadius: Radius.m))
            secondary("I have the reply", run: flow.copied)
        case .paste:
            note("Paste Claude's reply.")
            PasteButton(payloadType: String.self, onPaste: flow.paste)
                .tint(Palette.accent).controlSize(.large)
                .buttonBorderShape(.roundedRectangle(radius: Radius.m))
                .frame(maxWidth: .infinity, minHeight: Target.standard)
        case .review(let advice):
            review(advice)
        case .failed(let reason):
            Text(reason).foregroundStyle(Palette.alert)
            secondary("Start again", run: run(flow.discard))
        case .applied:
            note("Applied. Removed exercises can be restored from the Plan tab.")
            primary("Done", run: done)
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
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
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
            primary("Apply", run: run(flow.approve))
        }
        secondary("Discard", run: run(flow.discard))
    }

    func note(_ text: String) -> Text {
        Text(text).foregroundStyle(Palette.muted)
    }

    func primary(_ title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: Target.standard)
        }
        .foregroundStyle(Palette.bg)
        .background(Palette.accent, in: RoundedRectangle(cornerRadius: Radius.m))
    }

    func secondary(_ title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: Target.standard)
        }
        .foregroundStyle(Palette.text)
        .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.m))
    }

    func run(_ action: @escaping () async -> Void) -> () -> Void {
        { Task { await action() } }
    }
}
