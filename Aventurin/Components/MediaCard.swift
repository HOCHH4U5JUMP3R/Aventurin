import SwiftUI

enum MediaCardStyle: Sendable {
    case poster    // Vertical 2:3 (movies, series)
    case landscape // Horizontal 16:9 (episodes, continue watching)
    case square    // 1:1 (album / music covers)

}

struct MediaCard: View {
    let item: MediaItem
    let imageURL: URL?
    /// Tried when `imageURL` is nil or fails (e.g. series Thumb to backdrop/episode still for Continue Watching).
    let fallbackURL: URL?
    let style: MediaCardStyle

    /// Passed explicitly because tvOS's `@Environment(\.isFocused)` doesn't propagate reliably through Button labels; caller forwards from `FocusableCard` or a `@FocusState` match.
    let isFocused: Bool

    /// upstream#66. Set where the row paints show-level art (Continue Watching on Backdrop or
    /// Thumb): a series backdrop is marketing art, so the spoiler veil stays off the image.
    let showsSeriesArtwork: Bool
    /// Server name for a same-name collection or playlist from another server (upstream#85).
    let serverLabel: String?
    /// A grid's column width. The card never grows past its tier size, but it shrinks into a
    /// narrower column instead of spilling over it (see `fitted`).
    let fitWidth: CGFloat?

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState
    @Environment(\.horizontalSizeClass) private var hSizeClass
    /// Two in a library grid, where a title has the column to itself; one in a row.
    @Environment(\.mediaCardTitleLines) private var titleLines
    /// Next Up: the episode's number and title sit in the still, the show and season below it.
    @Environment(\.mediaCardEpisodeTitleInImage) private var episodeTitleInImage
    /// Latest rows: a title too long for the card runs past while the card has focus.
    @Environment(\.mediaCardMarqueeTitle) private var marqueeTitle
    /// Library grids: title and year centred under the cover.
    @Environment(\.mediaCardCentersInfo) private var centersInfo

    private var showsEpisodeTitleInImage: Bool {
        episodeTitleInImage && style == .landscape && item.kind == .episode
    }

    /// Enlarge factor from Appearance settings (1.0 normal), applied to every style so rows stay proportional.
    private var scale: CGFloat { dependencies.appearancePreferences.cardScale }

    private var cardSize: CGSize {
        let base = LayoutMetrics.current(hSizeClass).size(for: style)
        return Self.fitted(CGSize(width: base.width * scale, height: base.height * scale), into: fitWidth)
    }

    /// `size`, scaled down as a whole when `width` is narrower. A 120pt poster in a 112pt column
    /// (a 402pt iPhone, three columns) pushed every row past the screen edge, and the grid's whole
    /// page slid sideways with it; beside the alphabet rail the cards ran into each other instead.
    static func fitted(_ size: CGSize, into width: CGFloat?) -> CGSize {
        guard let width, width > 0, width < size.width else { return size }
        return CGSize(width: width, height: (size.height * width / size.width).rounded())
    }
    private var cardWidth: CGFloat { cardSize.width }

    /// Off the tier's poster width, not this card's, so a landscape card wears the same pill as the
    /// poster beside it (upstream#79). The watched badge opposite reads the same width (upstream#89).
    private var tierPosterWidth: CGFloat { LayoutMetrics.current(hSizeClass).posterSize.width }

    private var badgeFontSize: CGFloat {
        PosterBadgeMetrics.fontSize(posterWidth: tierPosterWidth, scale: scale)
    }
    private var cardHeight: CGFloat { cardSize.height }

