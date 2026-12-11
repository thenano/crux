import Domain
import SwiftUI

/// Bundled Programs; tapping one starts its first session.
public struct ProgramListView: View {
    let programs: [Program]
    let start: (Program) -> Void

    public init(programs: [Program], start: @escaping (Program) -> Void) {
        self.programs = programs
        self.start = start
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
        { start(program) }
    }
}
