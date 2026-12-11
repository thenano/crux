// Dev-only: runs the research pipeline for each goal and writes reviewed Programs as JSON seeds.
// Auth: `ant auth login` once; a fresh token is fetched per goal.
// Usage: swift run crux-seed <goals.txt> <out-dir> [research-model] [review-model]
import Domain
import Foundation
import Platform

final class Meter: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [AIUsage] = []

    func add(_ usage: AIUsage) { lock.withLock { items.append(usage) } }
    func drain() -> [AIUsage] {
        lock.withLock {
            defer { items = [] }; return items
        }
    }
}

/// Keeps what the reviewer saw (verified sources) and said, to explain a gate rejection.
final class RecordingReviewer: SourceReviewer, @unchecked Sendable {
    let inner: any SourceReviewer
    private let lock = NSLock()
    private var last: (Program, Review)?

    init(_ inner: any SourceReviewer) { self.inner = inner }

    func review(_ program: Program) async throws -> Review {
        let review = try await inner.review(program)
        lock.withLock { last = (program, review) }
        return review
    }

    func take() -> (Program, Review)? {
        lock.withLock {
            defer { last = nil }; return last
        }
    }
}

final class Recorder: @unchecked Sendable {
    var current: RecordingReviewer?

    func reset(_ reviewer: any SourceReviewer) -> RecordingReviewer {
        let recording = RecordingReviewer(reviewer)
        current = recording
        return recording
    }
}

struct Rejected: Encodable {
    let error: String
    let program: Program
    let review: Review
}

func token() throws -> String {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["ant", "auth", "print-credentials", "--access-token"]
    process.standardOutput = pipe
    try process.run()
    process.waitUntilExit()
    let value = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard process.terminationStatus == 0, !value.isEmpty else { throw CocoaError(.userCancelled) }
    return value
}

func summary(_ usage: [AIUsage]) -> (String, Double) {
    let cost = usage.compactMap(\.estimatedCost).reduce(0, +)
    let input = usage.map(\.inputTokens).reduce(0, +)
    let output = usage.map(\.outputTokens).reduce(0, +)
    let cached = usage.map(\.cacheReadTokens).reduce(0, +)
    let searches = usage.map(\.webSearches).reduce(0, +)
    let models = Set(usage.map(\.model)).sorted().joined(separator: ",")
    return (
        "\(usage.count) calls [\(models)], in \(input), out \(output), cache read \(cached), searches \(searches), ~$"
            + String(format: "%.2f", cost), cost
    )
}

setvbuf(stdout, nil, _IOLBF, 0)  // line-buffered, so progress shows while writing to a file
let args = CommandLine.arguments
guard (3...5).contains(args.count) else {
    FileHandle.standardError.write(
        Data("usage: crux-seed <goals.txt> <out-dir> [research-model] [review-model]\n".utf8))
    exit(2)
}
let goals = try String(contentsOfFile: args[1], encoding: .utf8)
    .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
let out = URL(fileURLWithPath: args[2], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let config = URLSessionConfiguration.ephemeral
config.timeoutIntervalForRequest = 900
let http = URLSessionHTTPClient(session: URLSession(configuration: config))
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
let meter = Meter()
let recorder = Recorder()
var models = ResearchModels()
if args.count > 3 { models.research = args[3] }
if args.count > 4 { models.review = args[4] }
print("models: research \(models.research), review \(models.review)")

var failed = 0
var total = 0.0
for goal in goals {
    let slug = goal.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "-")
    print("→ \(goal)")
    do {
        let credential = Credential.bearer(try token())
        func client(_ model: String) -> AnthropicClient {
            AnthropicClient(http: http, credential: credential, model: model, onUsage: meter.add)
        }
        let pipeline = ResearchPipeline(
            researcher: ClaudeResearcher(client: client(models.research)), verifier: CrossrefVerifier(http: http),
            reviewer: recorder.reset(ClaudeReviewer(client: client(models.review))))
        var program = try await pipeline.run(ResearchRequest(goal: goal, experience: .intermediate, ageBand: .adult))
        program.goal = goal  // the model rewrites it as a description; keep the stable name
        try encoder.encode(program).write(to: out.appending(path: "\(slug).json"))
        let grades = program.exercises.map { "\($0.id)=\(program.grade(of: $0.id))" }.joined(separator: ", ")
        print("  ok: \(program.exercises.count) exercises, \(program.sources.count) sources [\(grades)]")
    } catch {
        failed += 1
        print("  failed: \(error)")
        if let (program, review) = recorder.current?.take() {
            try? encoder.encode(Rejected(error: "\(error)", program: program, review: review))
                .write(to: out.appending(path: "\(slug).rejected.json"))
        }
    }
    let (line, cost) = summary(meter.drain())
    total += cost
    print("  usage: \(line)")
}
print("total ~$" + String(format: "%.2f", total) + " (list-price estimate), \(failed) failed")
exit(failed == 0 ? 0 : 1)
