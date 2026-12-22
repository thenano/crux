import Domain
import Features
import Platform
import SwiftData
import SwiftUI
import UIKit
import UserNotifications

/// Composition root: builds adapters and injects them into Features; `AppModel` runs the flow.
@main
struct CruxApp: App {
    @State private var app: AppModel
    @Environment(\.scenePhase) private var phase
    private let taps = ReminderTaps()

    init() {
        let tab = UITabBarItem.appearance()
        for state in [UIControl.State.normal, .selected] {
            tab.setTitleTextAttributes([.font: UIFont(name: Face.demi.rawValue, size: 11) as Any], for: state)
        }
        do {
            let container = try ModelContainer(
                for: Persistence.schema, configurations: Persistence.configurations(inMemory: false))
            let keys = KeychainKeyStore(account: "anthropic")
            let http = URLSessionHTTPClient()
            let services = AppServices(
                programs: try SeedPrograms.load(), setups: SwiftDataSetupStore(modelContainer: container),
                logs: SwiftDataLogStore(modelContainer: container),
                researched: SwiftDataProgramStore(modelContainer: container),
                usage: SwiftDataUsageCounter(modelContainer: container), keys: keys, notifier: SystemNotifier(),
                calendars: SystemCalendar(),
                researcher: { (try? ResearchFactory.pipeline(keys: keys, http: http)) ?? nil },
                handoff: { ClaudeAppHandoff(verifier: CrossrefVerifier(http: http)) },
                advisor: OnDeviceAdvisor.system,
                claude: { (try? ClaudeAdvisor.make(keys: keys, http: http)) ?? nil },
                cues: { ToneCues() }, live: { LiveActivities() },
                background: ResearchBackground(bundleID: Bundle.main.bundleIdentifier ?? "crux"),
                leadIn: .seconds(5), now: Date.init, calendar: .current)
            let app = AppModel(services: services)
            _app = State(initialValue: app)
            taps.opened = app.openToday
            UNUserNotificationCenter.current().delegate = taps
        } catch {
            fatalError("Store or bundled seeds failed to open: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let today = app.today {
                    TabView(selection: $app.screen) {
                        Tab(value: AppModel.Screen.today) {
                            TodayView(
                                model: today, start: app.start, research: app.open,
                                researchStatus: app.researchStatus, triage: app.triage)
                        } label: {
                            Label { Text("today") } icon: { Image.climber }
                        }
                        Tab("plan", systemImage: "calendar", value: AppModel.Screen.plan) {
                            PlanView(model: today, feedback: app.askFeedback, edit: app.edit, calendar: app.openCalendar)
                        }
                        if let settings = app.settings {
                            Tab("settings", systemImage: "gearshape", value: AppModel.Screen.settings) {
                                SettingsView(settings: settings, key: app.aiKey, today: today)
                            }
                        }
                    }
                    .safeAreaInset(edge: .top) { if today.unsaved { SaveFailed() } }
                } else if app.unreadable, let settings = app.settings {
                    VStack(spacing: Space.l) {
                        Text("Your saved plan couldn't be read.").font(.crux(.title2, .demi))
                        Text("Update Crux, or erase it and start again.").foregroundStyle(Palette.muted)
                        SettingsView(settings: settings, key: app.aiKey)
                    }
                } else if app.loaded {
                    OnboardingView(model: app.onboarding, done: finish)
                } else {
                    Palette.bg.overlay { Wordmark() }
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
            }
            .fullScreenCover(item: $app.editing, onDismiss: app.researchNext) { model in
                OnboardingView(model: model, done: finish) {
                    model.cancelled()
                    app.editing = nil
                }
            }
            .sheet(item: $app.feedback) { FeedbackView(flow: $0) { app.feedback = nil } }
            .sheet(isPresented: $app.calendarOpen) {
                if let today = app.today {
                    CalendarView(model: today, keeper: app.keeper) { app.calendarOpen = false }
                }
            }
            .fullScreenCover(item: $app.research) { ResearchView(flow: $0, done: app.closeResearch) }
            .onChange(of: phase) {
                switch phase {
                case .active: app.returned()
                case .background: app.left()
                default: break
                }
            }
            .cruxStyle()
        }
    }

    func finish(_ setup: Setup) { Task { await app.finish(setup) } }
}
