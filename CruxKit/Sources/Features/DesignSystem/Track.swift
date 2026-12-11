import SwiftUI

/// A track with its filled share drawn on top: the dial ring and the recovery bar. Redrawn every frame by the workout's
/// timeline, so it moves smoothly without animations.
struct Track<S: Shape>: View {
    let shape: S
    let progress: Double
    let tint: Color
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            shape.stroke(Palette.surface2, lineWidth: lineWidth)
            shape.trim(from: 0, to: progress).stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        }
    }
}

/// A horizontal line inset by half `width`, so round caps stay inside the frame.
struct Bar: Shape {
    let width: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX + width / 2, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX - width / 2, y: rect.midY))
        }
    }
}
