import SwiftUI
import Testing

@testable import Features

struct TokensTests {
    @Test(
        arguments: [
            (Palette.bg, 0x0B0C0E), (Palette.surface, 0x16181C), (Palette.surface2, 0x1F2227),
            (Palette.line, 0x2A2E35), (Palette.text, 0xF4F3EE), (Palette.muted, 0x8B9099),
            (Palette.accent, 0xC8FF3D), (Palette.ghost, 0x4A4F57), (Palette.rest, 0x5AC8FA),
            (Palette.rehab, 0x3DD6C6), (Palette.alert, 0xFF6B4A), (Palette.cycle, 0xC58BFF),
        ] as [(Color, Int)])
    func paletteMatchesDesign(_ color: Color, _ hex: Int) {
        let resolved = color.resolve(in: EnvironmentValues())
        #expect(Int((resolved.red * 255).rounded()) == (hex >> 16) & 0xFF)
        #expect(Int((resolved.green * 255).rounded()) == (hex >> 8) & 0xFF)
        #expect(Int((resolved.blue * 255).rounded()) == hex & 0xFF)
    }

    @Test func spacingScaleAscends() {
        let scale = [Space.xs, Space.s, Space.m, Space.l, Space.xl]
        #expect(scale == scale.sorted())
        #expect(Radius.s < Radius.m && Radius.m < Radius.l)
    }

    @Test func workoutTargetsAreLarger() {
        #expect(Target.standard == 44)
        #expect(Target.workout == 64)
    }
}

struct TrackTests {
    @Test func barIsInsetByHalfItsWidth() {
        let path = Bar(width: 6).path(in: CGRect(x: 0, y: 0, width: 100, height: 6))
        #expect(path.boundingRect == CGRect(x: 3, y: 3, width: 94, height: 0))
    }
}

@MainActor
struct AdjusterTests {
    @Test func buttonsAndVoiceOverSwipesStepTheValue() {
        var value = 0
        let adjuster = Adjuster(title: "Load", value: "\(value)", down: { value -= 1 }, up: { value += 1 })
        #expect(ImageRenderer(content: adjuster.frame(width: 390)).cgImage != nil)
        adjuster.adjust(.increment)
        adjuster.adjust(.increment)
        adjuster.adjust(.decrement)
        #expect(value == 1)
    }
}
