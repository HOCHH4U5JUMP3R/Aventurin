import Foundation

// MARK: - Media Segments

/// `/MediaSegments/{itemId}` intro/outro/recap/commercial markers; native on Jellyfin 10.10+, intro-skipper plugin on 10.9.
struct MediaSegmentsResponse: Codable, Sendable {
    let items: [MediaSegment]
    let totalRecordCount: Int?

    enum CodingKeys: String, CodingKey {
        case items = "Items"
        case totalRecordCount = "TotalRecordCount"
    }
}

struct MediaSegment: Codable, Sendable, Identifiable {
    let id: String
    let itemId: String
    let type: SegmentType
    let startTicks: Int64
    let endTicks: Int64

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case itemId = "ItemId"
        case type = "Type"
        case startTicks = "StartTicks"
        case endTicks = "EndTicks"
    }
}

enum SegmentType: String, Codable, Sendable {
    case intro = "Intro"
    case outro = "Outro"
    case preview = "Preview"
    case recap = "Recap"
    case commercial = "Commercial"
    case unknown

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self = SegmentType(rawValue: raw) ?? .unknown
    }
}

// MARK: - Intro Skipper plugin

/// Aventurin: `/Episode/{id}/IntroSkipperSegments`, keyed by "Introduction", "Credits", "Recap",
/// "Preview". Times are seconds; `Valid` is false where the plugin found nothing.
struct IntroSkipperSegmentDTO: Decodable, Sendable {
    let valid: Bool?
    let introStart: Double?
    let introEnd: Double?

    enum CodingKeys: String, CodingKey {
        case valid = "Valid"
        case introStart = "IntroStart"
        case introEnd = "IntroEnd"
    }

    nonisolated var range: Range<Duration>? {
        guard valid != false, let introStart, let introEnd, introEnd > introStart else { return nil }
        let start = Duration.milliseconds(Int64(introStart * 1000))
        let end = Duration.milliseconds(Int64(introEnd * 1000))
        return start..<end
    }
}