    init(
        item: MediaItem,
        imageURL: URL?,
        fallbackURL: URL? = nil,
        style: MediaCardStyle = .poster,
        isFocused: Bool = false,
        showsSeriesArtwork: Bool = false,
        serverLabel: String? = nil,
        fitWidth: CGFloat? = nil
    ) {
        self.item = item
        self.imageURL = imageURL
        self.fallbackURL = fallbackURL
        self.style = style
        self.isFocused = isFocused
        self.showsSeriesArtwork = showsSeriesArtwork
        self.serverLabel = serverLabel
        self.fitWidth = fitWidth
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            posterImage
            // Aventurin: covers of films and shows may go without their title and year.
            if style != .poster || dependencies.appearancePreferences.showCoverTitles {
                itemInfo
            }
        }
        .frame(width: cardWidth)
        .accessibilityElement(children: .combine)
        .accessibilityValue(accessibilityProgress)
    }

    private var posterImage: some View {
        // Split into stages for Xcode 26.2's type checker, which times out on one
        // modifier chain this long.
        posterImageStage2(posterImageStage1)
    }

    private var posterImageStage1: some View {
        AsyncCachedImage(url: imageURL, fallbackURL: fallbackURL) { image in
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
        // upstream#50: before the clip so the blur cannot bleed past the tile edge. No type check
        // here, the policy already passes everything that is not an unseen episode or movie.
        .spoilerVeil(for: item, style: .image, veils: !showsSeriesArtwork)
        .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        // The clip is visual only, so without this the artwork stays TAPPABLE where it is invisible.
        // A fill-scaled image overflows the card on one axis by design: a 16:9 still in a 2:3 card
        // draws 320pt wide inside a 120pt frame, so it reached 100pt past both edges and, being a
        // later sibling in the row, sat on top of the card to its left and answered its taps
        // (measured on device, discussion #98: a tap at x=89 fired the card whose frame is 148..268).
        // Only cards whose artwork aspect matches their style were ever safe, which is why it showed
        // up on one row and not the rest.
        .contentShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        .overlay(alignment: .bottom) {
            if showsEpisodeTitleInImage {
                imageCaption
            }
        }
        .overlay(alignment: .bottom) {
            progressOverlay
        }
    }

    private func posterImageStage2(_ content: some View) -> some View {
        content
        .overlay(alignment: .topLeading) {
            // Music cards are excluded: an album has no picture to describe (upstream#79).
            if style != .square {
                PosterBadgeOverlay(
                    item: item,
                    fontSize: badgeFontSize,
                    markSize: PosterBadgeMetrics.checkDiameter(posterWidth: tierPosterWidth, scale: scale),
                    markInset: PosterBadgeMetrics.checkInset(posterWidth: tierPosterWidth, scale: scale)
                )
            }
        }
        .overlay(alignment: .topTrailing) {
            ArtworkStateBadges(
                isPlayed: item.userState?.played == true,
                posterWidth: tierPosterWidth,
                scale: scale
            )
        }
        .overlay(
            MediaFocusRing(
                cornerRadius: ArtworkCorner.radius,
                isFocused: isFocused
            )
        )
        .focusTilt(isFocused: isFocused, cornerRadius: ArtworkCorner.radius)
    }

    /// "2 · Mailman" on a shade along the still's bottom edge, as on the series page's episode
    /// shelf. Runs past while the card has focus when it is longer than the card.
    private var imageCaption: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            MarqueeText(text: imageCaptionText, isActive: isFocused)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
                .padding(.horizontal, 12)
                .padding(.bottom, resumeFraction == nil ? 12 : 26)
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        .allowsHitTesting(false)
    }

    private var imageCaptionText: String {
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        let title = policy.visibleTitle(of: item)
        guard let number = item.indexNumber else { return title ?? policy.displayName(of: item) }
        guard let title, !title.isEmpty else { return String(number) }
        return "\(number) · \(title)"
    }

    /// "Staffel 1", written out, on its own line under the show's name.
    private var seasonLine: String {
        var parts: [String] = []
        if let season = item.parentIndexNumber {
            parts.append(String(
                format: String(localized: "catalog.allRequests.edit.season.format", defaultValue: "Season %d"),
                season
            ))
        }
        if let serverLabel { parts.append(serverLabel) }
        return parts.isEmpty ? " " : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var itemInfo: some View {
        if showsEpisodeTitleInImage {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.seriesName ?? " ")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(verbatim: seasonLine)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } else if marqueeTitle {
            let alignment: Alignment = centersInfo ? .center : .leading
            ZStack(alignment: centersInfo ? .top : .topLeading) {
                Self.infoLines(title: " ", subtitle: " ", titleLines: 1, reservesSpace: true)
                    .hidden()
                    .accessibilityHidden(true)
                VStack(alignment: centersInfo ? .center : .leading, spacing: 2) {
                    MarqueeText(text: displayTitle, isActive: isFocused, alignment: alignment)
                        .font(.caption)
                    Text(verbatim: displaySubtitle ?? " ")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: alignment)
                }
            }
        } else {
            standardItemInfo
        }
    }

    private var standardItemInfo: some View {
        // Always render the subtitle slot (even empty) so cards keep equal height; otherwise subtitle-less items stagger title y-positions across the row.
        // The reserve keeps every card in a grid row the same height, which the alphabet rail's jump
        // relies on (one cellHeight, upstream#86). It sits behind the text instead of inside the
        // title, so a one-line title has its year right under it and the spare line goes below the
        // year. Reserved on the title itself, the year dropped to line 3 (upstream#283).
        ZStack(alignment: .topLeading) {
            Self.infoLines(title: " ", subtitle: " ", titleLines: titleLines, reservesSpace: true)
                .hidden()
                .accessibilityHidden(true)
            Self.infoLines(title: displayTitle, subtitle: displaySubtitle ?? " ",
                           titleLines: titleLines, reservesSpace: false)
        }
    }

    /// The title and subtitle as a card draws them. `PlaceholderCard` builds its blank footprint from
    /// the same lines, so a slot keeps its height when its page lands.
    static func infoLines(title: String, subtitle: String, titleLines: Int, reservesSpace: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .font(.caption)
                .lineLimit(titleLines, reservesSpace: reservesSpace && titleLines > 1)

            Text(verbatim: subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var displayTitle: String {
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        guard style == .landscape, item.kind == .episode else { return policy.displayName(of: item) }
        let label = EpisodeMetadataFormatter.label(season: nil, episode: item.indexNumber,
                                                   title: policy.visibleTitle(of: item))
        return label.isEmpty ? policy.displayName(of: item) : label
    }

    private var displaySubtitle: String? {
        if let serverLabel { return serverLabel }
        if item.kind == .episode, let seriesName = item.seriesName {
            // Season only: the episode number is already on the title line above.
            return EpisodeMetadataFormatter.label(seriesName: seriesName,
                                                  season: item.parentIndexNumber,
                                                  episode: nil, title: nil)
        }
        if let year = item.productionYear {
            return String(year)
        }
        return nil
    }

    @ViewBuilder
    private var progressOverlay: some View {
        if let resumeFraction {
            ResumeProgressBar(fraction: resumeFraction,
                              remaining: item.resumeRemaining?.durationDisplay,
                              posterWidth: tierPosterWidth,
                              scale: scale)
        }
    }

    /// nil means this card shows no progress at all, which is both the bar and what VoiceOver
    /// reads: one source, so the spoken description cannot describe something that is not drawn.
    private var resumeFraction: Double? {
        ResumeIndicator.cardFraction(
            style: style,
            posterProgressEnabled: dependencies.appearancePreferences.showPosterProgress,
            playedPercentage: item.userState?.playedPercentage,
            isPlayed: item.userState?.played == true,
            position: item.userState?.position
        )
    }

    /// Progress was purely visual before this, VoiceOver got nothing from the bar at all. Composed
    /// from a percent style and the same compact remaining string the label shows, so it carries no
    /// sentence of its own into 26 languages.
    private var accessibilityProgress: String {
        guard let resumeFraction else { return "" }
        let percent = resumeFraction.formatted(.percent.precision(.fractionLength(0)))
        guard let remaining = item.resumeRemaining?.durationDisplay else { return percent }
        return "\(percent), \(remaining)"
    }

    private var iconForType: String {
        switch item.kind {
        case .movie: "film"
        case .series: "tv"
        case .episode: "play.rectangle"
        case .season: "tv"
        case .musicAlbum, .audio: "music.note"
        case .video: "play.rectangle"
        case .folder: "folder"
        default: "photo"
        }
    }
}

extension EnvironmentValues {
    /// How many lines a card's title may take. A grid reserves both lines on every card, below the
    /// subtitle, so a row of cards keeps one height whether a title wraps or not.
    @Entry var mediaCardTitleLines: Int = 1
}

extension EnvironmentValues {
    /// Next Up's layout: the episode title in the still, show and season under it.
    @Entry var mediaCardEpisodeTitleInImage: Bool = false
    /// The Latest rows: a long title scrolls while its card has focus.
    @Entry var mediaCardMarqueeTitle: Bool = false
    /// Library grids centre a card's title and year under it (with `mediaCardMarqueeTitle`).
    @Entry var mediaCardCentersInfo: Bool = false
}

extension View {
    /// A library grid's card text: one centred line, running past under focus when too long.
    /// One modifier at the call site, which keeps that chain short for Xcode 26.2's type checker.
    func libraryGridCardText() -> some View {
        environment(\.mediaCardTitleLines, 1)
            .environment(\.mediaCardMarqueeTitle, true)
            .environment(\.mediaCardCentersInfo, true)
    }

    /// Aventurin: the catalog in the app's rounded face, its cards like the library's.
    func catalogTypography() -> some View {
        libraryGridCardText()
            .environment(\.rowTitleDesign, .rounded)
            .fontDesign(.rounded)
    }
}

/// One line of text that, while `isActive` and only when it does not fit, runs left to show its
/// end, pauses, and comes back. At rest it truncates like any other line.
struct MarqueeText: View {
    let text: String
    let isActive: Bool
    /// Where the line sits while it fits; a running line always starts at the leading edge.
    var alignment: Alignment = .leading

    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    private var scrolls: Bool { isActive && textWidth > containerWidth + 1 }

    var body: some View {
        Text(verbatim: text)
            .lineLimit(1)
            .opacity(scrolls ? 0 : 1)
            .frame(maxWidth: .infinity, alignment: alignment)
            .background(alignment: .leading) {
                Text(verbatim: text)
                    .lineLimit(1)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.width
                    } action: { width in
                        textWidth = width
                    }
                    .offset(x: offset)
                    .opacity(scrolls ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                containerWidth = width
            }
            .clipped()
            .task(id: scrolls) {
                offset = 0
                guard scrolls else { return }
                let distance = textWidth - containerWidth
                let duration = max(Double(distance) / 45, 1.5)
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1.2))
                    if Task.isCancelled { break }
                    withAnimation(.linear(duration: duration)) { offset = -distance }
                    try? await Task.sleep(for: .seconds(duration + 1.2))
                    if Task.isCancelled { break }
                    withAnimation(.easeOut(duration: 0.3)) { offset = 0 }
                    try? await Task.sleep(for: .seconds(0.3))
                }
            }
    }
}

/// Aventurin: a row's focus entry, set by the page. While focus is outside the row only its entry
/// card (the one focus last left it from, else the first) is in the focus engine, so a move into
/// the row lands there instead of on the card nearest geometrically.
struct RowFocusGate {
    var isClosed: Bool
    var entryID: String?
    var remember: (String) -> Void
}

extension EnvironmentValues {
    @Entry var rowFocusGate: RowFocusGate? = nil
}

/// One card under a row's `RowFocusGate`. Without a gate in the environment it changes nothing.
struct RowGatedCard: ViewModifier {
    let id: String
    @Environment(\.rowFocusGate) private var gate
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .focusSuppressed(gate.map { $0.isClosed && $0.entryID != id } ?? false)
            .onChange(of: isFocused) { _, focused in
                if focused { gate?.remember(id) }
            }
    }
}

extension View {
    func rowGated(id: String) -> some View { modifier(RowGatedCard(id: id)) }
}

extension EnvironmentValues {
    /// Aventurin: the type design of a row's heading. The film page sets SF Pro Rounded, its
    /// title's face, on Cast, Trailers, Similar and Catalog; nil keeps the system face.
    @Entry var rowTitleDesign: Font.Design? = nil
}
