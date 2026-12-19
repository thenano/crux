import Domain
import SwiftUI

/// One stage of research at a time, one primary action each. Onboarding's last step, and Today's for a goal
/// skipped there. `done` leaves: after saving, or with Later.
public struct ResearchView: View {
    let flow: ResearchFlow
    let done: () -> Void

    public init(flow: ResearchFlow, done: @escaping () -> Void) {
        self.flow = flow
        self.done = done
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Text("Research").font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                Text(flow.goal.text).font(.title.bold()).foregroundStyle(Palette.text)
                if let step = flow.step {
                    Text(Self.step(step)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.accent)
                }
                stage
            }
            .padding(Space.xl)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Palette.bg)
    }

    static func step(_ n: Int) -> String {
        n == 1 ? "Step 1 of 2 · research" : "Step 2 of 2 · check the sources"
    }

    /// What leaves the device. A pain goal's name is health data, so it says so and asks first.
    static func sees(health: Bool) -> String {
        health
            ? "This is health information: Claude sees this goal's name, your experience, age band and equipment. "
                + "Nothing else about your health. Crux asks every time."
            : "Claude sees this goal, your experience, age band and equipment. Nothing about injuries."
    }

    @ViewBuilder var stage: some View {
        switch flow.stage {
        case .choose:
            note("No bundled program fits this goal. Crux can research one from cited studies.")
            note(Self.sees(health: flow.health)).font(.footnote)
            if !flow.mayShare {
                primary("Share with Claude", run: run(flow.consent))
            } else if flow.canResearchDirectly {
                primary("Research now", run: run(flow.researchDirectly))
            }
            if flow.mayShare { secondary("Ask in the Claude app", run: run(flow.useClaudeApp)) }
            secondary("Later", run: later)
        case .working:
            ProgressView().tint(Palette.accent).frame(maxWidth: .infinity)
            note("Reading studies and checking sources. This can take a few minutes.")
        case .copy(let prompt):
            note(
                flow.step == 2
                    ? "Send this to the Claude app so it checks the sources, then copy its whole reply."
                    : "Send this to the Claude app, then copy its whole reply.")
            ShareLink(item: prompt) {
                Label("Send to Claude", systemImage: "square.and.arrow.up")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: Target.standard)
            }
            .foregroundStyle(Palette.bg)
            .background(Palette.accent, in: RoundedRectangle(cornerRadius: Radius.m))
            secondary("I have the reply", run: flow.copied)
        case .pasteResearch, .pasteReview:
            note(flow.stage == .pasteReview ? "Paste the review." : "Paste the research.")
            PasteButton(payloadType: String.self, onPaste: paste)
                .tint(Palette.accent).controlSize(.large)
                .buttonBorderShape(.roundedRectangle(radius: Radius.m))
                .frame(maxWidth: .infinity, minHeight: Target.standard)
        case .approve(let program):
            summary(program)
            primary("Use this program", run: run(flow.approve))
            secondary("Discard", run: run(flow.discard))
        case .failed(let reason):
            Text(reason).foregroundStyle(Palette.alert)
            secondary("Start again", run: run(flow.discard))
            secondary("Later", run: later)
        case .saved:
            note("Saved. It's in your plan from today.")
            primary("Continue", run: done)
        }
    }

    func summary(_ program: Program) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(program.goal).font(.headline).foregroundStyle(Palette.text)
            ForEach(program.exercises) { Text($0.name).foregroundStyle(Palette.text) }
            Text("Sources").font(.caption.weight(.semibold)).foregroundStyle(Palette.muted).padding(.top, Space.s)
            ForEach(program.sources) { source in
                // Verbatim: a model-written title must not render Markdown links.
                Text(verbatim: "\(source.title) (\(source.year))").font(.footnote).foregroundStyle(Palette.muted)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
    }

    func note(_ text: String) -> some View {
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

    func later() { leave() }

    @discardableResult func leave() -> Task<Void, Never> {
        Task {
            await flow.later()
            done()
        }
    }

    func paste(_ strings: [String]) {
        Task { await flow.paste(strings) }
    }
}
