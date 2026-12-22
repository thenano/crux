import Domain
import SwiftUI

/// An exercise's form cues and demo video.
public struct HowTo: Identifiable, Equatable, Sendable {
    public var name: String
    public var cues: [String] = []
    public var video: URL? = nil

    public var id: String { name }
    /// Nothing to show.
    public var isEmpty: Bool { cues.isEmpty && video == nil }
}

/// How to do an exercise, from a Today row or the workout's title: every cue, and its video when there is one.
struct ExerciseSheet: View {
    let howTo: HowTo
    let opened: (UsageEvent) -> Void
    @State var playing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Eyebrow(text: "How to")
                Text(verbatim: howTo.name).font(.crux(.title2, .demi)).accessibilityAddTraits(.isHeader)
                ForEach(howTo.cues, id: \.self) { cue in
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        Circle().fill(Palette.accent).frame(width: 6, height: 6).accessibilityHidden(true)
                        // Verbatim: cues can be model-written and must not render Markdown links.
                        Text(verbatim: cue).foregroundStyle(Palette.text)
                    }
                }
            }
            .padding(Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .bottomBar {
            if howTo.video != nil {
                Button("Watch video", systemImage: "play.fill", action: play).buttonStyle(.primary)
            }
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

    func player() -> VideoSheet { VideoSheet(url: howTo.video) }
}
