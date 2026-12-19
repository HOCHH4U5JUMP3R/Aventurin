import SwiftUI

struct SeerrMediaCard: View {
    let media: SeerrMedia
    /// Passed by the caller (same pattern as `MediaCard`); drives the focus stroke.
    var isFocused: Bool = false
    /// A poster from elsewhere (a Trakt list entry carries its own), used instead of the TMDB path.
    var posterURL: URL? = nil
    /// Stored apart from `media` because `SeerrMedia ==` compares only id and type: a status
    /// patch would read as "no change" to SwiftUI's diff and keep the old badge.
    private let mediaInfo: SeerrMediaInfo?

    init(media: SeerrMedia, isFocused: Bool = false, posterURL: URL? = nil) {
        self.media = media
        self.isFocused = isFocused
        self.posterURL = posterURL
        self.mediaInfo = media.mediaInfo
    }

    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var hSizeClass
    /// Same enlargement as `MediaCard`: the two stand in the same rows on Search and read as one
    /// family, so a setting that moved only the Jellyfin half would be the misalignment it fixes.
    private var scale: CGFloat { dependencies.appearancePreferences.cardScale }
    private var cardWidth: CGFloat { LayoutMetrics.current(hSizeClass).posterSize.width * scale }
    private var cardHeight: CGFloat { LayoutMetrics.current(hSizeClass).posterSize.height * scale }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            posterImage
            itemInfo
        }
        .frame(width: cardWidth)
    }

    private var posterImage: some View {
        AsyncCachedImage(
            url: posterURL ?? SeerrImageURL.poster(path: media.posterPath, size: .covering(ImageWidth.card))
        ) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fill)
        } placeholder: {
            ZStack {
                Rectangle()
                    .fill(Color.Theme.surface)
                Image(systemName: iconForType)
                    .font(.system(size: 40))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        // Bounded for the same reason as MediaCard's poster: a fill-scaled image overflows its
        // frame, and the clip above is visual only, so the invisible part stays tappable and
        // covers the neighbour drawn before it (discussion #98).
        .contentShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        .overlay(alignment: .topTrailing) {
            statusMark
        }
        .overlay(
            MediaFocusRing(
                cornerRadius: ArtworkCorner.radius,
                isFocused: isFocused
            )
        )
        .focusTilt(isFocused: isFocused, cornerRadius: ArtworkCorner.radius)
    }

    /// A running download keeps its progress badge; otherwise the mark sits where the library's
    /// watched check does, at its size.
    @ViewBuilder
    private var statusMark: some View {
        let posterWidth = LayoutMetrics.current(hSizeClass).posterSize.width
        if let status = mediaInfo?.displayStatus, status != .unknown {
            let downloading = mediaInfo?.downloadProgress != nil
                && (status == .processing || status == .partiallyAvailable)
            if !downloading, let kind = CatalogStateMark.kind(for: status) {
                CatalogStateMark(kind: kind,
                                 diameter: PosterBadgeMetrics.checkDiameter(posterWidth: posterWidth, scale: scale))
                    .padding(PosterBadgeMetrics.checkInset(posterWidth: posterWidth, scale: scale))
            } else {
                SeerrStatusBadge(status: status, compact: true, progress: mediaInfo?.downloadProgress)
                    .padding(8)
            }
        }
    }

    @Environment(\.mediaCardMarqueeTitle) private var marqueeTitle
    @Environment(\.mediaCardCentersInfo) private var centersInfo

    private var itemInfo: some View {
        VStack(alignment: centersInfo ? .center : .leading, spacing: 2) {
            if marqueeTitle {
                MarqueeText(text: media.displayTitle, isActive: isFocused,
                            alignment: centersInfo ? .center : .leading)
                    .font(.caption)
            } else {
                Text(media.displayTitle)
                    .font(.caption)
                    .lineLimit(1)
            }

            if let year = media.displayYear {
                Text(year)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: centersInfo ? .infinity : nil, alignment: .center)
            }
        }
    }

    private var iconForType: String {
        switch media.mediaType {
        case .movie: "film"
        case .tv: "tv"
        case .person, .unknown: "person"
        }
    }
}
