import Features
import SwiftUI

/// Composition root: builds adapters and injects them into Features.
@main
struct CruxApp: App {
    var body: some Scene {
        WindowGroup {
            ZStack {
                Palette.bg.ignoresSafeArea()
                Text("Crux").font(.largeTitle.bold()).foregroundStyle(Palette.text)
            }
            .preferredColorScheme(.dark)
        }
    }
}
