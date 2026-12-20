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
        VStack(alignment: .leading, spacing: Space.l) {
            if let today = model.today, today.isToday {
                session(today)
            } else if let next = model.today {
                rest(next)
            } else {
                Text("Nothing planned").font(.title.bold()).foregroundStyle(Palette.text)
                Text(Self.empty(model.needsResearch)).foregroundStyle(Palette.muted)
                questionRows
                Spacer()
            }
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.bg)
        .task(model.refresh)
    }

    @ViewBuilder func rest(_ next: TodaySession) -> some View {
        Eyebrow(text: "Today")
        Text(model.trainedToday ? "Done for today" : "Rest day").font(.title.bold()).foregroundStyle(Palette.text)
        Text(Self.next(next)).foregroundStyle(Palette.muted)
        questionRows
        Spacer()
        if next.canStart {
            Button(action: anyway(next)) {
                Text("Train anyway").font(.headline).frame(maxWidth: .infinity, minHeight: Target.standard)
            }
            .foregroundStyle(Palette.accent)
            .overlay(RoundedRectangle(cornerRadius: Radius.m).stroke(Palette.accent.opacity(0.5)))
        }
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
        Eyebrow(text: "Today")
        Text(today.plan.title).font(.title.bold()).foregroundStyle(Palette.text)
        HStack(spacing: Space.s) {
            Pill(text: "\(today.plan.minutes) min", tint: Palette.accent)
            PlaceMenu(plan: today.plan, day: today.day, places: model.setup.profile.locations, change: change)
        }
        Text("How do you feel?").font(.subheadline).foregroundStyle(Palette.muted)
        ChoiceRow(
            options: Readiness.allCases.map { ($0, Self.label($0)) }, selected: today.readiness, columns: 3,
            select: ready)
        if model.tracksCycle {
            periodRow
            cycleNotes
        }
        FitNote(plan: today.plan, change: change)
        PartsList(plan: today.plan, opened: model.opened, change: change)
        questionRows
        Button(today.plan.outside ? "Start warm-up" : "Start", action: begin(today))
            .buttonStyle(.large(enabled: today.canStart))
            .disabled(!today.canStart)
    }

    /// Rows asking the user something: volume, follow-ups, cycle, rehab steps, new pain, flares, unresearched goals.
    @ViewBuilder var questionRows: some View {
        if case .sets(let n) = model.volume {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(Self.why(n, model))
                    .foregroundStyle(Palette.muted)
                Text(FeedbackFlow.sets(n)).foregroundStyle(Palette.text)
                HStack(spacing: Space.s) {
                    Button("Apply", action: volume(apply: true)).target()
                    Button("Not now", action: volume(apply: false)).target().foregroundStyle(Palette.muted)
                }
            }
            .padding(Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface()
        }
        ForEach(model.followUps) { condition in
            card("\(TodayModel.area(condition)) since last session?") {
                ForEach(Trend.allCases, id: \.self) { trend in
                    Button(Self.label(trend), action: followUp(condition, trend))
                        .target()
                }
            }
        }
        if model.cycleSuggested, let weak = model.weakStretch {
            card(
                "You've felt weak in \(weak.text) in 3 of your last 4 cycles. Plan around it?", icon: "drop"
            ) {
                Button("Move deload", action: choose(.deload))
                    .target()
                Button("Ease those days", action: choose(.ease))
                    .target()
                Button("Not now", action: choose(nil))
                    .target().foregroundStyle(Palette.muted)
            }
        }
        if !model.cycleFlags.isEmpty {
            card(Self.text(model.cycleFlags), icon: "stethoscope") {
                Button("OK", action: answerFlags)
                    .target()
            }
        }
        ForEach(model.rehab) { suggestion in
            card(Self.text(suggestion)) {
                if suggestion.advice == .clinician {
                    Button("OK", action: rehab(suggestion, apply: false))
                        .target()
                } else {
                    Button("Apply", action: rehab(suggestion, apply: true))
                        .target()
                    Button("Not now", action: rehab(suggestion, apply: false))
                        .target().foregroundStyle(Palette.muted)
                }
            }
        }
        ForEach(model.newPains, id: \.self) { region in
            painRow(
                "\(TodayModel.area(region)) pain logged. Check it?",
                yes: ("Check", check(region, dismissed: false)), no: ("Not now", check(region, dismissed: true)))
        }
        ForEach(model.flareUps) { condition in
            painRow(
                "\(TodayModel.area(condition)) pain logged. Flaring up?",
                yes: ("Yes", answer(condition, flaring: true)), no: ("No", answer(condition, flaring: false)))
        }
        ForEach(model.flaring) { condition in
            painRow(
                "\(TodayModel.area(condition)) flare-up. Settled?",
                yes: ("Yes", answer(condition, flaring: false)), no: ("No", answer(condition, flaring: true)))
        }
        ForEach(model.needsResearch) { goal in
            Button(action: pick(goal)) {
                HStack(spacing: Space.m) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Palette.accent)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(verbatim: "Research \(goal.text)").foregroundStyle(Palette.text)
                        if let status = researchStatus(goal) { note(status).font(.footnote) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(Palette.muted)
                }
                .padding(.horizontal, Space.l)
                .frame(minHeight: Target.standard)
                .surface()
            }
        }
    }

    /// A one-line question about pain: an answer and a muted alternative.
    func painRow(
        _ text: String, yes: (title: String, action: () -> Void), no: (title: String, action: () -> Void)
    ) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: "bandage").foregroundStyle(Palette.rehab)
            Text(text).foregroundStyle(Palette.text)
            Spacer(minLength: 0)
            Button(yes.title, action: yes.action).frame(minWidth: Target.standard)
            Button(no.title, action: no.action).frame(minWidth: Target.standard)
                .foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, Space.l)
        .frame(minHeight: Target.standard)
        .surface()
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

    func card(_ text: String, icon: String = "bandage", @ViewBuilder buttons: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label(text, systemImage: icon).foregroundStyle(Palette.text)
            HStack(spacing: Space.s) { buttons() }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    static func label(_ trend: Trend) -> String {
        switch trend {
        case .better: "Better"
        case .same: "Same"
        case .worse: "Worse"
        }
    }

    static func text(_ suggestion: RehabSuggestion) -> String {
        let area = TodayModel.area(suggestion.condition)
        return switch suggestion.advice {
        case .advance: "\(area) rehab is going well. Move to the next phase?"
        case .stepBack: "\(area) pain is up. Step back a phase?"
        case .clinician: "\(area) isn't settling. See a physio or doctor before loading it more."
        }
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

    /// "Period started" until tapped; then heavy or not, and undo.
    @ViewBuilder var periodRow: some View {
        if let period = model.period {
            HStack(spacing: Space.s) {
                Label("Period logged", systemImage: "drop.fill").foregroundStyle(Palette.cycle)
                Spacer(minLength: 0)
                Toggle("Heavy", isOn: Binding(get: { period.heavy }, set: heavy)).toggleStyle(.button)
                    .frame(minHeight: Target.standard)
                Button("Undo", action: undoPeriod)
                    .target().foregroundStyle(Palette.muted)
            }
        } else {
            Button(action: periodStarted) {
                Label("Period started", systemImage: "drop").frame(maxWidth: .infinity, minHeight: Target.standard)
            }
            .foregroundStyle(Palette.cycle)
            .overlay(RoundedRectangle(cornerRadius: Radius.m).stroke(Palette.line))
        }
    }

    func periodStarted() { Task { await model.periodStarted() } }
    func undoPeriod() { Task { await model.undoPeriod() } }
    func answerFlags() { Task { await model.answerCycleFlags() } }
    func stopCycleChoice() { Task { await model.stopCycleChoice() } }
    func choose(_ choice: Cycle.Choice?) -> () -> Void { { Task { await model.choose(choice) } } }

    /// What her cycle pattern changes, and her strong stretch, shown under the period row.
    @ViewBuilder var cycleNotes: some View {
        if let cycle = model.setup.profile.cycle, let choice = cycle.choice, let weak = cycle.weak {
            HStack(spacing: Space.s) {
                Text(Self.text(choice, weak)).font(.subheadline).foregroundStyle(Palette.muted)
                Spacer(minLength: 0)
                Button("Stop", action: stopCycleChoice).target()
                    .foregroundStyle(Palette.muted)
            }
        }
        if let strong = model.strongStretch {
            Text("You usually feel strong in \(strong.text).").font(.subheadline).foregroundStyle(Palette.muted)
        }
    }

    static func text(_ choice: Cycle.Choice, _ weak: Stretch) -> String {
        switch choice {
        case .deload: "Deloads move to \(weak.text)."
        case .ease: "Lighter in \(weak.text)."
        }
    }

    func heavy(_ heavy: Bool) {
        Task { await model.period(heavy: heavy) }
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

struct Pill: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(tint)
            .padding(.horizontal, Space.m).padding(.vertical, Space.xs)
            .overlay(Capsule().stroke(tint.opacity(0.5)))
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
                        Text("Trimmed to your \(Profile.label(minutes: limit)).").foregroundStyle(Palette.muted)
                        Spacer()
                        Button("Keep it all", action: choose(.keep)).foregroundStyle(Palette.accent)
                            .frame(minHeight: Target.standard)
                    }
                } else {
                    Text("\(over) min over your \(Profile.label(minutes: limit)).").font(.headline)
                        .foregroundStyle(Palette.alert)
                    Text("Trimming drops sets, biggest first.").font(.subheadline).foregroundStyle(Palette.muted)
                    HStack(spacing: Space.s) {
                        Button("Trim to \(Profile.label(minutes: limit))", action: choose(.trim))
                            .buttonStyle(FillStyle(fill: Palette.accent, text: Palette.bg, radius: Radius.s))
                        Button("Keep \(Profile.label(minutes: limit + over))", action: choose(.keep))
                            .buttonStyle(FillStyle(fill: Palette.surface2, text: Palette.text, radius: Radius.s))
                    }
                }
            }
            .padding(Space.m)
            .surface()
        }
    }

    func choose(_ fit: Fit) -> () -> Void {
        { if let id = plan.session { change(.fit(id, fit)) } }
    }
}

