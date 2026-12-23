import Domain
import SwiftUI

/// Today (design 2): today's session before it starts. One action: Start. The location pill changes where sessions
/// are built for. With nothing planned today it says rest (or done), names the next session and offers it anyway.
public struct TodayView: View {
    let model: TodayModel
    let start: (TodaySession) -> Void
    let research: (Goal) -> Void
    /// A running or finished research run's line for a goal.
    let researchStatus: (Goal) -> String?
    /// Opens the pain questions for a region.
    let triage: ((Region) -> Void)?

    public init(
        model: TodayModel, start: @escaping (TodaySession) -> Void, research: @escaping (Goal) -> Void,
        researchStatus: @escaping (Goal) -> String? = { _ in nil }, triage: ((Region) -> Void)? = nil
    ) {
        self.model = model
        self.start = start
        self.research = research
        self.researchStatus = researchStatus
        self.triage = triage
    }

    public var body: some View {
        List {
            content.listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: Space.s, leading: 0, bottom: Space.s, trailing: 0))
        }
        .crux()
        .bottomBar { action }
        .background(Palette.bg)
        .task(model.refresh)
    }

    /// Today's session, else rest and the next one, else what's missing.
    @ViewBuilder var content: some View {
        if let today = model.today, today.isToday {
            session(today)
        } else if let next = model.today {
            rest(next)
        } else {
            Text("Nothing planned").screenTitle()
            note(Self.empty(model.needsResearch))
            cycle
            questionRows
        }
    }

    /// The one action: start, or on a rest day train anyway, which stays second to resting.
    @ViewBuilder var action: some View {
        if let next = model.today, !next.isToday, next.canStart {
            Button("Train anyway", action: anyway(next)).buttonStyle(.secondary)
        } else if let today = model.today, today.isToday {
            Button(today.plan.outside ? "Start warm-up" : "Start", action: begin(today))
                .buttonStyle(.primary)
                .disabled(!today.canStart)
        }
    }

    @ViewBuilder func rest(_ next: TodaySession) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Eyebrow(text: "Today")
            Text(model.trainedToday ? "Done for today" : "Rest day").screenTitle()
            note(Self.next(next))
        }
        Mark().padding(.vertical, Space.xl).frame(maxWidth: 220)
        cycle
        questionRows
    }

    /// "Next: Wednesday · Finger strength, 60 min".
    static func next(_ session: TodaySession) -> String {
        "Next: \(session.date.formatted(.dateTime.weekday(.wide))) · \(session.plan.title), \(session.plan.minutes) min"
    }

    func anyway(_ next: TodaySession) -> () -> Void {
        {
            model.trainAnyway()
            start(next)
        }
    }

    @ViewBuilder func session(_ today: TodaySession) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Eyebrow(text: "Today · \(today.date.formatted(.dateTime.weekday(.abbreviated).day().month()))")
            Text(today.plan.title).screenTitle()
            HStack(spacing: Space.s) {
                Pill(text: "\(today.plan.minutes) min", tint: Palette.accent)
                PlaceMenu(plan: today.plan, day: today.day, places: model.setup.profile.locations, change: change)
            }
        }
        VStack(alignment: .leading, spacing: Space.s) {
            Text("How do you feel?").heading()
            ChoiceRow(
                options: Readiness.allCases.map { ($0, Self.label($0)) }, selected: today.readiness, columns: 3,
                select: ready)
        }
        questionRows
        FitNote(plan: today.plan, change: change)
        PartSections(plan: today.plan, opened: model.opened, change: change)
        cycle
    }

    /// Rows asking the user something: volume, follow-ups, cycle, rehab steps, new pain, flares, unresearched goals.
    @ViewBuilder var questionRows: some View {
        if case .sets(let n) = model.volume {
            QuestionCard(
                text: "\(Self.why(n, model)) \(FeedbackFlow.sets(n))?", icon: "slider.horizontal.3",
                tint: Palette.accent
            ) {
                Button("Apply", action: volume(apply: true)).buttonStyle(.pill())
                Button("Not now", action: volume(apply: false)).buttonStyle(.plainPill)
            }
        }
        ForEach(model.followUps) { condition in
            if model.healing == condition.id {
                pain("\(model.area(of: condition)) healed? Its limits end and light care stays.") {
                    Button("Yes, healed", action: healed(condition, sure: true)).buttonStyle(.pill(Palette.rehab))
                    Button("Not yet", action: healed(condition, sure: false)).buttonStyle(.plainPill)
                }
            } else {
                pain("\(model.area(of: condition)) since last session?") {
                    TrendAnswers(condition: condition, pick: followUp)
                    Button("Healed", action: askHealed(condition)).buttonStyle(.plainPill)
                }
            }
        }
        if model.cycleSuggested, let weak = model.weakStretch {
            QuestionCard(
                text: "You've felt weak in \(weak.text) in 3 of your last 4 cycles. Plan around it?", icon: "drop",
                tint: Palette.cycle
            ) {
                Button("Move deload", action: choose(.deload)).buttonStyle(.pill(Palette.cycle))
                Button("Ease those days", action: choose(.ease)).buttonStyle(.pill(Palette.cycle))
                Button("Not now", action: choose(nil)).buttonStyle(.plainPill)
            }
        }
        if !model.cycleFlags.isEmpty {
            QuestionCard(text: Self.text(model.cycleFlags), icon: "stethoscope", tint: Palette.alert) {
                Button("OK", action: answerFlags).buttonStyle(.plainPill)
            }
        }
        ForEach(model.rehab) { suggestion in
            pain(Self.text(suggestion.advice, area: model.area(of: suggestion.condition))) {
                if suggestion.advice == .clinician {
                    Button("OK", action: rehab(suggestion, apply: false)).buttonStyle(.plainPill)
                } else {
                    Button("Apply", action: rehab(suggestion, apply: true)).buttonStyle(.pill(Palette.rehab))
                    Button("Not now", action: rehab(suggestion, apply: false)).buttonStyle(.plainPill)
                }
            }
        }
        ForEach(model.newPains, id: \.self) { region in
            pain("\(TodayModel.area(region)) pain logged. Check it?") {
                Button("Check", action: check(region, dismissed: false)).buttonStyle(.pill(Palette.rehab))
                Button("Not now", action: check(region, dismissed: true)).buttonStyle(.plainPill)
            }
        }
        ForEach(model.flareUps) { condition in
            pain("\(model.area(of: condition)) pain logged. Flaring up?") {
                Button("Yes", action: answer(condition, flaring: true)).buttonStyle(.pill(Palette.rehab))
                Button("No", action: answer(condition, flaring: false)).buttonStyle(.plainPill)
            }
        }
        ForEach(model.flaring) { condition in
            pain("\(model.area(of: condition)) flare-up. Settled?") {
                Button("Yes", action: answer(condition, flaring: false)).buttonStyle(.pill(Palette.rehab))
                Button("No", action: answer(condition, flaring: true)).buttonStyle(.plainPill)
            }
        }
        ForEach(model.needsResearch) { goal in
            Button(action: pick(goal)) {
                HStack(spacing: Space.m) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Palette.accent)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(verbatim: "Research \(goal.text)").foregroundStyle(Palette.text)
                        if let status = researchStatus(goal) { note(status).font(.crux(.footnote)) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(Palette.muted)
                }
                .panel()
            }
            .buttonStyle(.plain)
        }
    }

    /// A question about a pain.
    func pain(_ text: String, @ViewBuilder answers: () -> some View) -> some View {
        QuestionCard(text: text, icon: "bandage", tint: Palette.rehab, answers: answers)
    }

    func answer(_ condition: Condition, flaring: Bool) -> () -> Void {
        { Task { await model.answer(condition.id, flaring: flaring) } }
    }

    func check(_ region: Region, dismissed: Bool) -> () -> Void {
        {
            Task {
                await model.check(pain: region, dismissed: dismissed)
                if !dismissed { triage?(region) }
            }
        }
    }

    static func label(_ trend: Trend) -> String {
        switch trend {
        case .better: "Better"
        case .same: "Same"
        case .worse: "Worse"
        }
    }

    static func text(_ advice: RehabAdvice, area: String) -> String {
        switch advice {
        case .advance: "\(area) rehab is going well. Move to the next phase?"
        case .stepBack: "\(area) pain is up. Step back a phase?"
        case .clinician: "\(area) isn't settling. See a physio or doctor before loading it more."
        }
    }

    func askHealed(_ condition: Condition) -> () -> Void {
        { Task { await model.askHealed(condition.id) } }
    }

    func healed(_ condition: Condition, sure: Bool) -> () -> Void {
        { Task { await model.healed(condition.id, sure: sure) } }
    }

    func followUp(_ condition: Condition, _ trend: Trend) -> () -> Void {
        { Task { await model.followUp(condition.id, trend) } }
    }

    func rehab(_ suggestion: RehabSuggestion, apply: Bool) -> () -> Void {
        { Task { await model.answer(suggestion, apply: apply) } }
    }

    static func why(_ n: Int, _ model: TodayModel) -> String {
        if let region = model.spikes.first {
            return "This week has a lot more \(TodayModel.area(region).lowercased()) work than your last few weeks."
        }
        return n < model.setup.sets ? "Two sessions felt like too much." : "Two sessions left you wanting more."
    }

    func volume(apply: Bool) -> () -> Void {
        { Task { await model.answerVolume(apply: apply) } }
    }

    static func text(_ flags: [CycleFlag]) -> String {
        flags.map {
            switch $0 {
            case .missed:
                "No period logged for 3 months. That can mean too little energy for your training (REDs). "
                    + "Worth seeing a clinician."
            case .heavy: "Heavy periods can lower iron. Worth asking a clinician about a ferritin test."
            }
        }.joined(separator: " ")
    }

    func ready(_ readiness: Readiness) {
        Task { await model.ready(readiness) }
    }

    static func label(_ readiness: Readiness) -> String {
        switch readiness {
        case .weak: "Weak"
        case .normal: "Normal"
        case .strong: "Strong"
        }
    }

    func pick(_ goal: Goal) -> () -> Void {
        { research(goal) }
    }

    func begin(_ today: TodaySession) -> () -> Void {
        { start(today) }
    }

    func change(_ change: TodayPlan.Change) {
        Task { await model.change(change) }
    }

    static func empty(_ research: [Goal]) -> String {
        research.isEmpty
            ? "Your plan has no more sessions."
            : "Research your goal to add it to the plan."
    }
}

