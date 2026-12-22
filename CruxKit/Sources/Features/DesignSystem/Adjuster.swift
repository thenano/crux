import SwiftUI

/// A value with − and + buttons. VoiceOver reads it as one adjustable control: swipe up or down to change it.
struct Adjuster: View {
    let title: String
    let value: String
    var size: CGFloat = Target.standard
    let down: () -> Void
    let up: () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Text(value).font(.crux(.headline, .demi)).foregroundStyle(Palette.text)
            Spacer(minLength: 0)
            button("minus", action: down)
            button("plus", action: up)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAdjustableAction(adjust)
    }

    func button(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.headline).frame(width: size, height: size)
                .background(Palette.surface2, in: Circle())
        }
        .buttonStyle(.plain).foregroundStyle(Palette.text)
    }

    func adjust(_ direction: AccessibilityAdjustmentDirection) {
        switch direction {
        case .increment: up()
        case .decrement: down()
        @unknown default: break
        }
    }
}
