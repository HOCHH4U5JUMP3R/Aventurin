import SwiftUI

/// Sub-components extracted from SeriesDetailView. SeasonTab receives the season-bar FocusState as a parameter, so nothing here reaches into the view's focus state.

// MARK: - Season Tab

struct SeasonTab: View {
    let id: String
    let name: String
    let isSelected: Bool
    /// A season only Seerr knows; marked so the bar says it holds nothing to play.
    var isAnnounced: Bool = false
    /// The season's own poster. nil draws a placeholder with the season's glyph.
    var imageURL: URL? = nil
    /// The season's derived rating (`RatingAggregate`), drawn as the star pill in the top-left corner.
    var rating: Double? = nil
    /// Every episode watched: the check in the top-right corner, as on every other poster.
    var isPlayed: Bool = false
    /// Aventurin: the cover alone, or (off) the season's name alone, as the settings choose.
    var showsPoster: Bool = true
    var focusedID: FocusState<String?>.Binding
    let action: () -> Void

    @Environment(\.horizontalSizeClass) private var hSizeClass
    private var isFocused: Bool { focusedID.wrappedValue == id }

    /// Infuse's season shelf: posters a size under the library's, so a whole season run fits one
    /// screen width above the episodes.
    static func posterSize(_ hSizeClass: UserInterfaceSizeClass?) -> CGSize {
        let base = LayoutMetrics.current(hSizeClass).posterSize
        return CGSize(width: (base.width * 0.6).rounded(), height: (base.height * 0.6).rounded())
    }

    private var size: CGSize { Self.posterSize(hSizeClass) }
    /// The check and the star a size under the library's, for the smaller season covers.
    private static let badgeScale: CGFloat = 0.8
    private var tierPosterWidth: CGFloat { LayoutMetrics.current(hSizeClass).posterSize.width }

    var body: some View {
        Button { action() } label: {
            if showsPoster {
                poster
            } else {
                nameLabel
            }
        }
        .buttonStyle(SeasonTabButtonStyle())
        .focused(focusedID, equals: id)
        .accessibilityLabel(Text(name))
        .accessibilityValue(rating.map { RatingPickerSheet.label($0) } ?? "")
    }

    /// The season's name on its own, for the shelf without covers.
    private var nameLabel: some View {
        HStack(spacing: 6) {
            if isAnnounced {
                Image(systemName: "calendar")
                    .font(.caption2)
            }
            Text(name)
                .lineLimit(1)
        }
        .font(.callout)
        .fontWeight(isSelected ? .semibold : .regular)
        .foregroundStyle(isSelected || isFocused ? .primary : .secondary)
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.Theme.surface))
        .overlay {
            if isSelected && !isFocused {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.white.opacity(0.85), lineWidth: 2)
            }
        }
        .overlay(MediaFocusRing(cornerRadius: 12, isFocused: isFocused))
    }

    private var poster: some View {
        AsyncCachedImage(url: imageURL) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fill)
        } placeholder: {
            ZStack {
                Rectangle().fill(Color.Theme.surface)
                Image(systemName: isAnnounced ? "calendar" : "tv")
                    .font(.system(size: 30))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: size.width, height: size.height)
        .opacity(isAnnounced ? 0.5 : 1)
        .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        .overlay(alignment: .topLeading) {
            if let rating {
                // As tall and as far in as the check opposite, its mirror image.
                PosterBadgePills(
                    pills: [],
                    fontSize: PosterBadgeMetrics.fontSize(posterWidth: tierPosterWidth, scale: Self.badgeScale),
                    rating: rating,
                    markSize: PosterBadgeMetrics.checkDiameter(posterWidth: tierPosterWidth, scale: Self.badgeScale),
                    markInset: PosterBadgeMetrics.checkInset(posterWidth: tierPosterWidth, scale: Self.badgeScale)
                )
            }
        }
        .overlay(alignment: .topTrailing) {
            // A hair under the star: the round check reads a touch larger at the same height.
            ArtworkStateBadges(isPlayed: isPlayed, posterWidth: tierPosterWidth, scale: Self.badgeScale * 0.99)
        }
        // The season on screen keeps a white edge, so the shelf says which season the episodes
        // below belong to even while focus is elsewhere; focus draws the app's own ring over it.
        .overlay {
            if isSelected && !isFocused {
                RoundedRectangle(cornerRadius: ArtworkCorner.radius)
                    .strokeBorder(Color.white.opacity(0.85), lineWidth: 2)
            }
        }
        .overlay(MediaFocusRing(cornerRadius: ArtworkCorner.radius, isFocused: isFocused))
        .focusTilt(isFocused: isFocused, cornerRadius: ArtworkCorner.radius)
    }
}

