import Domain
import SwiftUI

/// Bundled Programs; tapping one opens its first session on Today.
public struct ProgramListView: View {
    let programs: [Program]
    let open: (Program) -> Void

    public init(programs: [Program], open: @escaping (Program) -> Void) {
        self.programs = programs
        self.open = open
    }

    public var body: some View {
        List(programs) { program in
            Button(program.goal, action: action(program))
                .foregroundStyle(Palette.text)
                .frame(minHeight: Target.standard)
                .listRowBackground(Palette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.bg)
    }

    func action(_ program: Program) -> () -> Void {
        { open(program) }
    }
}
