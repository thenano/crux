import SwiftUI

/// A grid of chips, ≥ 44 pt each and level across a row; `options` pairs a value with its label. One or many may be
/// selected. Accessibility text sizes halve the columns.
struct ChoiceRow<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    let selected: Set<Value>
    let tint: Color
    let columns: Int
    let height: CGFloat
    let select: (Value) -> Void
    @Environment(\.dynamicTypeSize) var typeSize

    init(
        options: [(value: Value, label: String)], selected: Set<Value>, tint: Color = Palette.accent, columns: Int,
        height: CGFloat = Target.standard, select: @escaping (Value) -> Void
    ) {
        self.options = options
        self.selected = selected
        self.tint = tint
        self.columns = columns
        self.height = height
        self.select = select
    }

    init(
        options: [(value: Value, label: String)], selected: Value?, tint: Color = Palette.accent, columns: Int,
        height: CGFloat = Target.standard, select: @escaping (Value) -> Void
    ) {
        self.init(
            options: options, selected: Set([selected].compactMap { $0 }), tint: tint, columns: columns,
            height: height, select: select)
    }

    var body: some View {
        let across = typeSize.isAccessibilitySize ? max(1, columns / 2) : columns
        Grid(horizontalSpacing: Space.s, verticalSpacing: Space.s) {
            ForEach(Array(stride(from: 0, to: options.count, by: across)), id: \.self) { start in
                GridRow {
                    ForEach(options[start..<min(start + across, options.count)], id: \.value, content: chip)
                    // Keeps a short last row's chips the width of the others.
                    ForEach(options.count..<max(options.count, start + across), id: \.self) { _ in
                        Color.clear.frame(height: 0)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    func chip(_ option: (value: Value, label: String)) -> some View {
        let on = selected.contains(option.value)
        return Button(action: action(option.value)) {
            Text(option.label).font(.headline.monospacedDigit()).multilineTextAlignment(.center)
                .padding(Space.s)
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity)
                .foregroundStyle(on ? Palette.bg : Palette.text)
                .background(on ? tint : Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.s))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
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
