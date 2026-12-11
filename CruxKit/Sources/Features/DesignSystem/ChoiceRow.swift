import SwiftUI

/// A grid of chips, ≥ 44 pt each; `options` pairs a value with its label. One or many may be selected.
struct ChoiceRow<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    let selected: Set<Value>
    let tint: Color
    let columns: Int
    let select: (Value) -> Void

    init(
        options: [(value: Value, label: String)], selected: Set<Value>, tint: Color = Palette.accent, columns: Int,
        select: @escaping (Value) -> Void
    ) {
        self.options = options
        self.selected = selected
        self.tint = tint
        self.columns = columns
        self.select = select
    }

    init(
        options: [(value: Value, label: String)], selected: Value?, tint: Color = Palette.accent, columns: Int,
        select: @escaping (Value) -> Void
    ) {
        self.init(
            options: options, selected: Set([selected].compactMap { $0 }), tint: tint, columns: columns, select: select)
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s), count: columns), spacing: Space.s)
        {
            ForEach(options, id: \.value) { option in
                let on = selected.contains(option.value)
                Button(action: action(option.value)) {
                    Text(option.label).font(.headline.monospacedDigit()).multilineTextAlignment(.center)
                        .padding(.horizontal, Space.s)
                        .frame(maxWidth: .infinity, minHeight: Target.standard)
                        .foregroundStyle(on ? Palette.bg : Palette.text)
                        .background(on ? tint : Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.s))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    func action(_ value: Value) -> () -> Void {
        { select(value) }
    }
}

extension ChoiceRow where Value == Int {
    static func numbers(_ range: ClosedRange<Int>) -> [(value: Int, label: String)] {
        range.map { ($0, "\($0)") }
    }
}
