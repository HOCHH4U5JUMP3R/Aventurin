import SwiftUI

/// The scores a detail page fetched from Jellyseerr for a library title: TMDB's vote average, IMDb's
/// rating (movies only, Seerr has no IMDb source for series) and the Tomatometer.
struct ExternalRatings: Equatable, Sendable {
    var tmdb: Double?
    var imdb: Double?
    var rottenTomatoes: Int?
}

/// What the metadata line draws. TMDB and IMDb are named; `community` is the server's anonymous star,
/// whose source depends on the server's metadata provider (TMDB by default, IMDb with OMDb), so it
/// only stands in when no named score is there.
struct RatingDisplay: Equatable {
    var tmdb: Double?
    var imdb: Double?
    var community: Double?
    var rottenTomatoes: Int?

    /// `awaitingExternal`: a Seerr fetch is still out. The star holds back meanwhile, because when the
    /// named scores land it would vanish again, and swapping a segment out reads worse than one appearing.
    /// `Int($0)` traps on a huge or non-finite server double (audit CMP-204); anything unusable is nil.
    private static func percent(_ value: Double) -> Int? {
        value.isFinite ? Int(min(max(value, 0), 100)) : nil
    }

    static func resolve(
        communityRating: Double?,
        criticRating: Double?,
        external: ExternalRatings?,
        awaitingExternal: Bool
    ) -> RatingDisplay {
        let tmdb = external?.tmdb.flatMap { $0 > 0 ? $0 : nil }
        let imdb = external?.imdb.flatMap { $0 > 0 ? $0 : nil }
        let named = tmdb != nil || imdb != nil
        return RatingDisplay(
            tmdb: tmdb,
            imdb: imdb,
            community: (named || awaitingExternal) ? nil : communityRating.flatMap { $0 > 0 ? $0 : nil },
            rottenTomatoes: criticRating.flatMap(Self.percent) ?? external?.rottenTomatoes
        )
    }
}

/// "TMDB 7.8" / "IMDb 7.6": the source as a bold label in front of the score, in the row's own colour
/// (the metadata line is one colour, upstream#171). Text rather than the brands' logo artwork.
struct NamedScoreLabel: View {
    let source: String
    let score: Double

    var body: some View {
        HStack(spacing: 5) {
            Text(verbatim: source)
                .font(.caption.weight(.heavy))
            Text(String(format: "%.1f", score))
        }
    }
}

/// The server's anonymous star score.
struct StarScoreLabel: View {
    let score: Double

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill")
                .foregroundStyle(.yellow)
                .font(.caption)
            Text(String(format: "%.1f", score))
        }
    }
}

/// Tomatometer with the jellyfin-web fresh/rotten artwork, split at 60.
struct RottenTomatoesLabel: View {
    let score: Int
    var iconHeight: CGFloat = 20

    var body: some View {
        HStack(spacing: 5) {
            Image(score >= 60 ? "RTFresh" : "RTRotten")
                .resizable()
                .renderingMode(.original)
                .aspectRatio(contentMode: .fit)
                .frame(height: iconHeight)
            Text(verbatim: "\(score) %")
        }
    }
}


/// Aventurin: the film page's rating line draws its sources as marks of one height instead of words.
/// Drawn rather than shipped as artwork: TMDB's teal-to-blue plate and IMDb's yellow one with the
/// name set in them, which reads as the brand at the size of a line of text.
struct RatingSourceMark: View {
    enum Source { case tmdb, imdb }
    let source: Source
    let height: CGFloat

    var body: some View {
        switch source {
        case .tmdb:
            Text(verbatim: "TMDB")
                .font(.system(size: height * 0.58, weight: .black))
                .foregroundStyle(Color(red: 0.05, green: 0.15, blue: 0.25))
                .padding(.horizontal, height * 0.28)
                .frame(height: height)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.56, green: 0.81, blue: 0.63), Color(red: 0.0, green: 0.71, blue: 0.89)],
                        startPoint: .leading, endPoint: .trailing
                    ),
                    in: RoundedRectangle(cornerRadius: height * 0.22, style: .continuous)
                )
        case .imdb:
            Text(verbatim: "IMDb")
                .font(.system(size: height * 0.6, weight: .black))
                .foregroundStyle(.black)
                .padding(.horizontal, height * 0.24)
                .frame(height: height)
                .background(Color(red: 0.96, green: 0.77, blue: 0.09),
                            in: RoundedRectangle(cornerRadius: height * 0.18, style: .continuous))
        }
    }
}

/// A score behind a mark of the line's icon height: the source marks, the community star, the
/// Tomatometer and the viewer's own white star all line up at one size.
struct IconScoreLabel<Icon: View>: View {
    let score: String
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        HStack(spacing: 8) {
            icon()
            Text(verbatim: score)
                .monospacedDigit()
        }
    }
}
