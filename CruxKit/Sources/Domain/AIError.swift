/// Why a Claude request failed. In Domain so features can explain it.
public enum AIError: Error, Equatable, Sendable {
    case badKey
    /// Status and the API's error message (never contains the key).
    case http(Int, String)
    case refused
    case truncated
    case tooManyPauses
    case noAnswer
}