/// A session over the user's length: what it costs, and trim or keep, kept for that session.
struct FitNote: View {
    let plan: TodayPlan
    let change: (TodayPlan.Change) -> Void

    var body: some View {
        if let over = plan.over, let limit = plan.limit {
            VStack(alignment: .leading, spacing: Space.s) {
                if plan.fit == .trim {
                    HStack {
                        note("Trimmed to your \(Profile.label(minutes: limit)).")
                        Spacer()
                        Button("Keep it all", action: choose(.keep)).buttonStyle(.plainPill)
                    }
                } else {
                    Text("\(over) min over your \(Profile.label(minutes: limit)).").font(.crux(.headline, .demi))
                        .foregroundStyle(Palette.text)
                    Text("Trimming drops sets, biggest first.").font(.crux(.subheadline)).foregroundStyle(Palette.muted)
                    Answers {
                        Button("Trim to \(Profile.label(minutes: limit))", action: choose(.trim))
                            .buttonStyle(.pill())
                        Button("Keep \(Profile.label(minutes: limit + over))", action: choose(.keep))
                            .buttonStyle(.plainPill)
                    }
                }
            }
            .panel()
        }
    }

    func choose(_ fit: Fit) -> () -> Void {
        { if let id = plan.session { change(.fit(id, fit)) } }
    }
}

