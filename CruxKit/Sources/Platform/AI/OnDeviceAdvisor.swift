import Domain
import Foundation

/// Plan feedback on the on-device model: nothing leaves the phone, so pain work can be included. Its JSON goes through
/// the same decode and gate as the Claude app's reply.
public struct OnDeviceAdvisor: PlanAdvisor {
    /// The model behind a seam: availability, and the prompt in, JSON edits out.
    struct Model: Sendable {
        let available: @Sendable () -> Bool
        let generate: @Sendable (String) async throws -> String
    }

    let model: Model

    init(model: Model) {
        self.model = model
    }

    public var isAvailable: Bool { model.available() }

    public func advise(_ feedback: String, context: PlanContext) async throws -> PlanAdvice {
        let reply = try await model.generate(
            PlanAdvice.prompt(feedback: String(feedback.prefix(2_000)), context: context))
        return try PlanAdvice.decode(reply, context: context).relevant(to: feedback, context: context)
    }
}
