import Domain
import Features
import Platform
import SwiftData
import SwiftUI
import UIKit

/// Composition root: builds adapters and injects them into Features; `AppModel` runs the flow.
@main
struct CruxApp: App {
    @State private var app: AppModel

    init() {
        do {
            let container = try ModelContainer(
                for: Persistence.schema, configurations: Persistence.configurations(inMemory: false))
            let keys = KeychainKeyStore(account: "anthropic")
            let http = URLSessionHTTPClient()
            let services = AppServices(
                programs: try SeedPrograms.load(), setups: SwiftDataSetupStore(modelContainer: container),
                logs: SwiftDataLogStore(modelContainer: container),
                researched: SwiftDataProgramStore(modelContainer: container),
                usage: SwiftDataUsageCounter(modelContainer: container), keys: keys,
                researcher: { (try? ResearchFactory.pipeline(keys: keys, http: http)) ?? nil },
                handoff: { ClaudeAppHandoff(verifier: CrossrefVerifier(http: http)) },
                advisor: OnDeviceAdvisor.system, cues: { ToneCues() }, live: { LiveActivities() },
                leadIn: .seconds(5), now: Date.init, calendar: .current)
            _app = State(initialValue: AppModel(services: services))
        } catch {
            fatalError("Store or bundled seeds failed to open: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let today = app.today {
                    TabView {
                        Tab("Today", systemImage: "figure.climbing") {
                            TodayView(model: today, start: app.start, research: app.open, triage: app.triage)
                        }
                        Tab("Plan", systemImage: "calendar") {
                            PlanView(
                                week: today.week, openDay: today.openDay, dayPlan: today.dayPlan, open: { today.open($0) },
                                close: today.closeDay, step: { today.step($0) }, showStage: { today.show(stage: $0) },
                                played: today.videoOpened,
                                change: { change in Task { await today.change(change) } }, removed: today.removed, skipped: today.skipped,
                                places: today.setup.profile.locations, feedback: app.askFeedback, edit: app.edit,
                                note: today.fingerNote)
                        }
                        if let settings = app.settings {
                            Tab("Settings", systemImage: "gearshape") { SettingsView(settings: settings, key: app.aiKey) }
                        }
                    }
                    .tint(Palette.accent)
                } else if app.unreadable, let settings = app.settings {
                    VStack(spacing: Space.l) {
                        Text("Your saved plan couldn't be read.").font(.title2.bold()).foregroundStyle(Palette.text)
                        Text("Update Crux, or erase it and start again.").foregroundStyle(Palette.muted)
                        SettingsView(settings: settings, key: app.aiKey)
                    }
                } else if app.loaded {
                    OnboardingView(model: app.onboarding, done: finish)
                } else {
                    Palette.bg
                }
            }
            .background(Palette.bg)
            .task { await app.load() }
            .fullScreenCover(item: $app.runner) { runner in
                WorkoutView(runner: runner)
                    .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                    .onDisappear {
                        UIApplication.shared.isIdleTimerDisabled = false
                        Task { await app.workoutEnded(runner) }
                    }
                    .onChange(of: runner.closed) { app.runner = nil }
                    .overlay(alignment: .topTrailing) {
                        Button("Close", systemImage: "xmark") { Task { await app.closeWorkout() } }
                            .labelStyle(.iconOnly).font(.title3).foregroundStyle(Palette.muted).padding(Space.l)
                            .frame(minWidth: Target.standard, minHeight: Target.standard)
                    }
            }
            .fullScreenCover(item: $app.editing, onDismiss: app.researchNext) { model in
                OnboardingView(model: model, done: finish) { app.editing = nil }
            }
            .sheet(item: $app.feedback) { FeedbackView(flow: $0) { app.feedback = nil } }
            .fullScreenCover(item: $app.research) { ResearchView(flow: $0) { app.research = nil } }
            .preferredColorScheme(.dark)
        }
    }

    func finish(_ setup: Setup) { Task { await app.finish(setup) } }
}
