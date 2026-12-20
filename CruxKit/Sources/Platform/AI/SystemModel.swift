import Domain
import Foundation
import FoundationModels

/// Guided generation's shape for plan edits; encoded to the JSON `PlanAdvice.decode` reads.
@Generable
struct DraftEdits: Encodable {
    @Generable
    struct Edit: Encodable {
        @Guide(description: "remove, swap, minutes, days, order, lacks, place or sets")
        var op: String
        var slot: String?
        var to: String?
        var minutes: Int?
        var days: [Int]?
        var order: [String]?
        var equipment: String?
        var day: Int?
        var place: String?
        var sets: Int?
        @Guide(description: "remove or swap only: the day numbers it applies to, when the feedback names days")
        var on: [Int]?
    }

    @Guide(description: "Only edits that answer the feedback, with ids from the prompt; often none", .maximumCount(5))
    var edits: [Edit]
    @Guide(description: "What was asked that these edits can't do", .maximumCount(3))
    var unsupported: [String]
}

extension OnDeviceAdvisor {
    /// Apple's on-device model; unavailable (no Apple Intelligence, not ready) means the app falls back.
    public static var system: OnDeviceAdvisor {
        OnDeviceAdvisor(
            model: Model(
                available: { SystemLanguageModel.default.isAvailable },
                generate: { prompt in
                    let session = LanguageModelSession(instructions: "You adjust a climbing training plan.")
                    let response = try await session.respond(
                        to: prompt, generating: DraftEdits.self,
                        options: GenerationOptions(temperature: 0, maximumResponseTokens: 400))
                    return String(decoding: try JSONEncoder().encode(response.content), as: UTF8.self)
                }))
    }
}
