import Domain
import Foundation

/// Checks a source against Crossref (DOI) or by fetching its URL. Sends only the DOI or URL.
public struct CrossrefVerifier: SourceVerifier {
    let http: any HTTPClient

    public init(http: any HTTPClient) {
        self.http = http
    }

    public func verify(_ source: Source) async -> Verification {
        if let doi = source.doi { return await check(doi: doi, against: source) }
        if let url = source.url { return await check(url: url) }
        return .unchecked
    }

    func check(doi: String, against source: Source) async -> Verification {
        var request = URLRequest(url: URL(string: "https://api.crossref.org/works/")!.appending(path: doi))
        request.setValue("Crux/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await http.data(for: request) else { return .unchecked }
        if response.statusCode == 404 { return .mismatch }
        guard response.statusCode == 200, let work = try? JSONDecoder().decode(Envelope.self, from: data).message
        else { return .unchecked }
        return Self.compare(work, with: source)
    }

    func check(url: URL) async -> Verification {
        guard ["https", "http"].contains(url.scheme?.lowercased()) else { return .mismatch }
        guard let (_, response) = try? await http.data(for: URLRequest(url: url)) else { return .unchecked }
        switch response.statusCode {
        case 200..<400: return .resolved
        case 404, 410: return .mismatch
        default: return .unchecked
        }
    }

    static func compare(_ work: Work, with source: Source) -> Verification {
        let title = work.title?.first ?? ""
        if work.updatedBy?.contains(where: { $0.type == "retraction" }) == true
            || title.uppercased().hasPrefix("RETRACTED")
        {
            return .retracted
        }
        let year = work.issued?.dateParts.first?.first
        let cited = source.authors.joined(separator: " ").lowercased()
        let authorMatches =
            source.authors.isEmpty
            || (work.author ?? []).contains { $0.family.map { cited.contains($0.lowercased()) } ?? false }
        let matches =
            similarity(title, source.title) >= 0.6 && year.map { abs($0 - source.year) <= 1 } == true && authorMatches
        return matches ? .resolved : .mismatch
    }

    /// Jaccard similarity of lowercase word sets.
    static func similarity(_ a: String, _ b: String) -> Double {
        func words(_ s: String) -> Set<Substring> {
            Set(s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }))
        }
        let (x, y) = (words(a), words(b))
        guard !x.isEmpty || !y.isEmpty else { return 0 }
        return Double(x.intersection(y).count) / Double(x.union(y).count)
    }

    struct Envelope: Decodable {
        let message: Work
    }

    struct Work: Decodable {
        let title: [String]?
        let author: [Author]?
        let issued: Issued?
        let updatedBy: [Update]?

        enum CodingKeys: String, CodingKey {
            case title, author, issued
            case updatedBy = "updated-by"
        }
    }

    struct Author: Decodable {
        let family: String?
    }

    struct Issued: Decodable {
        let dateParts: [[Int]]

        enum CodingKeys: String, CodingKey {
            case dateParts = "date-parts"
        }
    }

    struct Update: Decodable {
        let type: String
    }
}
