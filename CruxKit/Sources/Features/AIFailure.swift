import Domain
import Foundation
import os

/// What to tell the user when a request to Claude fails, shared by research and plan feedback. The error itself is
/// logged privately.
enum AIFailure {
    static let log = Logger(subsystem: "Crux", category: "ai")

    /// `retry` ends the failures worth another go; `refused` and `otherwise` are the caller's own words.
    static func reason(for error: any Error, retry: String, refused: String, otherwise: String) -> String {
        log.error("Claude request failed: \(String(describing: error), privacy: .private)")
        return switch error {
        case AIError.badKey: "Claude didn't accept your key. Check it in Settings."
        case AIError.http(let status, _) where status == 429 || status >= 500: "Claude is busy. Try again in a minute."
        case AIError.http(let status, let message) where !message.isEmpty: "Claude said: \(message) (\(status))"
        case AIError.http(let status, _): "Claude returned error \(status). \(retry)"
        case AIError.refused: refused
        case AIError.truncated, AIError.tooManyPauses: "Claude's answer ran too long. \(retry)"
        case AIError.noAnswer: "Claude sent no answer. \(retry)"
        case is URLError: "The connection dropped. Keep Crux open and online until it's done, then try again."
        case is DecodingError: "Claude's answer couldn't be read. \(retry)"
        default: "\(otherwise) \(retry)"
        }
    }
}