/// A session's parts, one after the other, each with its minutes. Swipe a row to remove it; long-press for the rest.
struct PartsList: View {
    let plan: TodayPlan
    let opened: (UsageEvent) -> Void
    let change: (TodayPlan.Change) -> Void

    var body: some View {
        List {
            ForEach(Array(plan.parts.enumerated()), id: \.offset) { k, part in
                Section {
                    ForEach(Array(part.rows.enumerated()), id: \.offset) { _, row in
                        TodayRow(row: row, opened: opened, change: change, place: plan.place).listRowBackground(
                            Palette.surface)
                    }
                } header: {
                    HStack {
                        Text("\(k + 1) · " + Self.title(part.part)).tracking(1)
                        Spacer()
                        Text(part.minutes > 0 ? "\(part.minutes)m" : plan.outside ? "open" : "").monospacedDigit()
                    }
                    .font(.caption.weight(.semibold)).textCase(.uppercase)
                    .foregroundStyle(part.part == .strength ? Palette.accent : Palette.text)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    static func title(_ part: SessionPart) -> String {
        part == .strength ? "Strength & mobility" : "Climbing"
    }
}

/// One exercise: a dot for what it trains, its name, its dose. Tap for how to do it; every other action is in the
/// long-press menu; swipe removes.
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
            Circle().fill(Self.tint(row.kind)).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    if row.kind == .care {
                        Image(systemName: "bandage").foregroundStyle(Palette.rehab).accessibilityLabel("Care")
                    }
                    Text(row.inRest ? "In rest · \(row.name)" : row.name).foregroundStyle(Palette.text)
                }
                if !row.detail.isEmpty {
                    Text(row.detail).font(.footnote).foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: Space.s)
            Text([row.dose, row.load].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.muted)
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
