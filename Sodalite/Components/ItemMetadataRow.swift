import SwiftUI

/// Shared metadata display row: year · runtime · rating badge · TMDB / IMDb or ★ score · RT · optional extras
///
/// Separators sit BETWEEN the segments that survived, not in front of each one. Written the other
/// way the row grew a leading dot as soon as everything ahead of a segment dropped out, which the
/// rating switches (Sodalite#127) turn from a rarity into an everyday case.
///
/// A dot also stands between two WORDS only. Where a neighbour draws its own border, that border is
/// the separation already, and a dot beside it lands hard against the edge instead of in a gap
/// (Sodalite#146 round 3 for the format pills, round 4 for the age rating, which is the same kind of
/// box and kept its dots because the row could not tell the two sorts of segment apart).
struct ItemMetadataRow: View {
    let item: MediaItem
    var showRuntime: Bool = true
    /// Segments appended after the built-in ones. A list rather than a closure so a caller with
    /// nothing to add adds nothing: a closure handing back an EmptyView is still a segment, and the
    /// row put a separator in front of it, leaving the line ending on a dot with nothing behind it.
    var extras: [AnyView] = []
    /// Bordered segments, appended last. The format pills are the case: boxes with edges, which
    /// separate themselves. Inside the run `FormatBadgeRow` already separates by spacing.
    var badges: [AnyView] = []
    /// Named scores from Jellyseerr; they replace the server's anonymous star when present.
    var externalRatings: ExternalRatings? = nil
    /// A Jellyseerr ratings fetch is still out, so the star waits for it.
    var awaitingExternalRatings: Bool = false
    /// The viewer's own score, after the public ones, the way Infuse lines them up: an episode's or a
    /// film's as rated, a show's derived from its seasons (`RatingAggregate`).
    var userRating: Double? = nil
    /// Only the scores, for the Infuse header's own ratings line; year, runtime and age rating sit
    /// on the facts line above it there.
    var ratingsOnly: Bool = false
    /// Hackmanit, the film page: every score behind a mark of this height (TMDB and IMDb as their
    /// marks, the viewer's own as the white star the posters carry). nil keeps the text labels.
    var iconHeight: CGFloat? = nil

    @Environment(\.dependencies) private var dependencies

    /// A segment and whether it carries its own border, which is all the row needs to know to place
    /// the dots.
    private struct Segment {
        let view: AnyView
        var isBordered: Bool = false
    }

    /// Where the dots go, over the segments' borders in order. A pure function rather than a
    /// condition inside the body because it is the rule two rounds of this issue were about, and a
    /// rule is worth testing rather than grepping the body for.
    static func needsSeparator(before index: Int, bordered: [Bool]) -> Bool {
        guard index > 0, index < bordered.count else { return false }
        return !bordered[index] && !bordered[index - 1]
    }

    @ViewBuilder
    var body: some View {
        if iconHeight != nil {
            // The film page's line takes the header's own type size, so the marks and the numbers
            // beside them are one height.
            row(spacing: 28)
        } else {
            row(spacing: 12)
                .font(.subheadline)
        }
    }

    private func row(spacing: CGFloat) -> some View {
        let all = segments
        let bordered = all.map(\.isBordered)
        return HStack(spacing: spacing) {
            ForEach(Array(all.enumerated()), id: \.offset) { index, segment in
                if Self.needsSeparator(before: index, bordered: bordered) { separator }
                segment.view
            }
        }
        .foregroundStyle(.primary)
    }

