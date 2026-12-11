import Domain
import Foundation

/// Checks a source's DOI against Crossref. Sends only the DOI. Model-supplied URLs are never fetched from the
/// device (privacy, SSRF): link-only sources stay `unchecked` and only the reviewer can confirm practitioner ones.
public struct CrossrefVerifier: SourceVerifier {
    let http: any HTTPClient
    let retryDelay: Duration

    public init(http: any HTTPClient, retryDelay: Duration = .seconds(2)) {
        self.http = http
        self.retryDelay = retryDelay
    }

    public func verify(_ source: Source) async -> Verification {
        guard let doi = source.doi else { return .unchecked }
        guard doi.wholeMatch(of: /10\.\d{4,9}\/[^\s?#]+/) != nil, !doi.contains("..") else { return .mismatch }
        return await check(doi: doi, against: source)
    }

    func check(doi: String, against source: Source) async -> Verification {
        var request = URLRequest(url: URL(string: "https://api.crossref.org/works/")!.appending(path: doi))
        request.setValue("Crux/1.0", forHTTPHeaderField: "User-Agent")
        var reply = try? await http.data(for: request)
        for _ in 0..<2 where reply?.1.statusCode == 429 {
            try? await Task.sleep(for: retryDelay)
            reply = try? await http.data(for: request)
        }
        guard let (data, response) = reply else { return .unchecked }
        if response.statusCode == 404 { return .mismatch }
        guard response.statusCode == 200, let work = try? JSONDecoder().decode(Envelope.self, from: data).message
        else { return .unchecked }
        return Self.compare(work, with: source)
    }

    static func compare(_ work: Work, with source: Source) -> Verification {
        let title = work.title?.first ?? ""
        if work.updatedBy?.contains(where: { $0.type == "retraction" }) == true
            || title.uppercased().hasPrefix("RETRACTED")
        {
            return .retracted
        }
        let year = work.issued?.dateParts.first?.first
        let cited = Set(source.authors.flatMap(words))
        let authorMatches =
            source.authors.isEmpty
            || (work.author ?? []).contains { $0.family.map { !cited.isDisjoint(with: words($0)) } ?? false }
        let matches =
            similarity(title, source.title) >= 0.6 && year.map { abs($0 - source.year) <= 1 } == true && authorMatches
        return matches ? .resolved : .mismatch
    }

    static func words(_ s: String) -> Set<Substring> {
        Set(s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }))
    }

    /// Jaccard similarity of lowercase word sets.
    static func similarity(_ a: String, _ b: String) -> Double {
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
