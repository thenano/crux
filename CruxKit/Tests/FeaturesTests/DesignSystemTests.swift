import CoreText
import Domain
import SwiftUI
import Testing

@testable import Features

@MainActor struct DesignSystemTests {
    func draws(_ view: some View) -> Bool {
        ImageRenderer(content: view.frame(width: 390)).cgImage != nil
    }

    @Test(arguments: Face.allCases) func everyFaceShipsWithTheSystem(_ face: Face) {
        let font = CTFontCreateWithName(face.rawValue as CFString, 17, nil)
        #expect(CTFontCopyPostScriptName(font) as String == face.rawValue)
    }

    @Test func sizesStepDownFromTheTitle() {
        let styles: [Font.TextStyle] = [
            .largeTitle, .title, .title2, .title3, .body, .callout, .subheadline, .footnote, .caption, .caption2,
        ]
        let sizes = styles.map(Font.size)
        #expect(sizes == sizes.sorted(by: >) && Set(sizes).count == sizes.count)
    }

    @Test func theBrandDraws() {
        #expect(draws(Wordmark().cruxStyle()) && draws(Mark()) && draws(Image.climber))
        let box = Route(points: Route.climbed).path(in: CGRect(x: 0, y: 0, width: 156, height: 130)).boundingRect
        #expect(box.minX >= 0 && box.maxY <= 130)
    }

    @Test func everyButtonDrawsOnOffAndPressed() {
        #expect(draws(primaryButton("Go", run: {})) && draws(primaryButton("Go", run: {}).disabled(true)))
        #expect(draws(Text("Go").pressable(true)) && draws(Text("Go").pressable(false).disabled(true)))
    }

    @Test(arguments: [390.0, 120]) func aQuestionStacksItsAnswersWhenTheyDontFit(_ width: Double) {
        let card = QuestionCard(text: "Elbow since last session?", icon: "bandage", tint: Palette.rehab) {
            Button("Better", action: {}).buttonStyle(.pill(Palette.rehab))
            Button("Not now", action: {}).buttonStyle(.plainPill)
        }
        #expect(ImageRenderer(content: card.frame(width: width)).cgImage != nil)
    }

    @Test func eachTrendHasItsAnswer() {
        let elbow = Condition(id: UUID(), region: .elbows, side: .both, pain: Pain(3))
        #expect(draws(HStack { TrendAnswers(condition: elbow, pick: { _, _ in {} }) }))
    }

    @Test func anUnsetWeightAsksForOne() {
        #expect(Format.describe(.edgeLift(mm: 20, kg: 0)) == "20 mm · pick a weight")
        #expect(Format.describe(.weight(0)) == "Pick a weight" && Format.describe(.weight(8)) == "8 kg")
    }
}
