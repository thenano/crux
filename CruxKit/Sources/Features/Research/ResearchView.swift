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

    static func elapsed(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "Under a minute so far" : "\(Int(seconds / 60)) min so far"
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
                primaryButton("Share with Claude", run: run(flow.consent))
            } else if flow.canResearchDirectly {
                primaryButton("Research now", run: run(flow.researchDirectly))
            } else if let key = flow.key {
                if flow.addingKey {
                    AIKeyView(key: key)
                } else {
                    primaryButton("Add Claude API key", run: run(flow.addKey))
                }
            }
            if flow.mayShare { secondaryButton("Ask in the Claude app", run: run(flow.useClaudeApp)) }
            secondaryButton("Later", run: later)
        case .working:
            ProgressView().tint(Palette.accent).frame(maxWidth: .infinity)
            if let progress = flow.progress {
                Text(ResearchFlow.describe(progress)).font(.subheadline.weight(.semibold)).foregroundStyle(
                    Palette.accent)
            }
            if let start = flow.startedAt {
                TimelineView(.periodic(from: start, by: 1)) { context in
                    note(Self.elapsed(context.date.timeIntervalSince(start)))
                }
            }
            note("This often takes 5 to 15 minutes. It carries on if you leave.")
            secondaryButton("Keep using Crux", run: run(keepGoing))
        case .copy(let prompt):
            note(
                flow.step == 2
                    ? "Send this to the Claude app so it checks the sources, then copy its whole reply."
                    : "Send this to the Claude app, then copy its whole reply.")
            ClaudeApp.send(prompt)
            secondaryButton("I have the reply", run: run(flow.copied))
        case .pasteResearch, .pasteReview:
            note(flow.stage == .pasteReview ? "Paste the review." : "Paste the research.")
            ClaudeApp.paste(paste)
        case .approve(let program):
            summary(program)
            primaryButton("Use this program", run: run(flow.approve))
            secondaryButton("Discard", run: run(flow.discard))
        case .failed(let reason):
            Text(reason).foregroundStyle(Palette.alert)
            secondaryButton("Start again", run: run(flow.discard))
            secondaryButton("Later", run: later)
        case .saved:
            note("Saved. It's in your plan from today.")
            primaryButton("Continue", run: done)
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
        .surface()
    }

    func later() { leave() }

    func keepGoing() async {
        await flow.keepGoing()
        done()
    }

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
