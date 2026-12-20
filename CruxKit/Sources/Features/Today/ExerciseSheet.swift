import Domain
import SwiftUI

/// How to do an exercise, read before training: every form cue, and its demo video when there is one.
struct ExerciseSheet: View {
    let row: TodayPlan.Row
    let opened: (UsageEvent) -> Void
    @State var playing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Eyebrow(text: "How to")
                Text(verbatim: row.name).font(.title2.bold()).foregroundStyle(Palette.text)
                ForEach(row.cues, id: \.self) { cue in
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        Circle().fill(Palette.accent).frame(width: 6, height: 6).accessibilityHidden(true)
                        // Verbatim: cues can be model-written and must not render Markdown links.
                        Text(verbatim: cue).foregroundStyle(Palette.text)
                    }
                }
                if row.video != nil {
                    Button("Watch video", systemImage: "play.fill", action: play)
                        .buttonStyle(.primary)
                }
            }
            .padding(Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Palette.bg)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $playing, content: player)
    }

    func play() {
        playing = true
        opened(.videoOpened)
    }

    func player() -> VideoSheet { VideoSheet(url: row.video) }
}
