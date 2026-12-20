import SwiftUI

struct MovieDetailView: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.serverSession) private var serverSessionOverride
    /// The item's own server in a combined Home, the active one otherwise (upstream#85).
    private var session: ServerSession { .forDetail(serverSessionOverride, dependencies) }
    private var sessionUserID: String? { session.detailUserID(appState: appState) }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass
    @State private var viewModel: DetailViewModel?
    @State private var navigateToSeries: MediaItem?
    @State private var navigateToItem: MediaItem?
    @State private var navigateToPerson: PersonRoute?
    /// Catalog similar row target; the series page has carried the same destination since the Seerr request button.
    @State private var navigateToSeerrRequest: SeerrMedia?
    @State private var popAfterSheetDismiss = false
    @State private var showPlayer = false
    @State private var playFromBeginning = false
    /// upstream#81: the item whose download rung is being asked for.
    @State private var downloadTarget: DownloadTarget?
    /// upstream#81: one launch that streams a downloaded item instead of playing the file.
    @State private var streamFromServer = false
    @State private var versionChoice: VersionPickerChoice?
    /// Audio and subtitles picked for Play (upstream#250), read against the version Play starts.
    @State private var trackPick = TrackPickSelection()
    @State private var trackChoice: TrackPickerChoice?
    @State private var ratingPrompt: RatingPrompt?
    @State private var morePanel = DetailMorePanel()
    /// The film just played to its end unrated; the prompt goes up once the player has closed.
    @State private var ratingPromptAfterPlayer: RatingPrompt?
    /// Which version the page describes and Play starts; the viewer sets it from the version button (upstream#139).
    @State private var versionPick = VersionSelection()
    /// The pick under the profile's version order, read fresh so a changed setting applies at once.
    private var versionSelection: VersionSelection {
        versionPick.ordered(dependencies.playbackPreferences.versionOrder)
    }
    @State private var showExtra = false
    /// The local trailer or an Extras card (upstream#179); both are distinct server items played from the start.
    @State private var extraItem: MediaItem?
    /// upstream#195: the remote trailer playing, embedded on iOS and macOS, in the YouTube app on tvOS.
    @State private var youTubeTrailer: YouTubeTrailer?
    @State private var isPresentingDeleteSheet: Bool = false
    @State private var metadataEditorTarget: MetadataEditorTarget?
    @State private var isPresentingMoreDetails = false
    @FocusState private var playButtonFocused: Bool
    /// Which control in the action row holds focus, nil while focus is anywhere else on the page.
    /// The secondaries leave the focus engine for that time, so an up-move out of the content can
    /// only land on Play (upstream#53, and #146 once the overview box that used to answer this went
    /// away). See `DetailAction`.
    @FocusState private var focusedAction: DetailAction?
    /// Which cast card holds focus, for the row's entry aim (upstream#146 round 2).
    @FocusState private var focusedCastID: String?
    /// Aventurin: the trailer row's cards, so the Trailer button can take focus (and the page) there.
    @FocusState private var focusedExtraID: String?
    /// The whole synopsis, open over the page after a press on the teaser.
    @State private var synopsisOverlayText: String?
    /// Aventurin: fixed focus routes on the TV. The row focus is in (nil: the buttons or above), and
    /// per row the card focus last left it from. Up from any row lands on Play, and a move into a
    /// row lands on its remembered card, else its first (see `RowFocusGate`).
    @State private var focusRow: PageRow?
    @State private var rowMemory: [PageRow: String] = [:]
    enum PageRow: Hashable { case cast, extras, similar, catalog }
    /// Down from the synopsis goes back to the icon button it was left from, not the nearest one.
    @FocusState private var synopsisFocused: Bool
    @State private var lastIconAction: DetailAction = .watched
    /// One-shot, so only the row's FIRST entry is aimed; after that it remembers where the viewer
    /// left it, the way every other row on tvOS does.
    @State private var castEntryAimed = false
    /// Gates the isLoading crossfade so it stays inert during the cover's present transition. The viewModel is built lazily in onAppear, so isLoading flips several times (nil->false->true->false) WHILE the fullScreenCover is dissolving in; animating those flips interpolates the content's not-yet-laid-out frame (origin top-left) and reads as an ugly fly-in. Enabled ~0.35s after appear so the later, deliberate slow-server spinner->content fade still animates.
    @State private var didSettleIn = false

    let item: MediaItem
    /// TopShelf playAction: fire the primary play action once, as soon as full detail has settled.
    var autoPlay: Bool = false
    var autoPlayFromBeginning: Bool = false
    /// The version to stand on when the page opens: a version picked from another server's copy
    /// moves the whole page here, and the pick comes along (upstream#240).
    var initialSourceID: String? = nil
    @State private var didAutoPlay = false
    /// The same film on the other combined servers, listed in the version menu (upstream#240).
    @State private var twins: [ServerTwin] = []
    @Environment(\.switchToServerTwin) private var switchToServerTwin

    /// Whether this page offers deletion at all, and the item's own `CanDelete` is the whole answer
    /// wherever the server sent it (upstream#146). Jellyfin computes that field for THIS user from
    /// EnableContentDeletion OR the item's library being listed in EnableContentDeletionFromFolders,
    /// and `BaseItem.IsAuthorizedToDelete` never consults IsAdministrator. Keeping the account policy
    /// in front of it hid the trash can from precisely the setup the field exists for: a non-admin
    /// account granted deletion on one library. The policy remains the fallback for a response
    /// without the field, read from AppState.activeUser so a profile switch updates visibility.
    private func canDelete(_ item: MediaItem) -> Bool {
        guard session.allowsDelete else { return false }
        if let serverAnswer = item.canDelete { return serverAnswer }
        return appState.activeUser?.canDeleteContent == true
    }

    /// Seerr service for the catalog similar row, nil while the Catalog tab is hidden: switching it off is a parental measure (upstream#62), so the catalog has to be gone here as well, exactly as in Search and on person pages.
    private var catalogSimilarService: SeerrMediaServiceProtocol? {
        dependencies.appearancePreferences.isTabHidden(.catalog) ? nil : dependencies.seerrMediaService
    }

    /// Seerr service for the TMDB / IMDb / RT scores, nil without a Seerr connection or with both rating switches off.
    private var ratingsService: SeerrMediaServiceProtocol? {
        let prefs = dependencies.appearancePreferences
        guard appState.isSeerrConnected, prefs.showCommunityRating || prefs.showCriticRating else { return nil }
        return dependencies.seerrMediaService
    }

    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }
    /// iPhone portrait: stacked, poster-hero detail with a full-width primary action over a collapsed secondary row.
    private var isPhonePortrait: Bool {
        #if os(iOS)
        hSizeClass == .compact && vSizeClass == .regular
        #else
        false
        #endif
    }

    var body: some View {
        // Split into stages: one modifier chain this long is past what Xcode 26.2's type checker
        // solves in reasonable time.
        dialogModifiers(navigationModifiers(playerReturnModifiers(sheetModifiers(playbackModifiers(pageCore)))))
    }

    private var pageCore: some View {
        ZStack {
            // Solid black under the loading state (contentView paints its own backdrop), see SeriesDetailView.
            Color.black.ignoresSafeArea()

            if let vm = viewModel, !vm.isLoading {
                contentView(vm: vm)
                    .transition(.opacity)
            } else {
                // Centred spinner; gating on isLoading lands one finished frame instead of a field-fill repaint (SeriesDetailView rationale).
                ZStack {
                    ProgressView()
                    // Invisible focus anchor so a Menu press during load pops back instead of quitting the app.
                    Button("") { dismiss() }
                        .opacity(0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }
        }
        .animation(didSettleIn ? .easeInOut(duration: 0.25) : nil, value: viewModel?.isLoading)
        // iPhone portrait respects the safe area so detail content is not clipped under the status
        // bar; the backdrop keeps its own .ignoresSafeArea() to stay full-bleed. tvOS/iPad full-bleed.
        .ignoresSafeArea(when: !isPhonePortrait)
        .hidesToolbarBackground()
    }

    private func playbackModifiers(_ content: some View) -> some View {
        content
        .downloadRungDialog(target: $downloadTarget)
        .onChange(of: showPlayer) { _, isShowing in
            guard !isShowing else { return }
            streamFromServer = false
            // The pick was for that start. What the viewer chose then lives in track memory, and a
            // Resume must not override a change made in the player since (upstream#250).
            trackPick = TrackPickSelection()
        }
        .overlay {
            if let userID = sessionUserID {
                PlayerLauncher(
                    isPresented: $showPlayer,
                    item: showPlayer ? (viewModel.map { $0.resolvedForPlayback($0.item) } ?? item) : nil,
                    // A session mark means the server dropped the position; a download's own progress
                    // does not know that (audit review R-DET-2).
                    startFromBeginning: playFromBeginning || (viewModel?.wasMarkedPlayedInSession(viewModel?.item ?? item) ?? false),
                    playbackService: session.backend.playback,
                    backend: session.backend,
                    itemService: session.backend.items,
                    userID: userID,
                    preferences: dependencies.playbackPreferences,
                    trackMemory: dependencies.trackSelectionMemory,
                    spoilerPolicy: dependencies.spoilerPolicy(userID: appState.activeUser?.id),
                    cachedPlaybackInfo: viewModel?.cachedPlaybackInfo,
                    preferredMediaSourceID: versionSelection.preferredSourceID(for: viewModel?.item ?? item),
                    launchTrackPick: launchTrackPick,
                    localDownload: streamFromServer ? nil : dependencies.downloadStore.completedItem((viewModel?.item ?? item).id),
                    downloadStore: dependencies.downloadStore
                )
                .allowsHitTesting(false)
            }
        }
        .overlay {
            if let userID = sessionUserID {
                PlayerLauncher(
                    isPresented: $showExtra,
                    item: showExtra ? extraItem : nil,
                    startFromBeginning: true,
                    playbackService: session.backend.playback,
                    backend: session.backend,
                    itemService: session.backend.items,
                    userID: userID,
                    preferences: dependencies.playbackPreferences,
                    trackMemory: dependencies.trackSelectionMemory,
                    spoilerPolicy: dependencies.spoilerPolicy(userID: appState.activeUser?.id),
                    // Trailers and extras are distinct server items; the movie's
                    // cached PlaybackInfo does not apply to them.
                    cachedPlaybackInfo: nil
                )
                .allowsHitTesting(false)
            }
        }
        // task(id:), NOT onChange: onChange only sees transitions. On a cold launch the deep-link
        // resolver waits for the session and fetches the item first, so by the time this view
        // renders the detail can already be complete, and there is no transition left to observe.
        // task(id:) runs once for the initial value too.
        //
        // hasFullDetail, not isLoading: isLoading flips nil->false->true->false and that first
        // false precedes the detail round trip, so the autoplay would launch off the navigating
        // snapshot rather than the fetched item.
        // Aventurin: the server came back (woken, or the network returned) while this page stood
        // half loaded; read it again so it fills in by itself.
        .onChange(of: appState.requestContentReload) { _, _ in
            Task { await viewModel?.loadFullDetail() }
        }
        .task(id: viewModel?.hasFullDetail) {
            guard autoPlay, !didAutoPlay, viewModel?.hasFullDetail == true else { return }
            didAutoPlay = true
            requestPlay(fromBeginning: autoPlayFromBeginning)
        }
        // AE#579. After the detail round trip, because the media sources it needs arrive with it,
        // and again when the viewer picks another version.
        .task(id: hdr10PlusProbeKey) {
            guard let item = viewModel?.item else { return }
            await dependencies.hdr10PlusProbeStore.probeIfNeeded(
                item: item,
                sourceID: versionSelection.preferredSourceID(for: item))
        }
    }

    private func sheetModifiers(_ content: some View) -> some View {
        content
        .youTubeTrailerPresentation($youTubeTrailer)
        .task(id: twinLookupKey) {
            guard let item = viewModel?.item, viewModel?.hasFullDetail == true else { return }
            twins = await ServerTwins.find(for: item, pageServerID: session.server?.id, on: twinSources)
        }
        .menuPresentation(item: $trackChoice) { choice in
            TrackPickerSheet(
                choice: choice,
                tintColor: dependencies.appearancePreferences.effectiveTint(
                    isSupporter: dependencies.storeKitService.isSupporter
                )
            ) { trackPick = $0 }
        }
        .menuPresentation(item: $versionChoice) { choice in
            VersionPickerSheet(
                sources: choice.sources,
                tintColor: dependencies.appearancePreferences.effectiveTint(
                    isSupporter: dependencies.storeKitService.isSupporter
                ),
                selectedID: choice.selectedID,
                order: dependencies.playbackPreferences.versionOrder,
                serverName: choice.serverName,
                twins: choice.twins,
                onSelectTwin: { twin, source in
                    versionChoice = nil
                    switchToServerTwin?(twin, source)
                }
            ) { source in
                versionPick.choose(source, for: choice.item)
                versionChoice = nil
            }
        }
    }

    private func playerReturnModifiers(_ content: some View) -> some View {
        content
        .onChange(of: showExtra) { _, isPlaying in
            if !isPlaying {
                extraItem = nil
                deferOnMain(by: 0.1) { playButtonFocused = true }
            }
        }
        .onChange(of: showPlayer) { _, isPlaying in
            if !isPlaying {
                deferOnMain(by: 0.1) {
                    playButtonFocused = true
                }
                if let prompt = ratingPromptAfterPlayer {
                    ratingPromptAfterPlayer = nil
                    // After the cover's dismissal has run, or the panel presents on a page still covered.
                    deferOnMain(by: 0.6) { ratingPrompt = prompt }
                }
            }
        }
        // upstream#48: a film played to its end, not stopped early, is the moment to ask.
        .onReceive(NotificationCenter.default.publisher(for: .playbackDidReachEnd)) { note in
            guard let itemID = note.userInfo?[PlaybackEndKey.itemID] as? String,
                  let vm = viewModel, itemID == vm.item.id, vm.item.kind == .movie,
                  vm.rating == nil,
                  dependencies.capabilities(for: vm.item).userRating,
                  dependencies.playbackPreferences.askForRatingAfterMovie else { return }
            ratingPromptAfterPlayer = RatingPrompt(itemID: itemID, title: vm.item.name)
        }
        // The player continued on the item that replaced this one (a Radarr upgrade rewrote the file, so
        // the library minted a new id). Swap it in, else this screen keeps describing the file that is
        // gone and its Play button keeps launching into the dead id.
        .onReceive(NotificationCenter.default.publisher(for: .libraryItemDidReplace)) { note in
            guard let staleID = note.userInfo?[LibraryItemReplacementKey.staleID] as? String,
                  staleID == item.id,
                  let replacement = note.userInfo?[LibraryItemReplacementKey.item] as? MediaItem else { return }
            viewModel?.applyItemReplacement(staleID: staleID, newItem: replacement)
        }
        // Posted once Jellyfin confirms the stop position. Patch in place from the payload (race-free); refreshResumePosition only reconciles played/favorite, then the patch is re-applied so a stale cached re-fetch can't regress the just-played position (issue #24).
        .onReceive(NotificationCenter.default.publisher(for: .playbackProgressDidChange)) { note in
            let itemID = note.userInfo?[PlaybackProgressKey.itemID] as? String
            let position = note.userInfo?[PlaybackProgressKey.position] as? Duration
            let seriesID = note.userInfo?[PlaybackProgressKey.seriesID] as? String
            Task { @MainActor in
                await viewModel?.handlePlaybackStop(itemID: itemID, position: position, seriesID: seriesID)
            }
        }
        // AppRouter bumps this on every deep-link arrival so a TopShelf tap on a different item tears down the active player session and surfaces the new detail sheet cleanly.
        .onChange(of: appState.requestPlayerDismissal) { _, _ in
            if showPlayer { showPlayer = false }
        }
        // Play is where a detail page opens, and HOW it gets there is the whole question
        // (upstream#146 round 2). It used to be a deferred `@FocusState` write once `isLoading`
        // flipped, which is a focus MOVE, and a move is what makes tvOS scroll the newly focused
        // control into its preferred place: about 180 pt above the bottom edge, against the 64 pt the
        // page reserves, which is the 116 pt the page was found resting at. `defaultFocus` is the
        // same destination without the move: it names where focus BELONGS when this subtree is first
        // evaluated, so there is no arrival to scroll to.
        //
        // It also explains why the defect came and went. A push racing the first focus evaluation is
        // either redundant or a move, depending on which lands first, and that is decided by how fast
        // the detail fetch returns.
    }

    private func navigationModifiers(_ content: some View) -> some View {
        content
        .defaultFocus($playButtonFocused, true)
        .navigationDestination(item: $navigateToSeerrRequest) { media in
            CatalogDetailView(media: media)
                .detailCoverPush()
        }
        .navigationDestination(item: $navigateToItem) { item in
            DetailRouterView(item: item)
                .detailCoverPush()
        }
        .navigationDestination(item: $navigateToSeries) { series in
            SeriesDetailView(item: series)
                .hidesShellTabBar()
                .detailCoverPush()
        }
        .navigationDestination(item: $navigateToPerson) { route in
            PersonDetailView(
                personID: route.tmdbID,
                jellyfinPersonID: route.jellyfinPersonID,
                personName: route.name,
                sourceTMDBID: route.sourceTMDBID
            )
                .detailCoverPush()
        }
        .onAppear {
            if let initialSourceID, viewModel == nil {
                versionPick.choose(sourceID: initialSourceID, forItemID: item.id)
            }
            if viewModel == nil, let userID = sessionUserID {
                viewModel = DetailViewModel(
                    item: item,
                    itemService: session.backend.items,
                    imageService: dependencies.artworkService,
                    userID: userID,
                    libraryService: session.backend.library,
                    playbackService: session.backend.playback,
                    seerrMediaService: catalogSimilarService,
                    ratingsService: ratingsService,
                    streamingQuality: { [dependencies] in dependencies.playbackPreferences.defaultStreamingQuality() },
                    preloadsStreams: { [dependencies, serverID = session.server?.id] in
                        dependencies.streamPreload.preloads(serverID: serverID)
                    }
                )
                viewModel?.trakt = dependencies.trakt
                Task { await viewModel?.loadFullDetail() }
            }
            // Open the animation gate once the cover's present transition has settled.
            deferOnMain(by: 0.35) { didSettleIn = true }
        }
    }

    private func dialogModifiers(_ content: some View) -> some View {
        content
        .detailMorePanel(morePanel)
        .onChange(of: focusedAction) { _, action in
            morePanel.rowFocusChanged(inRow: action != nil)
        }
        .menuPresentation(item: $ratingPrompt) { prompt in
            RatingPickerSheet(
                rating: viewModel?.rating,
                tintColor: dependencies.appearancePreferences.effectiveTint(
                    isSupporter: dependencies.storeKitService.isSupporter
                ),
                title: prompt.title
            ) { value in
                ratingPrompt = nil
                Task { await viewModel?.setRating(value) }
            }
        }
        .menuPresentation(isPresented: $isPresentingMoreDetails, panel: .plain) {
            if let vm = viewModel {
                DetailMoreOverlay(
                    title: dependencies.spoilerPolicy(userID: appState.activeUser?.id).displayName(of: vm.item),
                    // Veiled stays veiled: the reader is not a way around the spoiler rule, and the
                    // box below the fold is where it gets lifted.
                    synopsis: SpoilerReveal.isHidden(vm.item, dependencies: dependencies, appState: appState)
                        ? nil : vm.item.overview,
                    facts: techFacts(vm: vm),
                    versionLabel: TechFacts.versionSubtitle(
                        for: vm.item,
                        sourceID: versionSelection.preferredSourceID(for: vm.item)
                    ),
                    isPresented: $isPresentingMoreDetails
                )
            }
        }
        .menuPresentation(item: $metadataEditorTarget, panel: .plain) { target in
            metadataEditor(target)
        }
        .menuPresentation(isPresented: $isPresentingDeleteSheet, panel: .plain, onDismiss: {
            if popAfterSheetDismiss {
                popAfterSheetDismiss = false
                dismiss()
            }
        }) {
            if let vm = viewModel {
                let popDetail = dismiss
                MediaDeletionSheet(
                    mode: .movie(
                        itemID: vm.item.id,
                        tmdbID: vm.item.tmdbID,
                        title: vm.item.name
                    ),
                    onConfirm: { request in
                        let outcome = await DetailDeletion.run(
                            serverID: appState.activeServer?.id,
                            cascadedToArrStack: request.cascadeToArrStack,
                            popsWhenRemoved: true,
                            pop: { popDetail() }
                        ) {
                            try await dependencies.mediaDeletionService.deleteMovie(
                                itemID: vm.item.id,
                                tmdbID: vm.item.tmdbID,
                                cascadeToArrStack: request.cascadeToArrStack
                            )
                        }
                        // Partial: the item is gone, the warning stays up, the page follows the sheet out.
                        if case .partialSuccess = outcome { popAfterSheetDismiss = true }
                        return outcome
                    }
                )
            }
        }
    }

    @ViewBuilder
    private func metadataEditor(_ target: MetadataEditorTarget) -> some View {
        if let editor = session.metadataEditor(activeUser: appState.activeUser), let userID = sessionUserID {
            MetadataEditorSheet(
                model: MetadataEditorModel(itemID: target.id, kind: target.kind, displayTitle: target.title,
                                           backend: editor, userID: userID),
                onFinished: handleMetadataEdit
            )
        }
    }

    private func handleMetadataEdit(_ outcome: MetadataEditOutcome) {
        let serverID = session.server?.id ?? appState.activeServer?.id
        guard let vm = viewModel else { return }
        // A Silo Identify can move the title to another id. The page, its version pick and its
        // route all name the old one, so it closes and Home lists the title under the new id.
        if case .matched(let itemID) = outcome, itemID != vm.item.id {
            MetadataEditAftermath.announce(serverID: serverID)
            dismiss()
            return
        }
        Task {
            if case .refreshQueued = outcome {
                try? await Task.sleep(for: MetadataEditAftermath.refreshSettleDelay)
            }
            MetadataEditAftermath.announce(serverID: serverID)
            await vm.reloadAfterMetadataEdit()
        }
    }

    private func contentView(vm: DetailViewModel) -> some View {
        ZStack {
            DetailBackdrop(
                imageURL: vm.backdropURL(for: vm.item),
                posterFallbackURL: vm.heroPosterURL(for: vm.item)
            )
                .id(vm.item.artwork.backdrops.first?.tag ?? "empty")
                .ignoresSafeArea()

            DetailContentOverlay(
                heroImageURL: vm.backdropURL(for: vm.item),
                heroPosterURL: vm.heroPosterURL(for: vm.item),
                heroTallImageURL: vm.backdropURL(for: vm.item, maxWidth: ImageWidth.tallHero),
                portraitHero: vm.item.kind == .movie,
                infuseStyle: !isPhonePortrait,
                scrollsOverBackdrop: !isPhonePortrait,
                hero: {
                DetailHeroLogo(viewModel: vm)
            }, primary: {
                if isPhonePortrait {
                    legacyPrimary(vm: vm)
                } else {
                    infusePrimary(vm: vm)
                }
            }) {
                pageContent(vm: vm)
            }
            // Row headings in the header's rounded face.
            .environment(\.rowTitleDesign, isPhonePortrait ? nil : .rounded)
        }
    }

    /// The upright iPhone keeps the column it was designed for.
    private func legacyPrimary(vm: DetailViewModel) -> some View {
                // Glass panel + action buttons as the bottom-aligned first-page block (upstream#15 round 6), mirroring SeriesDetailView.
                VStack(alignment: .leading, spacing: 24) {
                    glassPanel(vm: vm)
                    actionButtonRow(vm: vm)
                    if isPhonePortrait { heroSynopsis(vm: vm) }
                // upstream#146 round 2. A page whose ONLY content below the fold is this one
                // non-focusable line has no business having a fold at all, and the difference is not
                // cosmetic. With the line down there the block measures ~30 pt, the trailing chrome
                // adds 200, and tvOS scrolls the page 116 pt to park the focused Play button where
                // it wants it. With the line up here the block measures zero, the chrome is
                // suppressed with it, the content is exactly one viewport and the page cannot be
                // scrolled at all. Measured: that is the last shape that still moved once the
                // chrome stopped being offered to pages that have real rows.
                    if !hasBelowFoldSections(vm: vm), let caption = techFacts(vm: vm).caption {
                        DetailFileCaption(caption: caption)
                            .padding(.horizontal, -metrics.rowInset)
                    }
                }
                .padding(.horizontal, metrics.rowInset)
    }

    /// Everything under the first page.
    @ViewBuilder
    private func pageContent(vm: DetailViewModel) -> some View {
                // No synopsis block here any more (upstream#146). Three lines of it sit in the
                // first viewport and the whole of it is behind More Details, so a third copy under
                // the fold was the page saying the same thing twice with a focus stop between.
                // Up out of the FIRST section below the fold has to be REDIRECTED, not merely
                // resolved. With the secondaries out of the focus engine Play is the only candidate
                // left, and from a card far to the right it is too far sideways for the engine to
                // reach at all, so the move simply does not happen (reported on the Apple TV,
                // 2026-09-14). Sections further down move up into their predecessor, which is a
                // full-width row, and must NOT redirect or an up-move from Related would skip the
                // cast row. Hence `active:` rather than a modifier on one row.
                let hasCast = !(vm.item.people?.isEmpty ?? true)

                // Off the upright iPhone the cast sits on the first page (`infusePrimary`); the
                // extras row under the fold then moves up into it, as before.
                if isPhonePortrait {
                    castRow(vm: vm)
                }

                if vm.hasTrailersOrExtras {
                    extrasRow(vm: vm)
                        .onFocusMoveUp(active: isPhonePortrait && !hasCast) { playButtonFocused = true }
                        .environment(\.rowFocusGate, rowGate(.extras, ids: extraCardIDs(vm: vm)))
                        .libraryGridCardText()
                }

                if !vm.similarItems.isEmpty {
                    HorizontalMediaRow(
                        title: "detail.similar",
                        items: vm.similarItems,
                        imageURLProvider: { vm.posterURL(for: $0) },
                        onItemSelected: { navigateToItem = $0 },
                        cardStyle: .poster
                    )
                    .onFocusMoveUp(active: isPhonePortrait && !hasCast && !vm.hasTrailersOrExtras) { playButtonFocused = true }
                    .environment(\.rowFocusGate, rowGate(.similar, ids: vm.similarItems.map(\.originKey)))
                    .libraryGridCardText()
                }

                // Same split the search screen teaches: what the server has on top, what it would have
                // to fetch below, under the header the catalog already uses.
                if !vm.catalogSimilar.isEmpty {
                    SeerrHorizontalMediaRow(
                        title: "search.section.catalog",
                        items: vm.catalogSimilar,
                        onItemSelected: { navigateToSeerrRequest = $0 }
                    )
                    .onFocusMoveUp(active: isPhonePortrait && !hasCast && !vm.hasTrailersOrExtras && vm.similarItems.isEmpty) {
                        playButtonFocused = true
                    }
                    .environment(\.rowFocusGate, rowGate(.catalog, ids: vm.catalogSimilar.map(\.stableKey)))
                    .libraryGridCardText()
                }

                // upstream#146, after Infuse: one non-focusable line closing the page with what the
                // file actually is. The tech strip that used to carry these facts is gone; this is
                // the part of it worth keeping in sight, and it costs a line instead of a third of
                // a screen. On a page with no rows at all it moves into the first viewport instead,
                // see `hasBelowFoldSections`.
                if hasBelowFoldSections(vm: vm), let caption = techFacts(vm: vm).caption {
                    DetailFileCaption(caption: caption, trailing: !isPhonePortrait)
                }
    }

    // MARK: - Glass Panel

    private func glassPanel(vm: DetailViewModel) -> some View {
        // Centred on the upright iPhone, like the logo above it and the buttons below.
        VStack(alignment: isPhonePortrait ? .center : .leading, spacing: 16) {
            // Title/logo lives in the hero slot (see DetailContentOverlay); panel opens into the metadata row.
            if vm.item.kind == .episode, let series = vm.item.seriesName {
                Text(episodeSubtitle(vm: vm, seriesName: series))
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }

            // Metadata line with the tagline set against it; genres and studios moved into More
            // Details (upstream#146 round 2).
            DetailInfoRows(
                item: vm.item,
                hasFullDetail: vm.hasFullDetail
            ) {
                // Portrait puts the pills on a line of their own: the panel is one narrow column
                // there, and four of them on the metadata line pushed it past the screen edge and
                // dragged the studios line out with it (measured on the iPhone, 2026-09-14).
                if isPhonePortrait {
                    VStack(spacing: 8) {
                        ItemMetadataRow(item: vm.item, externalRatings: vm.externalRatings, awaitingExternalRatings: vm.isAwaitingExternalRatings, userRating: vm.rating)
                        let pills = formatBadgePills(vm: vm)
                        if !pills.isEmpty {
                            FormatBadgeRow(pills: pills)
                        }
                    }
                } else {
                    // One line where it fits. Where it does not (the iPhone Duo's inner display
                    // upright, 669 pt) the pills were squeezed to slivers with their letters stacked,
                    // so they move to a line of their own, as in portrait.
                    ViewThatFits(in: .horizontal) {
                        ItemMetadataRow(
                            item: vm.item,
                            badges: formatBadges(vm: vm),
                            externalRatings: vm.externalRatings,
                            awaitingExternalRatings: vm.isAwaitingExternalRatings,
                            userRating: vm.rating
                        )
                        VStack(alignment: .leading, spacing: 8) {
                            ItemMetadataRow(item: vm.item, externalRatings: vm.externalRatings, awaitingExternalRatings: vm.isAwaitingExternalRatings, userRating: vm.rating)
                            let pills = formatBadgePills(vm: vm)
                            if !pills.isEmpty {
                                FormatBadgeRow(pills: pills)
                            }
                        }
                    }
                }
            }

            // upstream#146: the plot belongs in the viewport the viewer actually meets. The box
            // below the fold keeps the full text; this is the teaser that decides whether they
            // scroll to it. The upright iPhone has it under the buttons instead.
            if !isPhonePortrait { heroSynopsis(vm: vm) }
        }
        // Aventurin follows Infuse here: no glass plate, the text stands on the backdrop's scrim in
        // a column on the left half, so the artwork keeps the right half to itself.
        .frame(maxWidth: isPhonePortrait ? CGFloat.infinity : DetailTextColumn.maxWidth,
               alignment: isPhonePortrait ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: isPhonePortrait ? .center : .leading)
    }

    private func heroSynopsis(vm: DetailViewModel) -> some View {
        DetailHeroSynopsis(
            text: vm.item.overview,
            isPending: !vm.hasFullDetail,
            spoilerItem: vm.item,
            onTap: { openMoreDetails(vm: vm) },
            expandsInPlace: isPhonePortrait
        )
    }

    // MARK: - Infuse layout (Aventurin)

    /// The first page as Infuse draws a film: title column and the button grid over the backdrop,
    /// and the cast along the bottom of the same screen, so the page is not half empty.
    private func infusePrimary(vm: DetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 36) {
                InfuseHeaderText(
                    title: vm.item.kind == .episode ? (vm.item.seriesName ?? vm.item.name) : vm.item.name,
                    subtitle: infuseSubtitle(vm: vm),
                    genres: vm.item.genres ?? [],
                    facts: { infuseFacts(vm: vm) },
                    ratings: {
                        ItemMetadataRow(
                            item: vm.item,
                            externalRatings: vm.externalRatings,
                            awaitingExternalRatings: vm.isAwaitingExternalRatings,
                            userRating: vm.rating,
                            ratingsOnly: true,
                            iconHeight: InfuseMetrics.metaSize * 1.15
                        )
                    },
                    synopsis: { infuseSynopsis(vm: vm) },
                    design: .rounded,
                    spacing: 20
                )
                infuseButtons(vm: vm)
            }
            .padding(.horizontal, metrics.rowInset)

            Spacer(minLength: 40)

            castRow(vm: vm)

            if !hasBelowFoldSections(vm: vm), let caption = techFacts(vm: vm).caption {
                DetailFileCaption(caption: caption, trailing: true)
            }
        }
    }

    @ViewBuilder
    private func castRow(vm: DetailViewModel) -> some View {
        if let people = vm.item.people, !people.isEmpty {
            let cast = jellyfinCastMembers(
                from: people,
                imageService: dependencies.artworkService,
                imageWidth: metrics.castImageWidth,
                serverID: vm.item.serverID,
                showsCharacters: dependencies.appearancePreferences.animeCastShowsCharacters && vm.item.isAnime
            )
            MediaCastRow(
                members: cast,
                focusedID: $focusedCastID,
                onSelect: { handlePersonTap($0) }
            )
            .onFocusMoveUp(active: isPhonePortrait) { playButtonFocused = true }
            .onChange(of: focusedCastID) { _, newID in
                aimFirstCastEntry(at: newID, in: cast)
            }
            .environment(\.rowFocusGate, rowGate(.cast, ids: cast.mergingDuplicatePeople().map(\.id)))
        }
    }

    /// A row's gate on the TV; nil on the upright iPhone, which keeps stock navigation.
    private func rowGate(_ row: PageRow, ids: [String]) -> RowFocusGate? {
        guard !isPhonePortrait, let first = ids.first else { return nil }
        // A remembered card the row no longer holds would leave it with no way in.
        let remembered = rowMemory[row].flatMap { ids.contains($0) ? $0 : nil }
        return RowFocusGate(
            isClosed: focusRow != row,
            entryID: remembered ?? first,
            remember: { id in
                rowMemory[row] = id
                if focusRow != row { focusRow = row }
            }
        )
    }

    private func extraCardIDs(vm: DetailViewModel) -> [String] {
        vm.localTrailers.map(\.originKey) + vm.remoteTrailers.map(\.id) + vm.specialFeatures.map(\.originKey)
    }

    /// "1 Std. 40 Min." in German, the system's own abbreviation elsewhere.
    private func runtimeText(_ length: Duration) -> String {
        guard Locale.current.language.languageCode == .german else { return length.durationDisplay }
        let minutes = Int(length.components.seconds / 60)
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return "\(rest) Min." }
        return rest == 0 ? "\(hours) Std." : "\(hours) Std. \(rest) Min."
    }

    /// The teaser is a focus stop on the TV: a press opens the whole text over the page. While
    /// spoilers veil it the press goes to More Details, which is where the veil is lifted.
    private func infuseSynopsis(vm: DetailViewModel) -> some View {
        Button {
            if isSynopsisVeiled(vm: vm) || (vm.item.overview ?? "").isEmpty {
                openMoreDetails(vm: vm)
            } else {
                synopsisOverlayText = vm.item.overview
            }
        } label: {
            DetailHeroSynopsis(
                text: vm.item.overview,
                isPending: !vm.hasFullDetail,
                spoilerItem: vm.item
            )
        }
        .buttonStyle(SynopsisButtonStyle())
        .focused($synopsisFocused)
        .focusSuppressed(focusRow != nil)
        .fullScreenCoverCompat(isPresented: Binding(
            get: { synopsisOverlayText != nil },
            set: { if !$0 { synopsisOverlayText = nil } }
        )) {
            TextOverlay(text: synopsisOverlayText ?? "", isPresented: Binding(
                get: { synopsisOverlayText != nil },
                set: { if !$0 { synopsisOverlayText = nil } }
            ))
        }
    }

    /// An episode opened on its own reads like the show page: "S4 • E2 - Mailman" under the show.
    private func infuseSubtitle(vm: DetailViewModel) -> String? {
        guard vm.item.kind == .episode else { return nil }
        var parts: [String] = []
        if let season = vm.item.parentIndexNumber, let number = vm.item.indexNumber {
            parts.append("S\(season) • E\(number)")
        }
        parts.append(vm.item.name)
        return parts.joined(separator: " - ")
    }

    /// Year, runtime, age rating and the file's format boxes.
    private func infuseFacts(vm: DetailViewModel) -> some View {
        var runtime: String? = nil
        if let length = vm.item.runtime, length > .zero { runtime = runtimeText(length) }
        let runtimeLabel = runtime
        let year = vm.item.productionYear.map { String($0) }
        let pills = formatBadgePills(vm: vm)
        return HStack(spacing: 18) {
            if let year {
                Text(verbatim: year)
            }
            if let runtimeLabel {
                Text(verbatim: runtimeLabel)
            }
            // Boxes in the line's own size; the age rating coloured by its band.
            HStack(spacing: 10) {
                if let ageRating = vm.item.officialRating {
                    InfuseFactBadge(text: ageRating, fill: AgeRatingTone.color(for: ageRating))
                }
                ForEach(pills, id: \.self) { pill in
                    InfuseFactBadge(text: pill)
                }
            }
        }
        .lineLimit(1)
    }

    /// Watched, rating, favourite and More as icons over Play and Trailer (or Restart), the grid the
    /// series page uses.
    private func infuseButtons(vm: DetailViewModel) -> some View {
        VStack(spacing: InfuseMetrics.buttonSpacing) {
            HStack(spacing: InfuseMetrics.buttonSpacing) {
                InfuseActionButton(
                    systemImage: vm.isPlayed ? "checkmark" : "eye",
                    accessibilityTitle: vm.isPlayed ? "detail.markUnwatched" : "detail.markWatched",
                    action: { Task { await vm.togglePlayed() } }
                )
                .focused($focusedAction, equals: .watched)
                .focusSuppressed(focusRow != nil || (synopsisFocused && lastIconAction != .watched))
                if dependencies.capabilities(for: vm.item).userRating {
                    InfuseActionButton(
                        systemImage: vm.rating == nil ? "star" : "star.fill",
                        accessibilityTitle: vm.rating == nil ? "detail.rate" : "detail.rating",
                        action: { ratingPrompt = RatingPrompt(itemID: vm.item.id) }
                    )
                    .focused($focusedAction, equals: .rating)
                    .focusSuppressed(focusRow != nil || (synopsisFocused && lastIconAction != .rating))
                }
                if vm.item.kind != .episode, FavoritesAvailability.offersAction(dependencies.capabilities(for: vm.item)) {
                    InfuseActionButton(
                        systemImage: vm.isFavorite ? "heart.fill" : "heart",
                        accessibilityTitle: vm.isFavorite ? "detail.unfavorite" : "detail.favorite",
                        action: { Task { await vm.toggleFavorite() } }
                    )
                    .focused($focusedAction, equals: .favorite)
                    .focusSuppressed(focusRow != nil || (synopsisFocused && lastIconAction != .favorite))
                }
                InfuseActionButton(systemImage: "ellipsis", accessibilityTitle: "detail.more") {
                    morePanel.open(infuseMoreActions(vm: vm))
                }
                .focused($focusedAction, equals: .more)
                .focusSuppressed(focusRow != nil || (synopsisFocused && lastIconAction != .more))
                #if os(iOS)
                DownloadActionButton(item: vm.item, sourceID: versionSelection.preferredSourceID(for: vm.item), target: $downloadTarget)
                #endif
            }
            HStack(spacing: InfuseMetrics.buttonSpacing) {
                InfuseActionButton(
                    systemImage: "play.fill",
                    title: playButtonTitle(vm: vm),
                    isProminent: true,
                    progress: playProgressFraction(vm: vm),
                    action: { requestPlay(fromBeginning: false) }
                )
                .focused($focusedAction, equals: .play)
                .focused($playButtonFocused)
                .focusSuppressed(synopsisFocused)
                infuseSecondButton(vm: vm)
            }
        }
        .frame(maxWidth: InfuseMetrics.gridWidth)
        // One section the full width of the page, so Up out of any row enters it, from a cast card
        // far right of the buttons too, and lands on Play, the only button left in the focus engine
        // while focus is below. At the buttons' own width a card past their right edge found
        // nothing above it and the move went nowhere.
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSectionCompat()
        .onChange(of: focusedAction) { _, action in
            if action != nil { focusRow = nil }
            if let action, [.watched, .rating, .favorite, .more].contains(action) {
                lastIconAction = action
            }
        }
    }

    @ViewBuilder
    private func infuseSecondButton(vm: DetailViewModel) -> some View {
        if vm.hasTrailer {
            InfuseActionButton(systemImage: "play.rectangle", title: "detail.trailer") { jumpToTrailers(vm: vm) }
                .focused($focusedAction, equals: .trailer)
                .focusSuppressed(focusRow != nil || synopsisFocused)
        } else if hasProgress(vm: vm) {
            InfuseActionButton(systemImage: "arrow.counterclockwise", title: "detail.replay") {
                requestPlay(fromBeginning: true)
            }
            .focused($focusedAction, equals: .replay)
            .focusSuppressed(focusRow != nil || synopsisFocused)
        } else {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: InfuseMetrics.buttonHeight)
        }
    }

    /// Trailer takes focus to the trailer row under the fold, so a film with several trailers shows
    /// them all instead of the button picking one. Before the row has its cards, the single trailer
    /// plays as before.
    private func jumpToTrailers(vm: DetailViewModel) {
        if vm.hasTrailersOrExtras, let first = TrailersAndExtrasRow.firstCardID(
            localTrailers: vm.localTrailers,
            youTubeTrailers: vm.remoteTrailers,
            extras: vm.specialFeatures
        ) {
            // The row's entry card is the one left in the focus engine, so focus can land on it.
            let ids = extraCardIDs(vm: vm)
            focusedExtraID = rowMemory[.extras].flatMap { ids.contains($0) ? $0 : nil } ?? first
        } else {
            playTrailer(vm: vm)
        }
    }

    private func playTrailer(vm: DetailViewModel) {
        if let remote = vm.remoteTrailer {
            youTubeTrailer = remote
            return
        }
        Task {
            if let trailer = await vm.loadTrailer() {
                extraItem = trailer
                showExtra = true
            }
        }
    }

    /// What the grid has no button for, then the page's usual rarely-used actions.
    private func infuseMoreActions(vm: DetailViewModel) -> [DetailMoreAction] {
        var actions: [DetailMoreAction] = []
        if VersionSelection.isOffered(for: vm.item) || !twins.isEmpty {
            let sources = vm.item.selectableVersions
            let serverName = session.server?.name
            let currentTwins = twins
            actions.append(DetailMoreAction(
                id: .version,
                title: "detail.version.button",
                systemImage: "film.stack",
                trailing: versionButtonSubtitle(vm: vm),
                perform: {
                    versionChoice = VersionPickerChoice(
                        item: vm.item,
                        sources: sources,
                        selectedID: versionSelection.resolvedSource(for: vm.item)?.id,
                        serverName: serverName,
                        twins: currentTwins
                    )
                }
            ))
        }
        if let source = versionSelection.resolvedSource(for: vm.item),
           TrackPickSelection.isOffered(for: source) {
            actions.append(DetailMoreAction(
                id: .tracks,
                title: "detail.tracks.button",
                systemImage: "captions.bubble",
                trailing: trackPick.pillSubtitle(for: vm.item, source: source),
                perform: {
                    trackChoice = TrackPickerChoice(item: vm.item, source: source, selection: trackPick)
                }
            ))
        }
        if vm.hasTrailer, hasProgress(vm: vm) {
            actions.append(DetailMoreAction(
                id: .replay,
                title: "detail.replay",
                systemImage: "arrow.counterclockwise",
                perform: { requestPlay(fromBeginning: true) }
            ))
        }
        if vm.item.kind == .episode, let seriesId = vm.item.seriesId {
            let seriesName = vm.item.seriesName ?? ""
            actions.append(DetailMoreAction(
                id: .goToShow,
                title: "detail.showSeries",
                systemImage: "tv",
                perform: { navigateToSeries = MediaItem(seriesStub: seriesId, name: seriesName) }
            ))
        }
        return actions + moreActions(vm: vm)
    }

    /// upstream#145. Reads the version the page is showing, the same source id the tech strip below
    /// uses, so the pills cannot describe a copy the viewer did not pick.
    private func formatBadges(vm: DetailViewModel) -> [AnyView] {
        FormatBadgeRow.extras(
            for: vm.item,
            sourceID: versionSelection.preferredSourceID(for: vm.item),
            enabled: dependencies.appearancePreferences.showDetailBadges,
            carriesHDR10Plus: carriesHDR10Plus(vm: vm)
        )
    }

    /// The same pills for the portrait layout, which places the row itself instead of handing it to
    /// the metadata line as a segment.
    private func formatBadgePills(vm: DetailViewModel) -> [String] {
        FormatBadgeRow.pills(
            for: vm.item,
            sourceID: versionSelection.preferredSourceID(for: vm.item),
            enabled: dependencies.appearancePreferences.showDetailBadges,
            carriesHDR10Plus: carriesHDR10Plus(vm: vm)
        )
    }

    /// The file the probe would open. Keyed on the resolved source rather than on `hasFullDetail`,
    /// because a page can render from a slim item that carries no media sources at all: the id only
    /// appears once the detail round trip has landed, and that is the moment there is something to
    /// ask about.
    /// Once per fetched item, and only while servers are combined.
    private var twinLookupKey: String {
        guard viewModel?.hasFullDetail == true, let item = viewModel?.item else { return "" }
        return "\(item.originKey)|\(dependencies.sessionRegistry.participantsRevision)"
    }

    /// Every combined server but this page's own, with the account that reads each one.
    private var twinSources: [TwinSource] {
        let participants = dependencies.sessionRegistry.participants
        guard participants.count > 1 else { return [] }
        return participants.compactMap { participant in
            guard let server = participant.server,
                  let userID = participant.isActive ? appState.activeUser?.id : participant.userID
            else { return nil }
            return TwinSource(serverID: server.id, serverName: server.name, userID: userID, itemService: participant.backend.items)
        }
    }

    /// The page's track pick for the item Play hands the player, read against the version it starts.
    private var launchTrackPick: LaunchTrackPick? {
        let target = viewModel.map { $0.resolvedForPlayback($0.item) } ?? item
        return trackPick.resolved(for: target, source: versionSelection.resolvedSource(for: target))
    }

    /// The version in force, and its server once other servers' copies are on offer, since the
    /// same "4K" can then mean either one.

    private func versionButtonSubtitle(vm: DetailViewModel) -> String? {
        let sources = vm.item.selectableVersions
        let source = versionSelection.resolvedSource(for: vm.item)
        let label = sources.count > 1 ? source.map(sources.distinguishingLabel) : source?.resolutionLabel
        guard !twins.isEmpty, let name = session.server?.name else { return label }
        return [name, label].compactMap { $0 }.joined(separator: " · ")
    }

    private var hdr10PlusProbeKey: String {
        guard let item = viewModel?.item else { return "-" }
        let source = item.version(id: versionSelection.preferredSourceID(for: item))
        return [item.id, source?.id ?? "-"].joined(separator: "|")
    }

    /// AE#579. The server cannot see an in-band HDR10+ SEI, so the page asks the engine once per
    /// version and repaints the pill if the answer comes back positive.
    private func carriesHDR10Plus(vm: DetailViewModel) -> Bool {
        dependencies.hdr10PlusProbeStore.carriesHDR10Plus(
            item: vm.item,
            sourceID: versionSelection.preferredSourceID(for: vm.item))
    }

    /// The More Details button's action, shared with a tap on the panel's synopsis teaser.
    private func openMoreDetails(vm: DetailViewModel) {
        if isSynopsisVeiled(vm: vm) {
            SpoilerReveal.reveal(vm.item, dependencies: dependencies, appState: appState)
        } else {
            isPresentingMoreDetails = true
        }
    }

    private func isSynopsisVeiled(vm: DetailViewModel) -> Bool {
        SpoilerReveal.isHidden(vm.item, dependencies: dependencies, appState: appState)
    }

    /// Everything the page can say about the copy it is describing. Read once per body pass and
    /// handed to both the reader and the caption line, so the two cannot describe different files.
    /// Whether anything below the fold is a section rather than the closing caption line. It decides
    /// where that line is drawn, and through it whether the page is scrollable at all.
    private func hasBelowFoldSections(vm: DetailViewModel) -> Bool {
        (isPhonePortrait && !(vm.item.people?.isEmpty ?? true)) || vm.hasTrailersOrExtras
            || !vm.similarItems.isEmpty || !vm.catalogSimilar.isEmpty
    }

    /// upstream#179 and #195. Frame grabs are 16:9; an extra without one borrows the page's own backdrop.
    private func extrasRow(vm: DetailViewModel) -> some View {
        TrailersAndExtrasRow(
            localTrailers: vm.localTrailers,
            youTubeTrailers: vm.remoteTrailers,
            extras: vm.specialFeatures,
            imageURLProvider: { dependencies.artworkService.episodeThumbnailURL(for: $0) },
            fallbackURLProvider: { _ in vm.backdropURL(for: vm.item) },
            onItemSelected: { extra in
                extraItem = extra
                showExtra = true
            },
            onYouTubeSelected: { trailer in
                youTubeTrailer = trailer
            },
            focusedID: $focusedExtraID
        )
    }

    private func techFacts(vm: DetailViewModel) -> TechFacts {
        TechFacts.resolve(item: vm.item, sourceID: versionSelection.preferredSourceID(for: vm.item))
    }

    /// Play starts the version the page shows. It used to open the picker instead, which put a
    /// question between the viewer and every start and told nobody it was coming (upstream#139).
    private func requestPlay(fromBeginning: Bool) {
        playFromBeginning = fromBeginning
        showPlayer = true
    }

    // MARK: - Action Buttons

    /// Button row below the glass panel, outside it (upstream#15 round 6); each GlassActionButton carries its own material so the row needs no plate.
    /// iPhone portrait stacks a full-width primary action over a collapsed secondary row; other layouts keep the single scrollable row.
    private func actionButtonRow(vm: DetailViewModel) -> some View {
        Group {
            if isPhonePortrait {
                VStack(spacing: 12) {
                    primaryActionButton(vm: vm)
                        .frame(maxWidth: .infinity)
                    // Centered, and wrapping to a second line rather than scrolling.
                    DetailActionRow(alignment: .center, balanced: true) {
                        secondaryActionButtons(vm: vm)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                DetailActionRow {
                    primaryActionButton(vm: vm)
                    secondaryActionButtons(vm: vm)
                        .focusSuppressed(focusedAction == nil && !morePanel.holdsRowOpen)
                }
            }
        }
    }

    private func primaryActionButton(vm: DetailViewModel) -> some View {
        GlassActionButton(
            title: playButtonTitle(vm: vm),
            systemImage: "play.fill",
            isProminent: true,
            subtitle: resumeRemaining(vm: vm),
            progressFraction: playProgressFraction(vm: vm),
            action: {
                requestPlay(fromBeginning: false)
            }
        )
        .focused($focusedAction, equals: .play)
        .focused($playButtonFocused)
        #if os(iOS)
        .contextMenu {
            if dependencies.downloadStore.completedItem(vm.item.id) != nil {
                Button("downloads.action.streamFromServer", systemImage: "network") {
                    streamFromServer = true
                    requestPlay(fromBeginning: false)
                }
            }
        }
        #endif
    }

    @ViewBuilder
    private func secondaryActionButtons(vm: DetailViewModel) -> some View {
            // First after Play: this is a play decision. Only a multi-source item grows it, so its
            // presence answers "does this have more than one version" before it is ever pressed
            // (upstream#139). Its label is the part of the version's name the others do not share,
            // since the shared start is what a truncation keeps (upstream#172).
            if VersionSelection.isOffered(for: vm.item) || !twins.isEmpty {
                let sources = vm.item.selectableVersions
                GlassActionButton(
                    title: "detail.version.button",
                    systemImage: "film.stack",
                    subtitle: versionButtonSubtitle(vm: vm),
                    alwaysShowsLabel: VersionSelection.labelStaysOpen,
                    action: {
                        versionChoice = VersionPickerChoice(
                            item: vm.item,
                            sources: sources,
                            selectedID: versionSelection.resolvedSource(for: vm.item)?.id,
                            serverName: session.server?.name,
                            twins: twins
                        )
                    }
                )
                .focused($focusedAction, equals: .version)
            }

            // Right after Version, because the tracks it lists are that version's (upstream#250).
            if let source = versionSelection.resolvedSource(for: vm.item),
               TrackPickSelection.isOffered(for: source) {
                GlassActionButton(
                    title: "detail.tracks.button",
                    systemImage: "captions.bubble",
                    subtitle: trackPick.pillSubtitle(for: vm.item, source: source),
                    alwaysShowsLabel: VersionSelection.labelStaysOpen,
                    action: {
                        trackChoice = TrackPickerChoice(item: vm.item, source: source, selection: trackPick)
                    }
                )
                .focused($focusedAction, equals: .tracks)
            }

            if hasProgress(vm: vm) {
                GlassActionButton(
                    title: "detail.replay",
                    systemImage: "arrow.counterclockwise",
                    action: {
                        requestPlay(fromBeginning: true)
                    }
                )
                .focused($focusedAction, equals: .replay)
            }

            if vm.hasTrailer {
                GlassActionButton(
                    title: "detail.trailer",
                    systemImage: "play.rectangle",
                    action: {
                        if let remote = vm.remoteTrailer {
                            youTubeTrailer = remote
                            return
                        }
                        Task {
                            if let trailer = await vm.loadTrailer() {
                                extraItem = trailer
                                showExtra = true
                            }
                        }
                    }
                )
                .focused($focusedAction, equals: .trailer)
            }

            if vm.item.kind != .episode, FavoritesAvailability.offersAction(dependencies.capabilities(for: vm.item)) {
                GlassActionButton(
                    title: vm.isFavorite ? "detail.unfavorite" : "detail.favorite",
                    systemImage: vm.isFavorite ? "heart.fill" : "heart",
                    action: { Task { await vm.toggleFavorite() } }
                )
                .focused($focusedAction, equals: .favorite)
            }

            if vm.item.kind == .episode, let seriesId = vm.item.seriesId {
                GlassActionButton(
                    title: "detail.showSeries",
                    systemImage: "tv",
                    action: {
                        navigateToSeries = MediaItem(
                            seriesStub: seriesId,
                            name: vm.item.seriesName ?? ""
                        )
                    }
                )
                .focused($focusedAction, equals: .goToShow)
            }

            // No "Request in Seerr" on movie detail: the movie is already in Jellyfin. The button stays on series detail for continuing shows.

            GlassActionButton(
                title: vm.isPlayed ? "detail.markUnwatched" : "detail.markWatched",
                systemImage: vm.isPlayed ? "checkmark.circle.fill" : "checkmark.circle",
                action: { Task { await vm.togglePlayed() } }
            )
            .focused($focusedAction, equals: .watched)

            // Aventurin: the viewer's own score one press from Play, as in Infuse, rather than
            // behind More. Jellyfin's UserData.Rating, so every client and Scrob see it.
            if dependencies.capabilities(for: vm.item).userRating {
                GlassActionButton(
                    title: vm.rating == nil ? "detail.rate" : "detail.rating",
                    systemImage: vm.rating == nil ? "star" : "star.fill",
                    subtitle: vm.rating.map(RatingPickerSheet.label),
                    action: { ratingPrompt = RatingPrompt(itemID: vm.item.id) }
                )
                .focused($focusedAction, equals: .rating)
            }

            #if os(iOS)
            DownloadActionButton(item: vm.item, sourceID: versionSelection.preferredSourceID(for: vm.item), target: $downloadTarget)
            #endif

            DetailMoreButton(actions: moreActions(vm: vm), focus: $focusedAction, panel: morePanel)
    }

    /// The actions behind More, in panel order. A row of a dozen icon-only pills could not be told
    /// apart without focusing each one, so what a viewer reaches for rarely sits here, labelled.
    private func moreActions(vm: DetailViewModel) -> [DetailMoreAction] {
        var actions: [DetailMoreAction] = []

        // The rating left this panel for the action row (Aventurin), see `secondaryActionButtons`.

        if vm.item.kind == .movie, dependencies.trakt.isConnected {
            actions.append(.traktWatchlist(item: vm.item, trakt: dependencies.trakt))
        }

        // The page's only route to the full synopsis and the technical detail (upstream#146).
        // While the synopsis is veiled this is what lifts it, so the reader is never a way around
        // the spoiler rule (upstream#50). `eye.circle`, not `eye`, which the series page uses for
        // the per-series rule.
        let veiled = isSynopsisVeiled(vm: vm)
        actions.append(DetailMoreAction(
            id: .moreDetails,
            title: veiled ? "spoiler.reveal" : "detail.moreDetails",
            systemImage: veiled ? "eye.circle" : "info.circle",
            perform: { openMoreDetails(vm: vm) }
        ))

        if session.offersMetadataEditor(for: vm.item.kind, activeUser: appState.activeUser) {
            actions.append(DetailMoreAction(
                id: .editMetadata,
                title: "detail.editMetadata",
                systemImage: "pencil",
                perform: {
                    metadataEditorTarget = MetadataEditorTarget(id: vm.item.id, kind: vm.item.kind, title: vm.item.name)
                }
            ))
        }

        // Episodes only reach here via DetailRouterView's no-parent-series fallback; per-episode deletion isn't supported (delete lives on series detail, matching SeriesDetailView's !isShowingEpisode guard).
        if canDelete(vm.item) && vm.item.kind != .episode {
            actions.append(DetailMoreAction(
                id: .delete,
                title: "detail.delete.button",
                systemImage: "trash",
                isDestructive: true,
                perform: { isPresentingDeleteSheet = true }
            ))
        }

        return actions
    }

    // MARK: - Helpers

    private func hasProgress(vm: DetailViewModel) -> Bool {
        vm.effectiveState(of: vm.item).position > .zero
    }

    /// upstream#146: the label is the state. A finished title used to read "Play", which is true and
    /// says nothing; naming the replay is what tells the viewer they have seen this without their
    /// having to find the watched check in the row below.
    private func playButtonTitle(vm: DetailViewModel) -> LocalizedStringKey {
        let state = vm.effectiveState(of: vm.item)
        switch PlayActionState.resolve(position: state.position, isPlayed: state.isPlayed) {
        // Aventurin: always "Play". The bar in the button already says how far in the film is.
        case .fresh, .resume, .again: return "detail.play"
        }
    }

    /// Time left, not the position reached (upstream#146). The button draws a progress bar and so
    /// does every card in the app, and the card's label beside it has read "42 min" since
    /// upstream#99, so a timestamp here was the one place answering a different question. No "left"
    /// wrapper for the same reason the cards carry none: the bar says what the number counts.
    private func resumeRemaining(vm: DetailViewModel) -> String? {
        guard vm.effectiveState(of: vm.item).position > .zero else { return nil }
        return vm.item.resumeRemaining?.durationDisplay
    }

    /// 0…1 progress for the play button's overlay; nil when fresh or no run-time metadata.
    private func playProgressFraction(vm: DetailViewModel) -> Double? {
        let position = vm.effectiveState(of: vm.item).position
        guard position > .zero, let total = vm.item.runtime, total > .zero else {
            return nil
        }
        return min(1.0, max(0.0, position.ratio(to: total)))
    }

    private func episodeSubtitle(vm: DetailViewModel, seriesName: String) -> String {
        EpisodeMetadataFormatter.label(seriesName: seriesName,
                                       season: vm.item.parentIndexNumber,
                                       episode: vm.item.indexNumber,
                                       title: nil)
    }

    /// Open the person page. Jellyfin cast carries no TMDB id, so the page resolves one itself and
    /// gets this movie's id along for the same-name tie-break (upstream#143).
    /// Where a move down into the cast row lands. tvOS resolves it geometrically from the centre of
    /// whatever had focus, so an entry from a button halfway along the action row lands halfway along
    /// the cast row, and the column then travels on into Related (upstream#146 round 2). Nothing in
    /// the row has been visited at that point, so there is no remembered place to honour and the
    /// arbitrary one is simply arbitrary.
    ///
    /// Only the first entry is corrected. Redirecting every entry would also undo the row's own
    /// memory, so coming back up out of Related would lose the card the viewer was on, which is not
    /// what anyone asked for and not what tvOS does anywhere else.
    private func aimFirstCastEntry(at newID: String?, in cast: [CastMember]) {
        guard let newID, !castEntryAimed else { return }
        castEntryAimed = true
        guard let first = cast.first?.id, newID != first else { return }
        // A @FocusState write made synchronously inside its own onChange is dropped on tvOS; a hop
        // through the main queue is honoured (the season bar carries the same note).
        DispatchQueue.main.async { focusedCastID = first }
    }

    private func handlePersonTap(_ member: CastMember) {
        navigateToPerson = PersonRoute(
            member: member,
            sourceTMDBID: viewModel?.item.tmdbID ?? item.tmdbID
        )
    }
}
