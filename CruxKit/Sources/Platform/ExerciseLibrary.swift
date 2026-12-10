import Domain
import Foundation

/// Bundled exercise library.
public enum ExerciseLibrary {
    public static func decode(_ data: Data) throws -> [Exercise.ID: Exercise] {
        let list = try JSONResource.decode([Exercise].self, from: data)
        return Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public static func bundled() throws -> [Exercise.ID: Exercise] {
        try decode(Data(contentsOf: Bundle.module.url(forResource: "exercises", withExtension: "json")!))
    }
}
