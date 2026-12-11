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
    @State private var runner: WorkoutRunner?

    init() {
        // Sync to the user's CloudKit private DB comes in M7; until then nothing leaves the device.
        let config = ModelConfiguration(schema: Persistence.schema, cloudKitDatabase: .none)
        do {
            container = try ModelContainer(for: Persistence.schema, configurations: config)
            programs = try SeedPrograms.load()
        } catch {
            fatalError("Store or bundled seeds failed to open: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ProgramListView(programs: programs, start: start)
                    .navigationTitle("Crux")
            }
            .fullScreenCover(item: $runner) { runner in
                WorkoutView(runner: runner)
                    .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
                    .overlay(alignment: .topTrailing) {
                        Button("Close", systemImage: "xmark") { self.runner = nil }
                            .labelStyle(.iconOnly).font(.title3).foregroundStyle(Palette.muted).padding(Space.l)
                            .frame(minWidth: Target.standard, minHeight: Target.standard)
                    }
            }
            .preferredColorScheme(.dark)
        }
    }

    func start(_ program: Program) {
        guard let session = try? QuickStart(program: program) else { return }
        runner = WorkoutRunner(
            sessionID: program.id, steps: session.steps, names: session.names,
            logs: SwiftDataLogStore(modelContainer: container),
            usage: SwiftDataUsageCounter(modelContainer: container), now: Date.init)
    }
}

extension WorkoutRunner: @retroactive Identifiable {}