// MARK: - Button Styles

struct EpisodeCardButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        // Stroke drawn inside EpisodeLandscapeCard so it hugs the thumbnail only, not the caption below.
        configuration.label
            .focusResponse(.card, isFocused: isFocused)
    }
}

struct SeasonTabButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        // The ring is drawn by SeasonTab around the poster only, so the name under it stays outside
        // the ring, the same as the episode cards next door.
        configuration.label
            .focusResponse(.card, isFocused: isFocused)
    }
}

// MARK: - Episode Landscape Card

/// Loading placeholder mirroring EpisodeLandscapeCard's 360x202 thumbnail + caption lines, with one sweeping highlight.
struct EpisodeSkeletonCard: View {
    @State private var shimmer = false

    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var hSizeClass
    private var cardSize: CGSize {
        LayoutMetrics.current(hSizeClass)
            .tileSize(cardScale: dependencies.appearancePreferences.cardScale)
    }

    /// What is left for the artwork once the ring has its margin. The CARD keeps `cardSize`, so the
    /// row's spacing, the scroll aim and every tile measurement stay exactly where they were.
    private var artworkSize: CGSize {
        CGSize(width: cardSize.width - 2 * EpisodeCardStroke.ringMargin,
               height: cardSize.height - 2 * EpisodeCardStroke.ringMargin)
    }
    private var synopsisWidth: CGFloat { cardSize.width - 28 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.Theme.surface)
                .frame(width: cardSize.width, height: cardSize.height)
                .overlay(shimmerOverlay.clipShape(RoundedRectangle(cornerRadius: 12)))

            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.Theme.surface)
                    .frame(width: min(220, cardSize.width), height: 14)
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.Theme.surface)
                    .frame(width: min(90, cardSize.width), height: 11)
            }
            .frame(width: cardSize.width, alignment: .leading)

            // Synopsis placeholder at EpisodeSynopsisBox's three-line height so the row keeps its height on swap.
            Text(" ")
                .font(.caption)
                .lineLimit(3, reservesSpace: true)
                .frame(width: synopsisWidth, alignment: .topLeading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.Theme.surface))
                .overlay(shimmerOverlay.clipShape(RoundedRectangle(cornerRadius: 12)))
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: false)) {
                shimmer = true
            }
        }
    }

    private var shimmerOverlay: some View {
        LinearGradient(
            colors: [.clear, Color.white.opacity(0.08), .clear],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(width: 180)
        .offset(x: shimmer ? cardSize.width : -180)
    }
}

struct EpisodeLandscapeCard: View {
    let episode: MediaItem
    let imageURL: URL?

    /// The episode the page's Play button acts on, resolved by the page's own playTarget so the ring and the button cannot claim different cards.
    var isPlayTarget: Bool = false

    /// Aventurin: the card the row returns to, marked with the white edge the season shelf uses
    /// while focus is elsewhere.
    var isMarked: Bool = false

    /// Passed explicitly (focusedEpisodeID == episode.id): @Environment(\.isFocused) in a Button label is unreliable on tvOS.
    var isFocused: Bool = false

    /// Passed explicitly so the badge live-updates from the VM override map (the immutable episode user state wouldn't change in-session).
    var isPlayed: Bool = false

    /// Same reason as isPlayed; also the only feedback the context-menu favorite toggle has.
    var isFavorite: Bool = false

    /// The viewer's own watched or unwatched mark from this session, which is a different fact from
    /// `isPlayed` and the only one that may hide the resume indicator (`DetailViewModel.wasMarkedPlayedInSession`).
    var justMarkedPlayed: Bool = false

    /// The viewer's own rating with this session's change applied, the star pill top left as on
    /// the posters (Infuse's episode shelf).
    var rating: Double? = nil

    /// Infuse's episode shelf: "2 · Mailman" over a shade at the bottom of the still, nothing
    /// under the card.
    var captionOverlay: Bool = false

    /// Set for an episode only Seerr knows: the artwork dims and a label says why it cannot play.
    var seerrBadge: SeerrEpisodeBadge?

