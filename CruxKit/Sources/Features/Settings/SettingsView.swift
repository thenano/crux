import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// Settings (design 15, data part): export to a file the user shares, and delete-all behind one confirmation.
public struct SettingsView: View {
    let settings: DataSettings
    let key: AIKey?
    /// Reminders and calendar switches, once there's a plan.
    let today: TodayModel?

    public init(settings: DataSettings, key: AIKey? = nil, today: TodayModel? = nil) {
        self.settings = settings
        self.key = key
        self.today = today
    }

    public var body: some View {
        ScrollView { content }.scrollDismissesKeyboard(.interactively).background(Palette.bg)
    }

    var content: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Settings").screenTitle()
            Text("Your data stays on this phone.").foregroundStyle(Palette.muted)
            if let today { AlertsView(model: today) }
            if let key { AIKeyView(key: key) }
            data
            Spacer(minLength: 0)
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Palette.bg)
    }

    /// Export, then delete-all, last and behind a second tap.
    @ViewBuilder var data: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Data").heading()
            ShareLink(item: ExportFile(settings: settings), preview: SharePreview("Crux data")) {
                Label("Export data", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.secondary)
            if settings.confirmingDelete {
                Text(
                    "This erases your plan, sessions, researched programs, usage counts and AI key from this phone. It can't be undone."
                )
                .foregroundStyle(Palette.alert)
                HStack(spacing: Space.s) {
                    secondaryButton("Cancel", run: run(settings.cancelDelete))
                    Button("Delete", action: delete)
                        .buttonStyle(FillStyle(fill: Palette.alert, text: Palette.bg))
                }
            } else {
                quietButton("Delete all data", tint: Palette.alert, run: run(settings.askToDelete))
            }
            if settings.failed {
                Text("Some data couldn't be deleted. Try again.").foregroundStyle(Palette.alert)
            }
        }
        .panel()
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
            Text("Claude").heading()
            if key.saved {
                Text("Your Anthropic key is saved on this phone only. Research runs in the app.")
                    .foregroundStyle(Palette.muted)
                quietButton("Remove key", tint: Palette.alert, run: run(key.remove))
            } else {
                Text("Optional. With an Anthropic API key, research runs in the app; without one, use the Claude app.")
                    .foregroundStyle(Palette.muted)
                // No content type: iOS must not offer to save the key to Passwords.
                SecureField("sk-ant-…", text: $key.draft).submitLabel(.done).onSubmit(run(key.save))
                    .autocorrectionDisabled()
                    .field()
                primaryButton("Save key", run: run(key.save)).disabled(!key.canSave)
            }
            if let problem = key.problem {
                Text(Self.message(problem)).font(.crux(.subheadline)).foregroundStyle(Palette.alert)
            }
        }
        .panel()
    }

    static func message(_ problem: AIKey.Problem) -> String {
        switch problem {
        case .notAKey: "That doesn't look like an Anthropic key. They start with sk-ant-."
        case .unsaved: "The key couldn't be changed. Try again."
        }
    }

}
