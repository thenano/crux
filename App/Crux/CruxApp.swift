import Domain
import Features
import Platform
import SwiftData
import SwiftUI
import UIKit

/// Composition root: builds adapters and injects them into Features. First launch shows onboarding; after that,
/// Today for the saved setup.
@main
struct CruxApp: App {
    let programs: [Program]
    let logs: SwiftDataLogStore
    let usage: SwiftDataUsageCounter
    let setups: SwiftDataSetupStore
    let researchStore: SwiftDataProgramStore
    @State private var onboarding: Onboarding
    @State private var today: TodayModel?
    @State private var loaded = false
    /// The saved setup exists but can't be read (e.g. after a format change); never overwritten silently.
    @State private var unreadable = false
    @State private var runner: WorkoutRunner?
    @State private var settings: DataSettings?
    @State private var aiKey: AIKey?
    @State private var researched: [Program] = []
    @State private var research: ResearchFlow?
    @State private var editing: Onboarding?
    @State private var feedback: FeedbackFlow?
    /// Set on save; research opens once the edit pages have closed (two covers can't change in one update).
    @State private var pendingResearch = false

    init() {
        do {
            let container = try ModelContainer(
                for: Persistence.schema, configurations: Persistence.configurations(inMemory: false))
            programs = try SeedPrograms.load()
            logs = SwiftDataLogStore(modelContainer: container)
            usage = SwiftDataUsageCounter(modelContainer: container)
            setups = SwiftDataSetupStore(modelContainer: container)
            researchStore = SwiftDataProgramStore(modelContainer: container)
        } catch {
            fatalError("Store or bundled seeds failed to open: \(error)")
        }
        _onboarding = State(initialValue: Onboarding(programs: programs, usage: usage))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let today {
                    TabView {
                        Tab("Today", systemImage: "figure.climbing") { TodayView(model: today, start: start, research: open, triage: triage) }
                        Tab("Plan", systemImage: "calendar") { PlanView(
                                week: today.week, openDay: today.openDay, dayPlan: today.dayPlan, open: { today.open($0) },
                                close: today.closeDay, step: { today.step($0) }, showStage: { today.show(stage: $0) },
                                played: today.videoOpened,
                                change: { change in Task { await today.change(change) } }, removed: today.removed,
                                places: today.setup.profile.locations,
                                feedback: { feedback = FeedbackFlow(
                                    health: today.hasHealth, context: today.adviceContext(health:),
                                    apply: today.apply, usage: usage, local: OnDeviceAdvisor.system) },
                                edit: edit, note: today.fingerNote) }
                        if let settings {
                            Tab("Settings", systemImage: "gearshape") { SettingsView(settings: settings, key: aiKey) }
                        }
                    }
                    .tint(Palette.accent)
                } else if unreadable, let settings {
                    VStack(spacing: Space.l) {
                        Text("Your saved plan couldn't be read.").font(.title2.bold()).foregroundStyle(Palette.text)
                        Text("Update Crux, or erase it and start again.").foregroundStyle(Palette.muted)
                        SettingsView(settings: settings, key: aiKey)
                    }
                } else if loaded {
                    OnboardingView(model: onboarding, done: finish)
                } else {
                    Palette.bg
                }
            }
            .background(Palette.bg)
            .task(load)
            .fullScreenCover(item: $runner) { runner in
                WorkoutView(runner: runner)
                    .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                    .onDisappear {
                        UIApplication.shared.isIdleTimerDisabled = false
                        runner.endLive()
                        Task { await today?.refresh() }
                    }
                    .onChange(of: runner.closed) { self.runner = nil }
                    .overlay(alignment: .topTrailing) {
                        Button("Close", systemImage: "xmark") { self.runner = nil }
                            .labelStyle(.iconOnly).font(.title3).foregroundStyle(Palette.muted).padding(Space.l)
                            .frame(minWidth: Target.standard, minHeight: Target.standard)
                    }
            }
            .fullScreenCover(item: $editing, onDismiss: researchNext) { model in
                OnboardingView(model: model, done: finish) { editing = nil }
            }
            .sheet(item: $feedback) { FeedbackView(flow: $0) { feedback = nil } }
            .fullScreenCover(item: $research) { ResearchView(flow: $0) { research = nil } }
            .preferredColorScheme(.dark)
        }
    }

    func load() async {
        let keys = KeychainKeyStore(account: "anthropic")
        aiKey = AIKey(keys: keys, usage: usage)
        settings = DataSettings(
            setups: setups, logs: logs, programs: researchStore, usage: usage, keys: keys, erased: erased)
        researched = (try? await researchStore.programs()) ?? []
        do {
            if let saved = try await setups.setup() { show(saved) }
            loaded = true
        } catch {
            unreadable = true
        }
    }

    /// From onboarding or Edit plan: Today opens only once the setup is saved (a failed save leaves the pages up to
    /// try again), the plan is rebuilt with logs kept, and a typed goal is researched next as the last step.
    func finish(_ setup: Setup) {
        Task {
            guard (try? await setups.save(setup)) != nil else { return }
            show(setup)
            pendingResearch = true
            if editing == nil { researchNext() } else { editing = nil }
        }
    }

    func erased() {
        today = nil
        research = nil
        researched = []
        unreadable = false
        onboarding = Onboarding(programs: programs, usage: usage)
        loaded = true
    }

    /// Rebuilds the plan and loads it at once, so the Plan tab is current even before Today is opened.
    func show(_ setup: Setup) {
        let model = TodayModel(
            setup: setup, programs: programs + researched, store: setups, logs: logs, usage: usage, now: Date.init,
            calendar: .current)
        today = model
        Task { await model.refresh() }
    }

    func edit() {
        guard let today else { return }
        editing = Onboarding(
            editing: today.setup, programs: programs + researched, usage: usage, planEnded: today.week == nil)
    }

    /// A "pain logged" row: the edit pages, open on the pain questions for that area.
    func triage(_ region: Region) {
        edit()
        editing?.check(pain: region)
    }

    func researchNext() {
        guard pendingResearch else { return }
        pendingResearch = false
        if let goal = today?.needsResearch.first { open(goal) }
    }

    func start(_ session: TodaySession) {
        runner = WorkoutRunner(
            sessionID: session.sessionID, steps: session.steps, names: session.names, logs: logs, usage: usage,
            now: Date.init, cues: ToneCues(), live: LiveActivities(), leadIn: .seconds(5),
            place: session.plan.location, readiness: session.readiness)
    }
}

