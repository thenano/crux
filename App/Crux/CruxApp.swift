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
    @State private var onboarding: Onboarding
    @State private var today: TodayModel?
    @State private var loaded = false
    @State private var runner: WorkoutRunner?

    init() {
        do {
            let container = try ModelContainer(
                for: Persistence.schema, configurations: Persistence.configurations(inMemory: false))
            programs = try SeedPrograms.load()
            logs = SwiftDataLogStore(modelContainer: container)
            usage = SwiftDataUsageCounter(modelContainer: container)
            setups = SwiftDataSetupStore(modelContainer: container)
        } catch {
            fatalError("Store or bundled seeds failed to open: \(error)")
        }
        _onboarding = State(initialValue: Onboarding(programs: programs, usage: usage))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let today {
                    TodayView(model: today, start: start)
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
            .preferredColorScheme(.dark)
        }
    }

    func load() async {
        if let saved = try? await setups.setup() { show(saved) }
        loaded = true
    }

    func finish(_ setup: Setup) {
        Task { try? await setups.save(setup) }
        show(setup)
    }

    func show(_ setup: Setup) {
        today = TodayModel(
            setup: setup, programs: programs, store: setups, logs: logs, usage: usage, now: Date.init,
            calendar: .current)
    }

    func start(_ session: TodaySession) {
        runner = WorkoutRunner(
            sessionID: session.sessionID, steps: session.steps, names: session.names, logs: logs, usage: usage,
            now: Date.init, cues: ToneCues(), live: LiveActivities(), leadIn: .seconds(5))
    }
}

extension WorkoutRunner: @retroactive Identifiable {}
