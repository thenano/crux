import SwiftUI

/// The logo's mark: the line climbed in lime, the way ahead in ghost. Paths from design/brand/mark.svg.
public struct Mark: View {
    public init() {}

    public var body: some View {
        ZStack {
            Route(points: Route.ahead).fill(Palette.ghost)
            Route(points: Route.climbed).fill(Palette.accent)
        }
        .aspectRatio(Route.box.width / Route.box.height, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// A thick line through `points` in the mark's own box, scaled to fit.
struct Route: Shape {
    static let box = CGRect(x: 10, y: 24, width: 156, height: 130)
    static let climbed = [
        CGPoint(x: 16, y: 148), CGPoint(x: 48, y: 112), CGPoint(x: 66, y: 130), CGPoint(x: 104, y: 74),
    ]
    static let ahead = [CGPoint(x: 104, y: 74), CGPoint(x: 122, y: 96), CGPoint(x: 160, y: 30)]
    static let stroke = StrokeStyle(lineWidth: 12, lineJoin: .miter)

    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / Self.box.width, rect.height / Self.box.height)
        let line = Path { $0.addLines(points) }.strokedPath(Self.stroke)
        return line.applying(
            CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale)
                .translatedBy(x: -Self.box.minX, y: -Self.box.minY))
    }
}

extension Image {
    /// Today's icon: a lead climber on an overhang. Source: design/brand/climber.svg.
    public static var climber: Image { Image("climber", bundle: .module) }
}

/// The lockup: the mark, then "crux".
public struct Wordmark: View {
    public init() {}

    public var body: some View {
        HStack(alignment: .center, spacing: Space.s) {
            Mark().frame(height: 26)
            Text("crux").font(.crux(size: 26)).foregroundStyle(Palette.text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Crux")
    }
}
