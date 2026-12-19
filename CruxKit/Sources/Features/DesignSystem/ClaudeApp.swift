import SwiftUI

/// The round trip through the Claude app: send a prompt, paste the reply back.
@MainActor enum ClaudeApp {
    static let unusable = "That reply couldn't be used. Copy the whole reply and paste it again."

    /// Shares `prompt` to the Claude app.
    static func send(_ prompt: String) -> some View {
        ShareLink(item: prompt) { Label("Send to Claude", systemImage: "square.and.arrow.up") }.buttonStyle(.primary)
    }

    /// Pastes the reply.
    static func paste(_ onPaste: @escaping ([String]) -> Void) -> some View {
        PasteButton(payloadType: String.self, onPaste: onPaste)
            .tint(Palette.accent).controlSize(.large)
            .buttonBorderShape(.roundedRectangle(radius: Radius.m))
            .frame(maxWidth: .infinity, minHeight: Target.standard)
    }
}
