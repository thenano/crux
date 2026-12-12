import Domain
import SwiftUI

/// Onboarding pages: a progress bar, one question, chips, then Next (or Finish).
public struct OnboardingView: View {
    @Bindable var model: Onboarding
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
                    Button("Back", systemImage: "chevron.left", action: model.back).labelStyle(.iconOnly)
                        .frame(minWidth: Target.standard, minHeight: Target.standard)
                } else if let cancel {
                    Button("Cancel", systemImage: "xmark", action: cancel).labelStyle(.iconOnly)
                        .frame(minWidth: Target.standard, minHeight: Target.standard)
                }
                ProgressView(value: Double(model.page.rawValue + 1), total: Double(Onboarding.Page.allCases.count))
                    .tint(Palette.accent)
            }
            .foregroundStyle(Palette.muted)
            Text(Self.title(model.page)).font(.title.bold()).foregroundStyle(Palette.text)
            ScrollView { page.frame(maxWidth: .infinity, alignment: .leading) }
            Button(action: primary) {
                Text(model.isLast ? (model.isEditing ? "Save" : "Finish") : "Next").font(.headline)
                    .frame(maxWidth: .infinity, minHeight: Target.workout)
            }
            .foregroundStyle(Palette.bg)
            .background(model.canAdvance ? Palette.accent : Palette.ghost, in: RoundedRectangle(cornerRadius: Radius.m))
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
                    .padding(Space.m).frame(minHeight: Target.standard)
                    .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.s))
                    .foregroundStyle(Palette.text)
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
        case .conditions:
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Pick any that apply, or none.").font(.subheadline).foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: model.conditionChoices.map { ($0.id, $0.goal) }, selected: Set(model.conditions),
                    tint: Palette.rehab, columns: 1, select: model.toggle(condition:))
            }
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
            }
        case .days:
            ChoiceRow(
                options: Weekday.allCases.map { ($0, Self.label($0)) }, selected: model.days, columns: 4,
                select: model.toggle)
        case .minutes:
            VStack(alignment: .leading, spacing: Space.m) {
                ChoiceRow(
                    options: Onboarding.minuteChoices.map { ($0, Onboarding.label(minutes: $0)) },
                    selected: model.minutes, columns: 3, select: model.choose(minutes:))
                Text("Each session: strength (fingers, lifts, mobility) and climbing, one after the other.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
                ChoiceRow(
                    options: [(false, "Strength first"), (true, "Climbing first")], selected: model.climbFirst,
                    columns: 2, select: model.choose(climbFirst:))
            }
        case .peak:
            VStack(alignment: .leading, spacing: Space.m) {
                ChoiceRow(
                    options: [(false, "Open-ended"), (true, "By a date")], selected: model.peak != nil, columns: 2,
                    select: model.choose(peaking:))
                if model.peak != nil {
                    DatePicker(
                        "Peak", selection: Binding(get: peakDate, set: model.choose(peak:)),
                        in: Date.now.addingTimeInterval(28 * 86_400)..., displayedComponents: .date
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

    func peakDate() -> Date { model.peak ?? .now }

    static func title(_ page: Onboarding.Page) -> String {
        switch page {
        case .goal: "What's the goal?"
        case .conditions: "Anything hurt?"
        case .you: "About you"
        case .days: "Which days?"
        case .minutes: "How long per session?"
        case .peak: "Peak for a date?"
        case .places: "Where do you train?"
        case .equipment: "What's there?"
        }
    }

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

    static func label(_ d: Weekday) -> String {
        ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][d.rawValue - 1]
    }
}
