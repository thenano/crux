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
            HStack {
                if model.page != .goal {
                    Button("Previous page", systemImage: "chevron.left", action: model.back).labelStyle(.iconOnly)
                        .target()
                } else if let cancel {
                    Button("Cancel", systemImage: "xmark", action: cancel).labelStyle(.iconOnly)
                        .target()
                }
                ProgressView(value: Double(model.page.rawValue + 1), total: Double(Onboarding.Page.allCases.count))
                    .tint(Palette.accent)
            }
            .foregroundStyle(Palette.muted)
            Text(Self.title(model.page)).font(.title.bold()).foregroundStyle(Palette.text)
            ScrollView { page.frame(maxWidth: .infinity, alignment: .leading) }
            Button(model.isLast ? (model.isEditing ? "Save" : "Finish") : "Next", action: primary)
                .buttonStyle(.large(enabled: model.canAdvance))
                .disabled(!model.canAdvance)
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
                TextField("Something else", text: $model.goalText)
                    .field()
                if !model.goalText.isEmpty {
                    if model.suggestions.isEmpty {
                        Text("Nothing bundled fits; Crux will research it.").font(.subheadline)
                            .foregroundStyle(Palette.muted)
                    } else {
                        ChoiceRow(
                            options: model.suggestions.map { ($0.id, $0.goal) }, selected: model.goalID, columns: 1,
                            select: model.pick(goal:))
                    }
                }
            }
        case .side:
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Optional. Added around the main goal.").font(.subheadline).foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: model.sideChoices.map { ($0, $0.title) }, selected: model.sides, columns: 1,
                    select: model.toggle(side:))
                ForEach(model.typedSides, id: \.self) { text in
                    removable(text, detail: "Researched later", remove: drop(side: text))
                    if BodyArea(painIn: text) != nil {
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text("Sounds like a pain. Add it to pains so training works around it.")
                                .foregroundStyle(Palette.rehab)
                            secondaryButton("Add to pains", run: move(text))
                        }
                    }
                }
                HStack(spacing: Space.s) {
                    TextField("Something else, like surf pop-ups", text: $model.sideText)
                        .onSubmit(model.addSide)
                        .field()
                    Button("Add side goal", systemImage: "plus.circle.fill", action: model.addSide)
                        .labelStyle(.iconOnly).font(.title2).foregroundStyle(Palette.accent).target()
                }
            }
        case .conditions:
            conditions
        case .you:
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Experience").font(.headline).foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: Experience.allCases.map { ($0, Self.label($0)) }, selected: model.experience, columns: 3,
                    select: model.choose)
                Text("Age").font(.headline).foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: AgeBand.allCases.map { ($0, Self.label($0)) }, selected: model.ageBand, columns: 4,
                    select: model.choose)
                Text("Trained regularly in the last 3 months?").font(.headline).foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: [(false, "Yes"), (true, "No")], selected: model.detrained, columns: 2,
                    select: model.choose(detrained:))
                Text("Track your period?").font(.headline).foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: [(false, "No"), (true, "Yes")], selected: model.cycle != nil, columns: 2,
                    select: model.track(cycle:))
                if let hormonal = model.cycle {
                    Text("Hormonal contraception?").font(.headline).foregroundStyle(Palette.muted)
                    ChoiceRow(
                        options: [(false, "No"), (true, "Yes")], selected: hormonal, columns: 2,
                        select: model.choose(cycle:))
                }
                Text("Optional. Stays on this phone, never sent to AI. Flags reasons to see a clinician.")
                    .font(.footnote).foregroundStyle(Palette.muted)
                Text("Body weight").font(.headline).foregroundStyle(Palette.muted)
                HStack(spacing: Space.s) {
                    Adjuster(
                        title: "Body weight", value: model.weightKg.map { Format.number($0) + " kg" } ?? "Not set",
                        down: weight(up: false), up: weight(up: true))
                    if model.weightKg != nil {
                        Button("Clear body weight", systemImage: "xmark.circle", action: model.clearWeight)
                            .labelStyle(.iconOnly).foregroundStyle(Palette.muted).target()
                    }
                }
                note("Optional, stays on this phone. Sizes how much added weight changes.").font(.footnote)
            }
        case .days:
            VStack(alignment: .leading, spacing: Space.m) {
                ChoiceRow(
                    options: Weekday.allCases.map { ($0, $0.short) }, selected: model.days, columns: 4,
                    select: model.toggle(_:))
                if !model.days.isEmpty {
                    Text("Light days").font(.headline).foregroundStyle(Palette.muted)
                    ChoiceRow(
                        options: model.days.sorted().map { ($0, $0.short) }, selected: model.lightDays,
                        tint: Palette.rest, columns: 4, select: model.toggle(light:))
                    Text("Core, mobility and care only: no climbing or finger work.")
                        .font(.footnote).foregroundStyle(Palette.muted)
                    Text("Usual start").font(.headline).foregroundStyle(Palette.muted)
                    ForEach(model.days.sorted(), id: \.self) { day in
                        DatePicker(
                            day.name, selection: startBinding(day), displayedComponents: .hourAndMinute
                        )
                        .tint(Palette.accent)
                        .target()
                    }
                    Text("For reminders and your calendar.").font(.footnote).foregroundStyle(Palette.muted)
                }
            }
        case .minutes:
            VStack(alignment: .leading, spacing: Space.m) {
                ChoiceRow(
                    options: Onboarding.minuteChoices.map { ($0, Profile.label(minutes: $0)) },
                    selected: model.minutes, columns: 3, select: model.choose(minutes:))
                Text("Each session: strength (fingers, lifts, mobility) and climbing, one after the other.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: [(false, "Strength first"), (true, "Climbing first")], selected: model.climbFirst,
                    columns: 2, select: model.choose(climbFirst:))
                if !model.lightDays.isEmpty {
                    Text("Light days").font(.headline).foregroundStyle(Palette.muted)
                    ChoiceRow(
                        options: Onboarding.lightMinuteChoices.map { ($0, Profile.label(minutes: $0)) },
                        selected: model.lightMinutes, tint: Palette.rest, columns: 3,
                        select: model.choose(lightMinutes:))
                }
            }
        case .peak:
            VStack(alignment: .leading, spacing: Space.m) {
                ChoiceRow(
                    options: [(false, "Open-ended"), (true, "By a date")], selected: model.peak != nil, columns: 2,
                    select: model.choose(peaking:))
                if model.peak != nil {
                    DatePicker(
                        "Peak", selection: Binding(get: peakDate, set: model.choose(peak:)),
                        in: model.peakRange, displayedComponents: .date
                    )
                    .datePickerStyle(.graphical).tint(Palette.accent)
                    Text("The plan's blocks stretch or shrink to peak then.").font(.subheadline)
                        .foregroundStyle(Palette.muted)
                }
            }
        case .places:
            VStack(alignment: .leading, spacing: Space.m) {
                Text("The first is where sessions are built for; change it any time on Today.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: model.placeOptions.map { ($0, $0) }, selected: Set(model.places), columns: 2,
                    select: model.toggle(place:))
            }
        case .equipment:
            VStack(alignment: .leading, spacing: Space.l) {
                Text("Tick what each place has. Household items are assumed. Change it any time with Edit plan.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
                ForEach(model.places, id: \.self) { place in
                    Text(place).font(.headline).foregroundStyle(Palette.text)
                    ChoiceRow(
                        options: Equipment.checklist(for: place).map { ($0, Equipment.label($0)) },
                        selected: model.equipment(at: place), columns: 2, select: model.toggler(at: place))
                }
            }
        }
    }

    /// Pains added so far, then the triage for a new one: area, its questions, then red flags and impact.
    @ViewBuilder var conditions: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ForEach(model.ailments, id: \.goal) { ailment in
                removable(
                    ailment.goal,
                    detail: ailment.needsProfessional ? "See a professional first" : Self.detail(ailment),
                    alert: ailment.needsProfessional, remove: remove(ailment.goal))
            }
            if let area = model.area {
                HStack {
                    Text(area.title).font(.headline).foregroundStyle(Palette.text)
                    Spacer()
                    Button("Cancel", systemImage: "xmark", action: model.cancelTriage).labelStyle(.iconOnly)
                        .target().foregroundStyle(Palette.muted)
                }
                if case .describe(let prompt) = model.question {
                    Text(prompt).foregroundStyle(Palette.muted)
                    HStack(spacing: Space.s) {
                        TextField("Sore ribs after a fall", text: $model.painText)
                            .onSubmit(model.describePain)
                            .field()
                        Button("Add pain", systemImage: "plus.circle.fill", action: model.describePain)
                            .labelStyle(.iconOnly).font(.title2).foregroundStyle(Palette.rehab).target()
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
                    Text("Any of these?").foregroundStyle(Palette.muted)
                    ChoiceRow(
                        options: RedFlag.allCases.map { ($0, $0.title) }, selected: model.flags, tint: Palette.alert,
                        columns: 2, select: model.toggle(flag:))
                    Text("How does it affect training?").foregroundStyle(Palette.muted)
                    ChoiceRow(
                        options: PainImpact.allCases.map { ($0, $0.title) }, selected: nil, tint: Palette.rehab,
                        columns: 1, select: model.choose(impact:))
                }
            } else {
                Text(model.ailments.isEmpty ? "Tap where, or skip." : "Anything else?").font(.subheadline)
                    .foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: BodyArea.allCases.map { ($0, $0.title) }, selected: nil, tint: Palette.rehab,
                    columns: 3, select: model.pick(area:))
            }
        }
    }

    /// A picked item with its detail line and an icon button that removes it.
    func removable(_ title: String, detail: String, alert: Bool = false, remove: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title).foregroundStyle(Palette.text)
                Text(detail).font(.subheadline).foregroundStyle(alert ? Palette.alert : Palette.muted)
            }
            Spacer()
            Button(action: remove) {
                Image(systemName: "xmark").target()
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Remove \(title)")
            .foregroundStyle(Palette.muted)
        }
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
