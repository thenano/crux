import Domain
import Foundation

/// Reviewed Programs bundled for offline use and users without an AI key. Made by `crux-seed`.
public enum SeedPrograms {
    public static var bundled: URL { Bundle.module.url(forResource: "Seeds", withExtension: nil)! }

    /// Every `.json` in `directory`.
    public static func load(from directory: URL = bundled) throws -> [Program] {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        return try decode(files.map { try Data(contentsOf: $0) })
    }

    /// Sorted by goal. Each must still pass the gate's validation.
    static func decode(_ files: [Data]) throws -> [Program] {
        try files.map { data in
            let program = try JSONDecoder().decode(Program.self, from: data)
            try ResearchGate.validate(program)
            return program
        }
        .sorted { $0.goal < $1.goal }
    }
}