    @Environment(\.appearanceTheme) private var appearanceTheme
    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.locale) private var locale
    private var spoilerPolicy: SpoilerPolicy {
        dependencies.spoilerPolicy(userID: appState.activeUser?.id)
    }
    private var cardSize: CGSize {
        LayoutMetrics.current(hSizeClass)
            .tileSize(cardScale: dependencies.appearancePreferences.cardScale)
    }

    /// What is left for the artwork once the ring has its margin. The CARD keeps `cardSize`, so the
    /// row's spacing, the scroll aim and every tile measurement stay exactly where they were.
    private var artworkSize: CGSize {
        CGSize(width: cardSize.width - 2 * EpisodeCardStroke.ringMargin,
               height: cardSize.height - 2 * EpisodeCardStroke.ringMargin)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                AsyncCachedImage(url: imageURL) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } placeholder: {
                    Rectangle()
                        .fill(Color.Theme.surface)
                        .overlay(
                            Image(systemName: "play.rectangle")
                                .font(.system(size: 30))
                                .foregroundStyle(.tertiary)
                        )
                }
                .frame(width: artworkSize.width, height: artworkSize.height)
                // upstream#50: veiled before the clip, else the blur bleeds past the tile edge and
                // eats the focus stroke. Progress bar and badges stay sharp, they are the user's
                // own state rather than content.
                .spoilerVeil(for: episode, style: .image)
                .opacity(seerrBadge == nil ? 1 : 0.45)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    // Outer stroke (MediaCard pattern): no inner bite, leaves the progress bar fully visible.
                    RoundedRectangle(cornerRadius: 12 + strokeWidth)
                        .strokeBorder(strokeStyle, lineWidth: strokeWidth)
                        .padding(-strokeWidth)
                        .animation(.easeInOut(duration: 0.2), value: isFocused)
                )
                .overlay {
                    if isMarked && !isFocused {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(Color.white.opacity(0.85), lineWidth: 2)
                    }
                }

                if captionOverlay {
                    overlayCaption
                }

                if let fraction = resumeFraction {
                    ResumeProgressBar(fraction: fraction,
                                      remaining: remainingLabel,
                                      posterWidth: LayoutMetrics.current(hSizeClass).posterSize.width,
                                      labelScale: 0.5)
                        .frame(width: artworkSize.width, height: artworkSize.height)
                }

                ArtworkStateBadges(
                    isFavorite: isFavorite,
                    isPlayed: isPlayed,
                    posterWidth: LayoutMetrics.current(hSizeClass).posterSize.width
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)

                if seerrBadge == nil, let rating {
                    // As tall and as far in as the check opposite, its mirror image.
                    let tierWidth = LayoutMetrics.current(hSizeClass).posterSize.width
                    PosterBadgePills(
                        pills: [],
                        fontSize: PosterBadgeMetrics.fontSize(posterWidth: tierWidth, scale: 1),
                        rating: rating,
                        markSize: PosterBadgeMetrics.checkDiameter(posterWidth: tierWidth, scale: 1),
                        markInset: PosterBadgeMetrics.checkInset(posterWidth: tierWidth, scale: 1)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }

                if let seerrBadge {
                    Label(seerrBadge.title, systemImage: seerrBadge.systemImage)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.Theme.scrim))
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .frame(width: artworkSize.width, height: artworkSize.height)
            .focusTilt(isFocused: isFocused, cornerRadius: 12)
            // The ring's room, inside the card rather than outside it.
            .padding(EpisodeCardStroke.ringMargin)

            if !captionOverlay {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    // No separator glyph: the accent colour is what sets the token off the title here.
                    let token = EpisodeMetadataFormatter.seasonEpisode(season: nil,
                                                                       episode: episode.indexNumber)
                    if !token.isEmpty {
                        Text(verbatim: token)
                            .font(.caption)
                            .foregroundStyle(.tint)
                            .fontWeight(.semibold)
                    }
                    // A veiled name next to its own number token says nothing, so it draws nothing.
                    if let title = spoilerPolicy.visibleTitle(of: episode) {
                        Text(title)
                            .font(.caption)
                            .lineLimit(1)
                    } else if token.isEmpty {
                        Text(spoilerPolicy.displayName(of: episode))
                            .font(.caption)
                            .lineLimit(1)
                    }
                }

                // The total stays on a started episode too (upstream#193): the badge on the
                // artwork is the time left, this line is the episode's length, and the badge
                // drops out where the locale's label does not fit beside the track.
                if let detail = EpisodeAirDate.detailLine(
                    runtime: episode.runtime?.durationDisplay,
                    airDate: EpisodeAirDate.label(for: episode.premiereDay, locale: locale)
                ) {
                    Text(verbatim: detail)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            // Inset with the artwork above it, so the episode number still starts on its left edge.
            .frame(width: artworkSize.width, alignment: .leading)
            .padding(.horizontal, EpisodeCardStroke.ringMargin)
            }
        }
    }

    /// "2 · Mailman" on a shade along the still's bottom edge, above the resume bar.
    private var overlayCaption: some View {
        let number = episode.indexNumber.map { "\($0) · " } ?? ""
        let title = spoilerPolicy.visibleTitle(of: episode) ?? (number.isEmpty ? spoilerPolicy.displayName(of: episode) : "")
        return ZStack(alignment: .bottom) {
            // Aventurin: a light shade along the still's bottom, the title centred over it.
            LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom)
            // Runs past under focus when too long, like every card title.
            MarqueeText(text: number + title, isActive: isFocused, alignment: .center)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
                .padding(.horizontal, 12)
                .padding(.bottom, resumeFraction == nil ? 12 : 26)
        }
        .frame(width: artworkSize.width, height: artworkSize.height)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .allowsHitTesting(false)
    }

    /// Capsule and label go together, and both read the session's own mark-watched rather than
    /// `isPlayed`: marking an episode watched in the context menu has to clear the indicator without
    /// a refetch, while a server `played` that came WITH a position is a re-watch and keeps it.
    private var resumeFraction: Double? {
        guard !justMarkedPlayed else { return nil }
        return ResumeIndicator.fraction(playedPercentage: episode.userState?.playedPercentage,
                                        position: episode.userState?.position)
    }

    private var remainingLabel: String? {
        guard !justMarkedPlayed else { return nil }
        return episode.resumeRemaining?.durationDisplay
    }

    private var stroke: EpisodeCardStroke {
        .role(isFocused: isFocused, isPlayTarget: isPlayTarget)
    }

    /// Focus takes the semantic media role, the play target a green that is neither of the two accent
    /// roles on this row (the tint on the episode token, the focus role on the ring next door).
    private var strokeStyle: AnyShapeStyle {
        switch stroke {
        case .focused: return AnyShapeStyle(appearanceTheme.palette.focus.color)
        case .playTarget: return AnyShapeStyle(Color.Theme.success.opacity(0.8))
        case .none: return AnyShapeStyle(Color.clear)
        }
    }

    private var strokeWidth: CGFloat { stroke.lineWidth }
}

