import SwiftUI

/// A grid of chips, ≥ 44 pt each and level across a row. A pick is outlined in its tint, so it never competes with the
/// screen's filled button; a scale (effort, pain, feel) fills it.
/// `options` pairs a value with its label. One or many may be
/// selected. Accessibility text sizes halve the columns.
struct ChoiceRow<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    let selected: Set<Value>
    let tint: Color
    let columns: Int
    let height: CGFloat
    let scale: Bool
    /// Names stay as written; other chips read lowercase.
    let verbatim: Bool
    let select: (Value) -> Void
    @Environment(\.dynamicTypeSize) var typeSize

    init(
        options: [(value: Value, label: String)], selected: Set<Value>, tint: Color = Palette.accent, columns: Int,
        height: CGFloat = Target.standard, scale: Bool = false, verbatim: Bool = false,
        select: @escaping (Value) -> Void
    ) {
        self.options = options
        self.selected = selected
        self.tint = tint
        self.columns = columns
        self.height = height
        self.scale = scale
        self.verbatim = verbatim
        self.select = select
    }

    init(
        options: [(value: Value, label: String)], selected: Value?, tint: Color = Palette.accent, columns: Int,
        height: CGFloat = Target.standard, scale: Bool = false, verbatim: Bool = false,
        select: @escaping (Value) -> Void
    ) {
        self.init(
            options: options, selected: Set([selected].compactMap { $0 }), tint: tint, columns: columns,
            height: height, scale: scale, verbatim: verbatim, select: select)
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
            Text(option.label).font(.crux(scale ? .title3 : .body, .demi)).textCase(verbatim ? nil : .lowercase)
                .multilineTextAlignment(
                    .center
                )
                .padding(Space.s)
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity)
                .foregroundStyle(on ? (scale ? Palette.bg : tint) : Palette.text)
                .background(fill(on), in: RoundedRectangle(cornerRadius: Radius.m))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.m)
                        .strokeBorder(on ? tint : Palette.line, lineWidth: on ? 1.5 : 1)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    func fill(_ on: Bool) -> Color {
        guard on else { return Palette.surface }
        return scale ? tint : tint.opacity(Palette.wash)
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
