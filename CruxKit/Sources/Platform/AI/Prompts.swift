import Domain
import Foundation

/// Instructions for the research and review passes. Shared by the API and Claude-app handoff.
enum Prompts {
    static let research = """
        You design evidence-based training and rehabilitation programs for a climbing training app.
        Research the goal with web search before answering. Every exercise must be backed by at least one claim, \
        and every claim must cite sources you actually found and read. Never invent a source, author, year, DOI or URL; \
        omit anything you cannot cite. Give the DOI whenever one exists.
        Prefer systematic reviews and randomised trials. Practitioner sources (Tyler Nelson / Camp4 Human Performance, \
        Lattice Training, Eva López, Anderson brothers, Eric Hörst, Hooper's Beta) are allowed for climbing-specific \
        methods: mark them kind "practitioner".
        List equipment variants per exercise, most preferred first, including a no-equipment or band variant when one \
        is valid. Use short lowercase equipment names. Prefer variants the user has.
        Dose conservatively for rehab: pain ≤ 3/10 during and settled by next morning. Do not diagnose. \
        Use kebab-case ids. Exercise and source ids must be unique.
        """

    static let review = """
        You are an independent reviewer checking a training program's evidence. For every source: use web search or \
        fetch to confirm it exists and says what is claimed; classify it; note sample size and conflicts of interest; \
        mark credible false if it is fabricated, misquoted, predatory, retracted or does not support its claims. \
        Then grade each claim, in the given order, by the best credible source behind it: high (consistent systematic \
        reviews or RCTs), moderate (RCTs with limits), low (cohort or case series), practitioner (expert protocol), \
        opinion, or unsupported.
        """

    static func research(_ request: ResearchRequest) throws -> String {
        "Research a program for this request:\n" + (try json(request))
    }

    static func review(_ program: Program) throws -> String {
        let claims = program.claims.enumerated().map {
            "\($0.offset + 1). \($0.element.statement) [\($0.element.sourceIDs.joined(separator: ", "))]"
        }
        let sources = program.sources.map {
            "- \($0.id): \($0.authors.joined(separator: ", ")) (\($0.year)). \($0.title). doi: \($0.doi ?? "none"), url: \($0.url?.absoluteString ?? "none")"
        }
        return "Claims:\n" + claims.joined(separator: "\n") + "\n\nSources:\n" + sources.joined(separator: "\n")
    }

    static func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
