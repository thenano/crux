import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// Settings (design 15, data part): export to a file the user shares, and delete-all behind one confirmation.
public struct SettingsView: View {
    let settings: DataSettings

    public init(settings: DataSettings) {
        self.settings = settings
    }

    public var body: some View {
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
                    "This erases your plan, sessions, researched programs and usage counts from this phone. It can't be undone."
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
            Spacer(minLength: 0)
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