    private var segments: [Segment] {
        var out: [Segment] = []

        if !ratingsOnly, let year = item.productionYear {
            out.append(Segment(view: AnyView(Text(String(year)))))
        }

        // `> 0` and not just non-nil. A file the server could not probe reports a runtime of 0, and
        // "0 Min." is a measurement nobody made (Sodalite#146 round 2, seen on a test file).
        if !ratingsOnly, showRuntime, let runtime = item.runtime, runtime > .zero {
            out.append(Segment(view: AnyView(Text(runtime.durationDisplay))))
        }

        if !ratingsOnly, let rating = item.officialRating {
            out.append(Segment(
                view: AnyView(
                    Text(rating)
                        .metadataBox()
                ),
                isBordered: true
            ))
        }

        let ratings = RatingDisplay.resolve(
            communityRating: item.communityRating,
            criticRating: item.criticRating,
            external: externalRatings,
            awaitingExternal: awaitingExternalRatings
        )
        if let iconHeight {
            out.append(contentsOf: iconSegments(ratings, height: iconHeight))
            guard !ratingsOnly else { return out }
            out.append(contentsOf: extras.map { Segment(view: $0) })
            out.append(contentsOf: badges.map { Segment(view: $0, isBordered: true) })
            return out
        }
        // Hackmanit: one switch per source. TMDB's covers the server's star, which comes from
        // TMDB or TVDB depending on the server's metadata provider.
        let prefs = dependencies.appearancePreferences
        do {
            if prefs.showTMDBRating, let tmdb = ratings.tmdb {
                out.append(Segment(view: AnyView(NamedScoreLabel(source: "TMDB", score: tmdb))))
            }
            if prefs.showIMDbRating, let imdb = ratings.imdb {
                out.append(Segment(view: AnyView(NamedScoreLabel(source: "IMDb", score: imdb))))
            }
            if prefs.showTMDBRating, let star = ratings.community {
                out.append(Segment(view: AnyView(StarScoreLabel(score: star))))
            }
        }
        if let critic = ratings.rottenTomatoes,
           dependencies.appearancePreferences.showCriticRating {
            out.append(Segment(view: AnyView(RottenTomatoesLabel(score: critic))))
        }

        if let userRating {
            out.append(Segment(view: AnyView(UserRatingLabel(rating: userRating))))
        }

        guard !ratingsOnly else { return out }
        out.append(contentsOf: extras.map { Segment(view: $0) })
        out.append(contentsOf: badges.map { Segment(view: $0, isBordered: true) })

        return out
    }

    /// The scores as marks of one height. Bordered, so the row sets them apart by spacing alone.
    private func iconSegments(_ ratings: RatingDisplay, height: CGFloat) -> [Segment] {
        var out: [Segment] = []
        let format = { (score: Double) in String(format: "%.1f", score) }
        // Hackmanit: one switch per source. TMDB's covers the server's star, which comes from
        // TMDB or TVDB depending on the server's metadata provider.
        let prefs = dependencies.appearancePreferences
        do {
            if prefs.showTMDBRating, let tmdb = ratings.tmdb {
                out.append(Segment(view: AnyView(IconScoreLabel(score: format(tmdb)) {
                    RatingSourceMark(source: .tmdb, height: height)
                }), isBordered: true))
            }
            if prefs.showIMDbRating, let imdb = ratings.imdb {
                out.append(Segment(view: AnyView(IconScoreLabel(score: format(imdb)) {
                    RatingSourceMark(source: .imdb, height: height)
                }), isBordered: true))
            }
            if prefs.showTMDBRating, let star = ratings.community {
                out.append(Segment(view: AnyView(IconScoreLabel(score: format(star)) {
                    Image(systemName: "star.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: height, height: height)
                        .foregroundStyle(.yellow)
                }), isBordered: true))
            }
        }
        if let critic = ratings.rottenTomatoes,
           dependencies.appearancePreferences.showCriticRating {
            out.append(Segment(view: AnyView(RottenTomatoesLabel(score: critic, iconHeight: height)), isBordered: true))
        }
        if let userRating {
            out.append(Segment(view: AnyView(IconScoreLabel(score: PosterBadgePills.ratingText(userRating)) {
                Image(systemName: "star.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: height, height: height)
                    .foregroundStyle(.white)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(RatingPickerSheet.label(userRating)))), isBordered: true))
        }
        return out
    }

    private var separator: some View {
        Text("·").foregroundStyle(.secondary)
    }
}

extension View {
    /// The bordered look of a metadata segment (age rating, format pill). The edge is drawn in the
    /// text's own style, so box and label stay one colour wherever the row puts them (Sodalite#171).
    func metadataBox() -> some View {
        font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(.foreground, lineWidth: 1)
            )
    }
}

/// The viewer's own score on a detail page: a filled star in the accent and the number, so it
/// cannot be mistaken for the community's outlined star beside it.
struct UserRatingLabel: View {
    let rating: Double

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "star.fill")
                .foregroundStyle(.tint)
            Text(verbatim: PosterBadgePills.ratingText(rating))
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(RatingPickerSheet.label(rating)))
    }
}