/// How a pain has gone since the last session.
struct TrendAnswers: View {
    let condition: Condition
    let pick: (Condition, Trend) -> () -> Void

    var body: some View {
        ForEach(Trend.allCases, id: \.self) { trend in
            Button(TodayView.label(trend), action: pick(condition, trend)).buttonStyle(.pill(Palette.rehab))
        }
    }
}

/// A session's parts as list sections, each with its minutes. Swipe a row to remove it; long-press for the rest.
struct PartSections: View {
    let plan: TodayPlan
    let opened: (UsageEvent) -> Void
    let change: (TodayPlan.Change) -> Void

    var body: some View {
        ForEach(Array(plan.parts.enumerated()), id: \.offset) { k, part in
            Section {
                ForEach(Array(part.rows.enumerated()), id: \.offset) { _, row in
                    TodayRow(row: row, opened: opened, change: change, place: plan.place)
                        .listRowBackground(Palette.surface).listRowSeparatorTint(Palette.line)
                        .listRowInsets(EdgeInsets(top: 0, leading: Space.l, bottom: 0, trailing: Space.l))
                }
            } header: {
                HStack {
                    Eyebrow(
                        text: "\(k + 1) · " + Self.title(part.part),
                        tint: part.part == .strength ? Palette.accent : Palette.text)
                    Spacer()
                    Eyebrow(
                        text: part.minutes > 0 ? "\(part.minutes) min" : plan.outside ? "open" : "", tint: Palette.muted
                    )
                }
            }
        }
    }

