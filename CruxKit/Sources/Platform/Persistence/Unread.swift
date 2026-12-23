import Foundation

extension [Data] {
    /// The payloads that don't decode as `type`, as text.
    func unread<T: Decodable>(as type: T.Type) -> [String] {
        filter { (try? JSONDecoder().decode(type, from: $0)) == nil }.map { String(decoding: $0, as: UTF8.self) }
    }
}
