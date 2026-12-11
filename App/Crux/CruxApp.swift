import Domain
import Features
import Platform
import SwiftData
import SwiftUI
import UIKit

/// Composition root: builds adapters and injects them into Features.
@main
struct CruxApp: App {
    let container: ModelContainer
    let programs: [Program]
    @State private var today: Program?
    @State private var runner: WorkoutRunner?

    init() {
        do {
            container = try ModelContainer(
                for: Persistence.schema, configurations: Persistence.configurations(inMemory: false))
            programs = try SeedPrograms.load()
        } catch {
            fatalError("Store or bundled seeds failed to open: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ProgramListView(programs: programs) { today = $0 }
                    .navigationTitle("Crux")
                    .navigationDestination(item: $today) { program in
                        if let session = try? QuickStart(program: program) {
                            TodayView(
                                plan: TodayPlan(
                                    title: program.goal, location: "Everything", steps: session.steps,
                                    names: session.names)
                            ) { start(program, session) }
                        }
                    }
            }
            .fullScreenCover(item: $runner) { runner in
                WorkoutView(runner: runner)
                    .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                    .onDisappear {
                        UIApplication.shared.isIdleTimerDisabled = false
                        runner.endLive()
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

    func start(_ program: Program, _ session: QuickStart) {
        runner = WorkoutRunner(
            sessionID: program.id, steps: session.steps, names: session.names,
            logs: SwiftDataLogStore(modelContainer: container),
            usage: SwiftDataUsageCounter(modelContainer: container), now: Date.init, cues: ToneCues(),
            live: LiveActivities(), leadIn: .seconds(5))
    }
}

extension WorkoutRunner: @retroactive Identifiable {}
