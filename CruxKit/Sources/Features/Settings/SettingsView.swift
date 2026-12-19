import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// Settings (design 15, data part): export to a file the user shares, and delete-all behind one confirmation.
public struct SettingsView: View {
    let settings: DataSettings
    let key: AIKey?

    public init(settings: DataSettings, key: AIKey? = nil) {
        self.settings = settings
        self.key = key
    }

    public var body: some View {
        ScrollView { content }.scrollDismissesKeyboard(.interactively).background(Palette.bg)
    }

    var content: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Settings").font(.title.bold()).foregroundStyle(Palette.text)
            Text("Your data stays on this phone. Export it or erase it here.").foregroundStyle(Palette.muted)
            ShareLink(item: ExportFile(settings: settings), preview: SharePreview("Crux data")) {
                Label("Export data", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity, minHeight: Target.standard)
            }
            .foregroundStyle(Palette.text)
            .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.m))
            if settings.confirmingDelete {
                Text(
                    "This erases your plan, sessions, researched programs, usage counts and AI key from this phone. It can't be undone."
                )
                .foregroundStyle(Palette.alert)
                HStack(spacing: Space.s) {
                    action("Cancel", tint: Palette.surface2, text: Palette.text, run: settings.cancelDelete)
                    action("Delete", tint: Palette.alert, text: Palette.bg, run: delete)
                }
            } else {
                action("Delete all data", tint: Palette.surface2, text: Palette.alert, run: settings.askToDelete)
            }
            if settings.failed {
                Text("Some data couldn't be deleted. Try again.").foregroundStyle(Palette.alert)
            }
            if let key { AIKeyView(key: key) }
            Spacer(minLength: 0)
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Palette.bg)
    }

    func action(_ title: String, tint: Color, text: Color, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: Target.standard)
        }
        .foregroundStyle(text)
        .background(tint, in: RoundedRectangle(cornerRadius: Radius.m))
    }

    func delete() {
        Task { await settings.deleteAll() }
    }
}

/// The export, built only when the share sheet asks for it.
struct ExportFile: Transferable {
    let settings: DataSettings

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try await $0.settings.export() }
            .suggestedFileName("crux-data.json")
    }
}

/// Optional Anthropic key: research runs in the app with it, else through the Claude app.
struct AIKeyView: View {
    @Bindable var key: AIKey

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("AI").font(.headline).foregroundStyle(Palette.text).padding(.top, Space.m)
            if key.saved {
                Text("Your Anthropic key is saved on this phone only. Research runs in the app.")
                    .foregroundStyle(Palette.muted)
                Button(action: run(key.remove)) {
                    Text("Remove key").frame(minHeight: Target.standard).contentShape(Rectangle())
                }
                .foregroundStyle(Palette.alert)
            } else {
                Text("Optional. With an Anthropic API key, research runs in the app; without one, use the Claude app.")
                    .foregroundStyle(Palette.muted)
                // No content type: iOS must not offer to save the key to Passwords.
                SecureField("sk-ant-…", text: $key.draft).submitLabel(.done).onSubmit(run(key.save))
                    .autocorrectionDisabled()
                    .padding(Space.m).frame(minHeight: Target.standard)
                    .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.s))
                    .foregroundStyle(Palette.text)
                Button(action: run(key.save)) {
                    Text("Save key").frame(minHeight: Target.standard).contentShape(Rectangle())
                }
                .foregroundStyle(key.canSave ? Palette.accent : Palette.ghost).disabled(!key.canSave)
            }
            if let problem = key.problem {
                Text(Self.message(problem)).font(.subheadline).foregroundStyle(Palette.alert)
            }
        }
    }

    static func message(_ problem: AIKey.Problem) -> String {
        switch problem {
        case .notAKey: "That doesn't look like an Anthropic key. They start with sk-ant-."
        case .unsaved: "The key couldn't be changed. Try again."
        }
    }

    func run(_ action: @escaping () async -> Void) -> () -> Void {
        { Task { await action() } }
    }
}
