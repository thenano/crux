import Domain

/// Text for durations and loads, shared by the workout and Today.
public enum Format {
    /// Plain seconds under a minute, m:ss above.
    public static func countdown(_ d: Duration) -> String {
        let s = wholeSeconds(d)
        return s < 60 ? "\(s)" : clock(d)
    }

    public static func wholeSeconds(_ d: Duration) -> Int {
        max(0, Int((d / .seconds(1)).rounded(.up)))
    }

    /// m:ss, rounded up so the clock never shows 0:00 while time is left.
    public static func clock(_ d: Duration) -> String {
        let s = wholeSeconds(d)
        return "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)"
    }

    public static func describe(_ load: Load) -> String {
        switch load {
        case .bodyweight: "Bodyweight"
        case .band: "Band"
        case .addedKg(let kg): signed(kg)
        // Nothing to go on yet: the first set's own pick starts it.
        case .weight(0): "Pick a weight"
        case .weight(let kg): "\(number(kg)) kg"
        case .edge(let mm, let kg): kg == 0 ? "\(mm) mm" : "\(mm) mm · \(signed(kg))"
        case .edgeLift(let mm, 0): "\(mm) mm · pick a weight"
        case .edgeLift(let mm, let kg): "\(mm) mm · lift \(number(kg)) kg"
        }
    }

    public static func signed(_ kg: Double) -> String {
        (kg < 0 ? "−" : "+") + "\(number(abs(kg))) kg"
    }

    public static func number(_ kg: Double) -> String {
        kg == kg.rounded() ? "\(Int(kg))" : "\(kg)"
    }
}