/// Why an episode card from Seerr cannot be played.
enum SeerrEpisodeBadge {
    /// Airs today or later, or has no date yet.
    case upcoming
    /// Aired, but its season is not in the library.
    case notInLibrary

    var title: LocalizedStringKey {
        switch self {
        case .upcoming: "home.upcoming"
        case .notInLibrary: "detail.episode.notInLibrary"
        }
    }

    var systemImage: String {
        switch self {
        case .upcoming: "calendar"
        case .notInLibrary: "tray.and.arrow.down"
        }
    }
}

/// The episode card's second line: its length and the day it aired, `45m · Mar 12, 2024`.
enum EpisodeAirDate {
    /// The day as the server wrote it. Built in a calendar of the device's own zone and printed in
    /// that same zone, so Jellyfin's UTC midnight never shows a day early west of UTC.
    static func label(for day: DateComponents?, locale: Locale, calendar: Calendar = .current) -> String? {
        guard let day, day.year != nil, day.month != nil, day.day != nil else { return nil }
        var calendar = calendar
        calendar.locale = locale
        guard let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))
        else { return nil }
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    static func detailLine(runtime: String?, airDate: String?) -> String? {
        let parts = [runtime, airDate].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Episode Synopsis Box

/// Navigable per-card synopsis box (mirrors ExpandableTextBox). Always reserves three lines so columns stay equal height; an overview-less episode renders non-focusable reserved space, no focusable-but-empty dead end.
struct EpisodeSynopsisBox: View {
    let episode: MediaItem
    let text: String
    @State private var showFullText = false
    @FocusState private var isFocused: Bool

    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState

    private var isSpoilerHidden: Bool {
        SpoilerReveal.isHidden(episode, dependencies: dependencies, appState: appState)
    }
    /// Matches the episode card width (card width minus the 14pt horizontal padding each side) so
    /// the synopsis column lines up under its card, Large Cards included: the padding stays put and
    /// the text column takes the growth, so the box still measures exactly one card.
    private var synopsisWidth: CGFloat {
        LayoutMetrics.current(hSizeClass)
            .tileSize(cardScale: dependencies.appearancePreferences.cardScale).width - 28
    }

    private var hasText: Bool { !text.isEmpty }

    var body: some View {
        Group {
            if hasText {
                Text(text)
            } else {
                // Visible placeholder, not an invisible spacer: an overview-less column looks broken next to filled ones (upstream#15). Non-focusable, nothing to expand.
                Text("detail.noDescription")
                    .italic()
            }
        }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(3, reservesSpace: true)
            .multilineTextAlignment(.leading)
            .frame(width: synopsisWidth, alignment: .topLeading)
            // upstream#50: only the text is veiled, so the material and the focus stroke stay sharp.
            .spoilerVeil(for: episode, style: .text)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                // Material base for the full-bleed backdrop redesign (ExpandableTextBox rationale).
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 12)
                        .fill(isFocused ? Color.Theme.focusFill : .clear)
                }
            )
            .focusStroke(cornerRadius: 12, isFocused: isFocused)
            .focusResponse(.inline, isFocused: isFocused)
            .focusableSurface(hasText)
            .focused($isFocused)
            .stableTap(isFocused: isFocused) {
                guard hasText else { return }
                // upstream#50: the first Select uncovers, the second expands as before. One reveal
                // covers this episode's still too, both resolve through the same key.
                if isSpoilerHidden {
                    SpoilerReveal.reveal(episode, dependencies: dependencies, appState: appState)
                    return
                }
                showFullText = true
            }
            .fullScreenCoverCompat(isPresented: $showFullText) {
                TextOverlay(text: text, isPresented: $showFullText)
            }
    }
}