extension CruxApp {
    /// Research a typed goal: with the stored key when there is one, otherwise through the Claude app. A pain goal's
    /// name goes out only after the user agrees on that screen; conditions never do. An approved Program is stored on
    /// device and joins the plan.
    func open(_ goal: Goal) {
        guard let setup = today?.setup else { return }
        let http = URLSessionHTTPClient()
        let direct = try? ResearchFactory.pipeline(keys: KeychainKeyStore(account: "anthropic"), http: http)
        research = ResearchFlow(
            goal: goal, health: setup.isHealth(goal), request: setup.researchRequest(for: goal),
            injured: setup.injuredRegions(in: programs + researched), direct: direct ?? nil,
            handoff: ClaudeAppHandoff(verifier: CrossrefVerifier(http: http)), usage: usage, approved: adopt)
    }

    /// The setup is saved first, so a stored Program is never left without its goal (a goal pointing at a missing
    /// Program just asks for research again).
    func adopt(_ goal: Goal, _ program: Program) async -> Bool {
        guard var setup = today?.setup else { return false }
        setup.adopt(program, for: goal.id)
        do {
            try await setups.save(setup)
            try await researchStore.save(program)
        } catch {
            return false
        }
        researched.append(program)
        show(setup)
        return true
    }
}

extension WorkoutRunner: @retroactive Identifiable {}
extension Onboarding: @retroactive Identifiable {}
extension FeedbackFlow: @retroactive Identifiable {}