    static func title(_ part: SessionPart) -> String {
        part == .strength ? "Strength & mobility" : "Climbing"
    }
}

/// One exercise: a dot for what it trains (a bandage for care), its name, its dose. Tap for how to do it; every other
/// action is in the long-press menu; swipe removes.
struct TodayRow: View {
    let row: TodayPlan.Row
    let opened: (UsageEvent) -> Void
    let change: (TodayPlan.Change) -> Void
    /// The place the row is built for, so "No X here" changes that place.
    var place: Location.ID? = nil
    @State var playing = false
    @State var showing = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Group {
                if row.kind == .care {
                    Image(systemName: "bandage").font(.footnote).foregroundStyle(Palette.rehab)
                        .accessibilityLabel("Care")
                } else {
                    Circle().fill(Self.tint(row.kind)).frame(width: 8, height: 8)
                }
            }
            .frame(width: 20)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(row.name).foregroundStyle(Palette.text)
                if row.inRest {
                    Text("In rest").font(.crux(.footnote)).textCase(.lowercase).foregroundStyle(Palette.muted)
                }
                if !row.detail.isEmpty {
                    Text(row.detail).font(.crux(.footnote)).foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: Space.s)
            Text([row.dose, row.load].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.crux(.subheadline)).foregroundStyle(Palette.muted)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityActions(menu)
        .padding(.vertical, Space.s)
        .frame(minHeight: Target.standard)
        .contentShape(Rectangle())
        .onTapGesture(perform: show)
        .accessibilityAddTraits(tappable ? .isButton : [])
        .sheet(isPresented: $playing, content: player)
        .sheet(isPresented: $showing, content: sheet)
        .contextMenu(menuItems: menu)
        .swipeActions(edge: .trailing, allowsFullSwipe: true, content: swipe)
    }

    /// Lime for lifts and fingers, teal for prehab and mobility, white for climbing.
    static func tint(_ kind: TodayPlan.Kind) -> Color {
        switch kind {
        case .strength: Palette.accent
        case .care: Palette.rehab
        case .climbing: Palette.text
        }
    }

    @ViewBuilder func swipe() -> some View {
        if row.slot != nil {
            Button("Remove", role: .destructive, action: remove).tint(Palette.alert)
        }
    }

    /// Cues or a video to show.
    var tappable: Bool { !howTo.isEmpty }

    var howTo: HowTo { HowTo(name: row.name, cues: row.cues, video: row.video) }

    func play() {
        playing = true
        opened(.videoOpened)
    }

    func show() {
        guard tappable else { return }
        showing = true
        opened(.cuesOpened)
    }

    func options() -> some View {
        ForEach(row.swaps, id: \.to) { Button($0.name, action: exchange($0)) }
    }

    /// Swaps the slot for the rest of the plan.
    func exchange(_ swap: TodayPlan.Swap) -> () -> Void {
        { change(.swap(swap)) }
    }

    /// Takes the slot out of the plan; the Plan tab can restore it.
    func remove() {
        if let slot = row.slot { change(.remove(slot: slot)) }
    }

    func lack(_ item: Equipment) -> () -> Void {
        { change(.lacks(item, at: place)) }
    }

    @ViewBuilder func menu() -> some View {
        if !row.cues.isEmpty {
            Button("How to", systemImage: "list.bullet", action: show)
        }
        if row.video != nil {
            Button("Watch video", systemImage: "play.circle", action: play)
        }
        if !row.swaps.isEmpty {
            Menu("Swap", systemImage: "arrow.triangle.2.circlepath", content: options)
        }
        ForEach(row.needs, id: \.self) { item in
            Button("No \(Equipment.label(item).lowercased()) here", systemImage: "xmark.circle", action: lack(item))
        }
        if row.slot != nil {
            Button("Remove from plan", systemImage: "minus.circle", role: .destructive, action: remove)
        }
    }

    func player() -> VideoSheet { VideoSheet(url: row.video) }

    func sheet() -> ExerciseSheet { ExerciseSheet(howTo: howTo, opened: opened) }
}

extension View {
    /// A list on Crux's background, its sections as raised panels.
    func crux() -> some View {
        #if os(iOS)
            listStyle(.insetGrouped).scrollContentBackground(.hidden).listSectionSpacing(Space.l)
                .contentMargins(.horizontal, Space.xl, for: .scrollContent).scrollIndicators(.hidden)
        #else
            scrollContentBackground(.hidden)
        #endif
    }
}