// MARK: - Episode Row Aim

/// Which card the episode row aims at when focus enters it. Three entries read it (a move down from
/// the season bar, the one-shot redirect that catches a focus arriving from anywhere else, and the
/// return from the player), so it is one memory and one resolver rather than a rule per entry.
///
/// The memory is written on the way OUT of the row, never on the way in, else it would answer the
/// entry redirect with the card that redirect is still resolving. The player writes it too: an
/// in-session item switch happens behind the modal, and without that write the row still names the
/// episode the session was STARTED from, which is what dropped a viewer who binged 10 through 20
/// back on 10.
struct EpisodeRowAim: Equatable {
    private(set) var rememberedID: String?

    /// Focus left the row on `id`.
    mutating func focusLeft(_ id: String) {
        rememberedID = id
    }

    /// The player moved the session onto `id` (auto-advance, queue, season picker) while the row sat behind it.
    mutating func sessionMoved(to id: String) {
        rememberedID = id
    }

    /// The card an entry lands on: the remembered one while the loaded season still holds it (the
    /// filter is what makes a memory from another season fall through), else the series' current
    /// episode, else the start of the row.
    func target(in episodeIDs: [String], currentEpisodeID: String?) -> String? {
        if let rememberedID, episodeIDs.contains(rememberedID) {
            return rememberedID
        }
        if let currentEpisodeID, episodeIDs.contains(currentEpisodeID) {
            return currentEpisodeID
        }
        return episodeIDs.first
    }
}

// MARK: - Episode Card Stroke

/// What the ring around an episode card says, and how thick it is saying it.
///
/// It used to carry three meanings, two of which always landed on the same card: the page resolves
/// its play target from the selected episode first, so "selected" and "what Play does" were one
/// answer drawn twice, in two colours. Focus wins over the play target, because a ring answers "you
/// are here" before it answers "this is where Play goes".
enum EpisodeCardStroke: CaseIterable {
    case none
    case playTarget
    case focused

    static func role(isFocused: Bool, isPlayTarget: Bool) -> EpisodeCardStroke {
        if isFocused { return .focused }
        return isPlayTarget ? .playTarget : .none
    }

    var lineWidth: CGFloat {
        switch self {
        case .none: return 0
        case .playTarget: return 3
        case .focused: return 4
        }
    }

    /// The margin a card reserves around its artwork for its own ring.
    ///
    /// The stroke is drawn OUTSIDE the artwork so it does not bite into it or cover the resume bar
    /// (upstream#134), and it used to be drawn outside the CARD as well, which is a different thing
    /// and the reason a lifted card lost its ring: iOS builds a long-press preview by snapshotting
    /// the view's bounds, and three of the ring's four sides were beyond them (reported on the
    /// iPhone, 2026-09-14). Reserving the widest stroke keeps the ring off the artwork and inside
    /// the card, and reserving it CONSTANTLY, rather than per state, is what stops the artwork
    /// resizing when a card takes focus.
    static var ringMargin: CGFloat { allCases.map(\.lineWidth).max() ?? 0 }
}
