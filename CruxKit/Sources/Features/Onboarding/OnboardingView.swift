import Domain
import SwiftUI

/// Onboarding pages: a progress bar, one question, chips, then Next (or Finish).
public struct OnboardingView: View {
    @Bindable var model: Onboarding
    @Environment(\.calendar) var calendar
    let done: (Setup) -> Void
    /// Editing only: leaves without saving.
    let cancel: (() -> Void)?

    public init(model: Onboarding, done: @escaping (Setup) -> Void, cancel: (() -> Void)? = nil) {
        self.model = model
        self.done = done
        self.cancel = cancel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(spacing: Space.s) {
                if model.page != .goal {
                    iconButton("Previous page", "chevron.left", run: model.back).padding(.leading, -Space.m)
                } else if let cancel {
                    iconButton("Cancel", "xmark", run: cancel).padding(.leading, -Space.m)
                } else {
                    Wordmark().padding(.trailing, Space.m)
                }
                ProgressView(value: Double(model.page.rawValue + 1), total: Double(Onboarding.Page.allCases.count))
                    .tint(Palette.accent)
            }
            .frame(minHeight: Target.standard)
            .foregroundStyle(Palette.muted)
            Text(Self.title(model.page)).screenTitle()
            ScrollView { page.frame(maxWidth: .infinity, alignment: .leading) }.scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                // The goal pages end in a text field; it must stay above the keyboard.
                .defaultScrollAnchor([.goal, .side].contains(model.page) ? .bottom : nil, for: .sizeChanges)
                .scrollDismissesKeyboard(.interactively)
            if model.unsaved { SaveFailed() }
            // A pain's questions end by themselves; the last answer must not hide behind this.
            if model.area == nil {
                Button(model.isLast ? (model.isEditing ? "Save" : "Finish") : "Next", action: primary)
                    .buttonStyle(.primary)
                    .disabled(!model.canAdvance)
            }
        }
        .padding(Space.xl)
        .background(Palette.bg)
    }

    func primary() { primary(now: .now) }

    func primary(now: Date) {
        if model.isLast { done(model.finish(now: now)) } else { model.next() }
    }

    @ViewBuilder var page: some View {
        switch model.page {
        case .goal:
            VStack(alignment: .leading, spacing: Space.l) {
                ChoiceRow(
                    options: model.broadChoices.map { ($0, $0.title) }, selected: model.broad, columns: 1,
                    select: model.pick)
                TextField("something else", text: $model.goalText)
                    .field()
                if !model.goalText.isEmpty {
                    if model.suggestions.isEmpty {
                        Text("Nothing bundled fits; Crux will research it.").font(.crux(.subheadline))
                            .foregroundStyle(Palette.muted)
                    } else {
                        ChoiceRow(
                            options: model.suggestions.map { ($0.id, $0.goal) }, selected: model.goalID, columns: 1,
                            select: model.pick(goal:))
                    }
                }
            }
        case .side:
            VStack(alignment: .leading, spacing: Space.l) {
                Text("Optional. Added around the main goal.").font(.crux(.subheadline)).foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: model.sideChoices.map { ($0, $0.title) }, selected: model.sides, columns: 1,
                    select: model.toggle(side:))
                ForEach(model.typedSides, id: \.self) { text in
                    removable(text, detail: "Researched later", remove: drop(side: text))
                    if BodyArea(painIn: text) != nil {
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text("Sounds like a pain. Add it to pains so training works around it.")
                                .foregroundStyle(Palette.rehab)
                            Button("Add to pains", action: move(text)).buttonStyle(.pill(Palette.rehab))
                        }
                    }
                }
                HStack(spacing: Space.s) {
                    TextField("something else, like surf pop-ups", text: $model.sideText)
                        .onSubmit(model.addSide)
                        .field()
                    iconButton("Add side goal", "plus.circle.fill", run: model.addSide)
                        .foregroundStyle(Palette.accent)
                }
            }
        case .conditions:
            conditions
        case .you:
            you
        case .days:
            VStack(alignment: .leading, spacing: Space.xl) {
                ChoiceRow(
                    options: Weekday.allCases.map { ($0, $0.short) }, selected: model.days, columns: 4,
                    select: model.toggle(_:))
                if !model.days.isEmpty {
                    section("Light days", footnote: "Core, mobility and care only: no climbing or finger work.") {
                        ChoiceRow(
                            options: model.days.sorted().map { ($0, $0.short) }, selected: model.lightDays,
                            tint: Palette.rest, columns: 4, select: model.toggle(light:))
                    }
                    section("Usual start", footnote: "For reminders and your calendar.") {
                        ForEach(model.days.sorted(), id: \.self) { day in
                            DatePicker(
                                day.name, selection: startBinding(day), displayedComponents: .hourAndMinute
                            )
                            .tint(Palette.accent)
                            .target()
                        }
                    }
                }
            }
        case .minutes:
            VStack(alignment: .leading, spacing: Space.xl) {
                ChoiceRow(
                    options: Onboarding.minuteChoices.map { ($0, Profile.label(minutes: $0)) },
                    selected: model.minutes, columns: 3, select: model.choose(minutes:))
                section("Order", footnote: "Strength is fingers, lifts and mobility; climbing comes before or after.") {
                    ChoiceRow(
                        options: [(false, "Strength first"), (true, "Climbing first")], selected: model.climbFirst,
                        columns: 2, select: model.choose(climbFirst:))
                }
                if !model.lightDays.isEmpty {
                    section("Light days") {
                        ChoiceRow(
                            options: Onboarding.lightMinuteChoices.map { ($0, Profile.label(minutes: $0)) },
                            selected: model.lightMinutes, tint: Palette.rest, columns: 3,
                            select: model.choose(lightMinutes:))
                    }
                }
            }
        case .peak:
            VStack(alignment: .leading, spacing: Space.l) {
                ChoiceRow(
                    options: [(false, "Open-ended"), (true, "By a date")], selected: model.peak != nil, columns: 2,
                    select: model.choose(peaking:))
                if model.peak != nil {
                    DatePicker(
                        "Peak", selection: Binding(get: peakDate, set: model.choose(peak:)),
                        in: model.peakRange, displayedComponents: .date
                    )
                    .datePickerStyle(.graphical).tint(Palette.accent)
                    Text("The plan's blocks stretch or shrink to peak then.").font(.crux(.subheadline))
                        .foregroundStyle(Palette.muted)
                }
            }
        case .places:
            VStack(alignment: .leading, spacing: Space.l) {
                Text("The first is where sessions are built for; change it any time on Today.")
                    .font(.crux(.subheadline)).foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: model.placeOptions.map { ($0, $0) }, selected: Set(model.places), columns: 2,
                    select: model.toggle(place:))
            }
        case .equipment:
            VStack(alignment: .leading, spacing: Space.xl) {
                Text("Tick what each place has. Household items are assumed. Change it any time with Edit plan.")
                    .font(.crux(.subheadline)).foregroundStyle(Palette.muted)
                ForEach(model.places, id: \.self) { place in
                    section(place) {
                        ChoiceRow(
                            options: Equipment.checklist(for: place).map { ($0, Equipment.label($0)) },
                            selected: model.equipment(at: place), columns: 2, select: model.toggler(at: place))
                    }
                }
            }
        }
    }

    /// Optional answers sit last; period tracking opens its own questions.
    var you: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            section("Experience") {
                ChoiceRow(
                    options: Experience.allCases.map { ($0, Self.label($0)) }, selected: model.experience, columns: 3,
                    select: model.choose)
            }
            section("Age") {
                ChoiceRow(
                    options: AgeBand.allCases.map { ($0, Self.label($0)) }, selected: model.ageBand, columns: 2,
                    select: model.choose)
            }
            section("Trained regularly in the last 3 months?") {
                ChoiceRow(
                    options: [(false, "Yes"), (true, "No")], selected: model.detrained, columns: 2,
                    select: model.choose(detrained:))
            }
            section(
                "Track your period?",
                footnote: "Optional. Stays on this phone, never sent to AI. Flags reasons to see a clinician."
            ) {
                ChoiceRow(
                    options: [(false, "No"), (true, "Yes")], selected: model.cycle != nil,
                    tint: Palette.cycle, columns: 2,
                    select: model.track(cycle:))
            }
            if let hormonal = model.cycle {
                section("Hormonal contraception?") {
                    ChoiceRow(
                        options: [(false, "No"), (true, "Yes")], selected: hormonal, tint: Palette.cycle,
                        columns: 2,
                        select: model.choose(cycle:))
                }
            }
            if model.asksLastPeriod { lastPeriod }
            section("Body weight", footnote: "Optional, stays on this phone. Sizes how much added weight changes.") {
                HStack(spacing: Space.s) {
                    Adjuster(
                        title: "Body weight", value: model.weightKg.map { Format.number($0) + " kg" } ?? "Not set",
                        down: weight(up: false), up: weight(up: true))
                    if model.weightKg != nil {
                        iconButton("Clear body weight", "xmark.circle", run: model.clearWeight)
                            .foregroundStyle(Palette.muted)
                    }
                }
            }
        }
    }

    /// Starts the cycle at once, rather than from the next period.
    var lastPeriod: some View {
        section("When did your last period start?", footnote: "With a day, Crux asks about the next one when it's due.")
        {
            ChoiceRow(
                options: [(false, "Not sure"), (true, "Pick a day")], selected: model.lastPeriod != nil,
                tint: Palette.cycle, columns: 2,
                select: model.choose(knowsLastPeriod:))
            if let day = model.lastPeriod {
                DatePicker(
                    "Started", selection: Binding(get: { day }, set: model.choose(lastPeriod:)),
                    in: model.lastPeriodRange, displayedComponents: .date
                )
                .tint(Palette.cycle).foregroundStyle(Palette.text).target()
            }
        }
    }

    /// A question or group: its title and note sit close to its answers, groups sit apart.
    func section(_ title: String, footnote: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).heading()
            content()
            if let footnote { note(footnote).font(.crux(.footnote)) }
        }
    }

    /// Pains added so far, then the triage for a new one: area, its questions, then red flags and impact.
    @ViewBuilder var conditions: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            ForEach(model.ailments, id: \.goal) { ailment in
                removable(
                    ailment.goal,
                    detail: ailment.needsProfessional ? "See a professional first" : Self.detail(ailment),
                    alert: ailment.needsProfessional, remove: remove(ailment.goal))
            }
            if let area = model.area {
                HStack {
                    Text(area.title).heading()
                    Spacer()
                    iconButton("Cancel", "xmark", run: model.cancelTriage).foregroundStyle(Palette.muted)
                }
                if case .describe(let prompt) = model.question {
                    Text(prompt).foregroundStyle(Palette.muted)
                    HStack(spacing: Space.s) {
                        TextField("Sore ribs after a fall", text: $model.painText)
                            .onSubmit(model.describePain)
                            .field()
                        iconButton("Add pain", "plus.circle.fill", run: model.describePain)
                            .foregroundStyle(Palette.rehab)
                    }
                } else if case .ask(let text, let answers) = model.question {
                    Text(text).foregroundStyle(Palette.muted)
                    ChoiceRow(
                        options: answers.map { ($0, $0.label) }, selected: nil, tint: Palette.rehab, columns: 1,
                        select: model.answer)
                } else if let resolved = model.resolved {
                    Text(resolved).foregroundStyle(Palette.text)
                    if area.sided {
                        ChoiceRow(
                            options: Side.allCases.map { ($0, $0.rawValue.capitalized) }, selected: model.side,
                            tint: Palette.rehab, columns: 3, select: model.choose(side:))
                    }
                    Text("Any of these?").heading()
                    ChoiceRow(
                        options: area.redFlags.map { ($0, $0.title) }, selected: model.flags, tint: Palette.alert,
                        columns: 2, select: model.toggle(flag:))
                    Text("How does it affect training?").heading()
                    ChoiceRow(
                        options: PainImpact.allCases.map { ($0, $0.title) }, selected: nil, tint: Palette.rehab,
                        columns: 1, select: model.choose(impact:))
                }
            } else {
                Text(model.ailments.isEmpty ? "Tap where, or skip." : "Anything else?").font(.crux(.subheadline))
                    .foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: BodyArea.allCases.map { ($0, $0.title) }, selected: nil, tint: Palette.rehab,
                    columns: 2, select: model.pick(area:))
            }
        }
    }

    /// A picked item with its detail line and an icon button that removes it.
    func removable(_ title: String, detail: String, alert: Bool = false, remove: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).foregroundStyle(Palette.text)
                Text(detail).font(.crux(.subheadline)).foregroundStyle(alert ? Palette.alert : Palette.muted)
            }
            Spacer()
            iconButton("Remove \(title)", "xmark", run: remove).foregroundStyle(Palette.muted)
        }
        .padding(.leading, Space.l).padding(.vertical, Space.s)
        .surface()
    }

    /// "Left · Long-term, I train around it".
    static func detail(_ ailment: Ailment) -> String {
        (ailment.side == .both ? "" : ailment.side.rawValue.capitalized + " · ") + ailment.impact.title
    }

    func move(_ text: String) -> () -> Void {
        { model.moveToPains(text) }
    }

    func drop(side text: String) -> () -> Void {
        { model.removeSide(text) }
    }

    func remove(_ goal: String) -> () -> Void {
        { model.remove(ailment: goal) }
    }

    func peakDate() -> Date { model.peak ?? model.now() }

    /// `day`'s usual start as a time today, for the picker; picking stores it as minutes after midnight.
    func startBinding(_ day: Weekday) -> Binding<Date> {
        Binding(
            get: { calendar.date(minutes: model.start(on: day), on: model.now()) },
            set: { model.choose(start: calendar.minutes(of: $0), on: day) })
    }

    static func title(_ page: Onboarding.Page) -> String {
        switch page {
        case .goal: "What's the goal?"
        case .side: "Anything else to work on?"
        case .conditions: "Anything hurt?"
        case .you: "About you"
        case .days: "Which days?"
        case .minutes: "How long per session?"
        case .peak: "Peak for a date?"
        case .places: "Where do you train?"
        case .equipment: "What's there?"
        }
    }

    func weight(up: Bool) -> () -> Void { { model.adjustWeight(up: up) } }

    static func label(_ e: Experience) -> String {
        switch e {
        case .new: "New"
        case .intermediate: "Some years"
        case .advanced: "Advanced"
        }
    }

    static func label(_ a: AgeBand) -> String {
        switch a {
        case .under18: "Under 18"
        case .adult: "18–39"
        case .over40: "40–54"
        case .over55: "55+"
        }
    }

}
