import Foundation

/// What the player may offer to skip in one item. Every range is a span of the item's own timeline.
/// Backends fill what they know and leave the rest empty.
nonisolated struct SkipSegments: Sendable, Equatable {
    var intro: Range<Duration>?
    /// The closing credits. Jellyfin calls this segment "Outro".
    var credits: Range<Duration>?
    var recap: Range<Duration>?
    /// Every break, sorted by start: a recording has one per break.
    var commercials: [Range<Duration>] = []

    static let none = SkipSegments()
}

extension Range where Bound == Duration {
    nonisolated var startSeconds: Double { lowerBound.inSeconds }
    nonisolated var endSeconds: Double { upperBound.inSeconds }
}

// MARK: - IntroDB (Aventurin)

/// Community intro, recap and credits timings from IntroDB (introdb.app), the database Infuse reads
/// for servers that have no markers of their own. Keyed by the show's IMDb id plus season and
/// episode; reading needs no key. A segment no one has timed comes back null.
nonisolated enum IntroDBLookup {
    private struct Response: Decodable {
        struct Segment: Decodable {
            let start_ms: Double?
            let end_ms: Double?
            let start_sec: Double?
            let end_sec: Double?

            var range: Range<Duration>? {
                guard let startMs = start_ms ?? start_sec.map({ $0 * 1000 }),
                      let endMs = end_ms ?? end_sec.map({ $0 * 1000 }),
                      endMs > startMs else { return nil }
                let lower = Duration.milliseconds(Int64(startMs))
                let upper = Duration.milliseconds(Int64(endMs))
                return lower..<upper
            }
        }
        let intro: Segment?
        let recap: Segment?
        let outro: Segment?
    }

    static func segments(imdbID: String, season: Int, episode: Int) async -> SkipSegments? {
        var components = URLComponents(string: "https://api.introdb.app/segments")
        components?.queryItems = [
            URLQueryItem(name: "imdb_id", value: imdbID),
            URLQueryItem(name: "season", value: String(season)),
            URLQueryItem(name: "episode", value: String(episode)),
        ]
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        var result = SkipSegments()
        result.intro = decoded.intro?.range
        result.recap = decoded.recap?.range
        result.credits = decoded.outro?.range
        return result
    }
}
