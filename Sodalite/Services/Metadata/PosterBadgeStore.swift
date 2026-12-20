import Foundation
import Observation

/// Fetches the half of the badge data that is not free (Sodalite#79).
///
/// Resolution rides along on every card query, but dynamic range and spatial audio only exist in
/// `MediaStreams`, and Jellyfin's DtoService answers that field with a `GetStaticMediaSources` call
/// per item, which is exactly the cost Sodalite#68 took out of the grids. So the streams are never
/// part of the card field set: they are fetched afterwards, batched by id, cached per item, and the
/// result lives here rather than in `FilterCache`, whose keys must keep carrying one single field
/// set no matter who writes them.
@Observable
@MainActor
final class PosterBadgeStore {

    /// Movies and episodes answer for themselves; a series has no streams of its own, so it is
    /// sampled from its newest episode. Everything else (collections, folders, playlists, music)
    /// is never asked about.
    private static let batchSize = 40

    /// The library service and user an item's server answers through. A nil user means the
    /// caller's, which is how the active server keeps reading `AppState.activeUser` (Sodalite#85).
    private let route: @MainActor (_ serverID: String?) -> (library: LibraryBackend, userID: String?)
    private let isEnabled: @MainActor () -> Bool

    /// `MediaItem.originKey` -> what its streams said. An entry with empty badges is a negative result and stops
    /// the id from being asked about again.
    private var enriched: [String: MediaBadges] = [:]
    private var inFlight: Set<String> = []
    /// Tail of the series-sampling chain. Home shows several rows at once, each with its own task,
    /// so per-row serialisation would still let ten rows fan out; the chain makes it one sample at
    /// a time for the whole app.
    private var seriesTail: Task<Void, Never>?

    /// `userID` is passed per call rather than resolved here: `DependencyContainer.activeUserID`
    /// reads the keychain, and the callers hold `AppState.activeUser?.id` already (same reason
    /// `spoilerPolicy(userID:)` takes it as a parameter, Sodalite#50).
    init(route: @escaping @MainActor (String?) -> (library: LibraryBackend, userID: String?),
         isEnabled: @escaping @MainActor () -> Bool) {
        self.route = route
        self.isEnabled = isEnabled
    }

    /// What the card should paint right now: the free resolution immediately, anything the
    /// enrichment has since found layered on top.
    func badges(for item: MediaItem) -> MediaBadges {
        let base = MediaBadgeResolver.badges(width: item.width, height: item.height, streams: item.tracks)
        guard let found = enriched[item.originKey] else { return base }
        return MediaBadges(resolution: found.resolution ?? base.resolution,
                           dynamicRange: found.dynamicRange ?? base.dynamicRange,
                           audio: found.audio ?? base.audio,
                           audioCodec: found.audioCodec ?? base.audioCodec,
                           channelLayout: found.channelLayout ?? base.channelLayout)
    }

    func enrich(userID: String, _ items: [MediaItem]) async {
        guard isEnabled() else { return }

        var direct: [MediaItem] = []
        var series: [MediaItem] = []
        // An item that already carries its streams (anything fetched with detailFields) answers
        // itself; asking the server again would buy nothing.
        // A sparse grid can hold one title in two slots when the server's order shifts between
        // pages (Sodalite#86); asking twice would trap the batch's keyed seed below.
        var seen: Set<String> = []
        for item in items where enriched[item.originKey] == nil && !inFlight.contains(item.originKey)
                                && item.tracks == nil && seen.insert(item.originKey).inserted {
            switch item.kind {
            case .movie, .episode: direct.append(item)
            case .series:          series.append(item)
            default:               continue
            }
        }
        guard !direct.isEmpty || !series.isEmpty else { return }

        let keys = Set((direct + series).map(\.originKey))
        inFlight.formUnion(keys)
        defer { inFlight.subtract(keys) }

        // One batch run per server: an id means nothing to a server that did not mint it.
        for (serverID, group) in Dictionary(grouping: direct, by: \.serverID) {
            let target = route(serverID)
            let ids = group.map(\.id)
            for start in stride(from: 0, to: ids.count, by: Self.batchSize) {
                await fetchBatch(Array(ids[start..<min(start + Self.batchSize, ids.count)]),
                                 serverID: serverID, library: target.library, userID: target.userID ?? userID)
            }
        }
        // Series go one at a time on purpose: a sample cannot be batched with another series', and
        // this chain is what keeps a screenful of rows from firing off ten badge samples at once
        // (the limiter's background lane, Sodalite#72/AsyncSemaphore.swift:9-19, only orders what's
        // already queued). Re-checked every iteration: `.task(id:)` cancelling mid-chain (scroll
        // away, profile switch, the setting turned off) must stop enqueueing new samples, not just
        // skip writing the ones already in flight (Audit 2026-09-25 NETWORK-5).
        for item in series {
            guard !Task.isCancelled, isEnabled() else { return }
            let target = route(item.serverID)
            await enqueueSample(item.id, serverID: item.serverID, library: target.library, userID: target.userID ?? userID)
        }
    }

    private func fetchBatch(_ ids: [String], serverID: String?, library: LibraryBackend, userID: String) async {
        let response: Page<MediaItem>
        do {
            response = try await library.getItems(
                userID: userID,
                query: MediaQuery(ids: ids, fields: ItemFields.minimal.adding(.mediaStreams)))
        } catch {
            return  // Nothing cached, so a later pass over the same row tries again.
        }
        // Seed every requested id, not just the answered ones: an item the server says nothing
        // about must not be asked a second time on every scroll.
        let key = { (id: String) in "\(serverID ?? "")|\(id)" }
        var found = Dictionary(uniqueKeysWithValues: ids.map { (key($0), MediaBadges()) })
        for item in response.items {
            found[key(item.id)] = MediaBadgeResolver.badges(width: item.width, height: item.height, streams: item.tracks)
        }
        enriched.merge(found) { _, new in new }
    }

    private func enqueueSample(_ seriesID: String, serverID: String?, library: LibraryBackend, userID: String) async {
        let previous = seriesTail
        let sample = Task { @MainActor [weak self] in
            await previous?.value
            await self?.sampleSeries(seriesID, serverID: serverID, library: library, userID: userID)
        }
        seriesTail = sample
        // `sample` is unstructured and does not inherit this call's cancellation on its own
        // (Audit 2026-09-25 NETWORK-5): without the handler, a `.task(id:)` cancelling here left
        // this one sample (and, transitively via `previous`, the whole remaining chain) running to
        // completion against the shared limiter.
        await withTaskCancellationHandler {
            await sample.value
        } onCancel: {
            sample.cancel()
        }
    }

    private func sampleSeries(_ seriesID: String, serverID: String?, library: LibraryBackend, userID: String) async {
        let query = MediaQuery(parent: seriesID,
                               kinds: [.episode],
                               sort: [.dateAdded],
                               direction: .descending,
                               page: .first(1),
                               fields: ItemFields.minimal.adding(.mediaStreams))
        guard let response = try? await library.getItems(userID: userID, query: query) else { return }
        enriched["\(serverID ?? "")|\(seriesID)"] = response.items.first.map {
            MediaBadgeResolver.badges(width: $0.width, height: $0.height, streams: $0.tracks)
        } ?? MediaBadges()
    }
}

// MARK: - Hackmanit: derived show and season ratings

/// The season and series scores the app derives from episode ratings (`RatingAggregate`), worked
/// out for the whole server in one sweep instead of only for shows whose page was opened with every
/// season loaded. The covers read the result straight from here, so a grid already on screen picks
/// it up without a reload, and the values are mirrored into Jellyfin's own user data so other
/// screens and devices see them too.
@Observable
@MainActor
final class DerivedRatingStore {
    /// Item id -> derived score; a nil value means "derived, and nothing rated".
    /// Hackmanit: the rated values are kept on the device too, so the covers carry them from the
    /// first frame after a launch instead of waiting for the next sweep.
    private var derived: [String: Double?] = DerivedRatingStore.loadPersisted() {
        didSet { schedulePersist() }
    }
    @ObservationIgnored private var persistTask: Task<Void, Never>?
    @ObservationIgnored private var sweepTask: Task<Void, Never>?
    private static let persistKey = "hackmanit.derivedRatings"

    private static func loadPersisted() -> [String: Double?] {
        guard let stored = UserDefaults.standard.dictionary(forKey: persistKey) as? [String: Double] else { return [:] }
        return stored.mapValues { .some($0) }
    }

    private func schedulePersist() {
        persistTask?.cancel()
        persistTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled else { return }
            let rated = self.derived.compactMapValues { $0 }
            UserDefaults.standard.set(rated, forKey: Self.persistKey)
        }
    }
    @ObservationIgnored private var sweeping = false
    /// When each user's library was last swept. A sweep reads every episode on the server, so it
    /// runs once and then at most every quarter of an hour, not on every visit of the tab.
    @ObservationIgnored private var lastSweep: [String: Date] = [:]
    private static let sweepInterval: TimeInterval = 15 * 60

    /// A detail page's own fresh value, so the covers follow a rating without waiting for a sweep.
    func record(_ value: Double?, for itemID: String) {
        if derived[itemID].map({ !RatingAggregate.same($0, value) }) ?? true {
            derived[itemID] = .some(value)
        }
    }

    /// The derived score for a show or season, `.none` when the sweep has not seen it.
    func rating(for itemID: String) -> Double?? {
        derived[itemID]
    }

    /// Fetches every episode and season, averages, and writes back what changed. Runs again each
    /// time a grid asks, so a rating given on a detail page reaches the covers on the way back.
    func sweep(userID: String, library: LibraryBackend, items: ItemsBackend) async {
        // Hackmanit: owned by the store, not by the grid that asked. A grid that left the screen
        // (a picker switch, another tab) cancelled the sweep halfway, so it often never finished.
        guard sweepTask == nil else { return }
        sweepTask = Task { [weak self] in
            await self?.runSweep(userID: userID, library: library, items: items)
            self?.sweepTask = nil
        }
    }

    private func runSweep(userID: String, library: LibraryBackend, items: ItemsBackend) async {
        guard !sweeping else { return }
        if let last = lastSweep[userID], Date().timeIntervalSince(last) < Self.sweepInterval { return }
        sweeping = true
        defer { sweeping = false }
        // The grid's own first page goes first; the sweep only fills in behind it.
        try? await Task.sleep(for: .seconds(3))
        guard !Task.isCancelled else { return }

        guard let episodes = await fetchAll(.episode, userID: userID, library: library),
              let seasons = await fetchAll(.season, userID: userID, library: library) else { return }

        var episodeRatings: [String: [Double?]] = [:]
        for episode in episodes {
            guard let seasonID = episode.seasonId else { continue }
            episodeRatings[seasonID, default: []].append(episode.userState?.rating)
        }

        var result: [String: Double?] = [:]
        var writes: [(id: String, value: Double?)] = []
        var seasonsBySeries: [String: [MediaItem]] = [:]
        for season in seasons {
            let value = RatingAggregate.average(episodeRatings[season.id] ?? [])
            result[season.id] = .some(value)
            // Hackmanit: never clears a stored value. A sweep that read the episodes short (a page
            // that failed, a server that answered partly) wiped the covers' ratings on the server.
            if value != nil, !RatingAggregate.same(value, season.userState?.rating) { writes.append((season.id, value)) }
            if let seriesID = season.seriesId { seasonsBySeries[seriesID, default: []].append(season) }
        }

        // Specials count only for a show that has nothing else, as on the detail page.
        for (seriesID, list) in seasonsBySeries {
            let regular = list.filter { ($0.indexNumber ?? 1) != 0 }
            let value = RatingAggregate.average((regular.isEmpty ? list : regular).map { result[$0.id] ?? nil })
            result[seriesID] = .some(value)
        }
        let storedSeries = await fetchStored(ids: Array(seasonsBySeries.keys), userID: userID, library: library)
        for seriesID in seasonsBySeries.keys {
            let value = result[seriesID] ?? nil
            if value != nil, !RatingAggregate.same(value, storedSeries[seriesID] ?? nil) { writes.append((seriesID, value)) }
        }

        // A show the sweep found nothing for keeps what the server or an earlier sweep had.
        var merged = derived
        for (id, value) in result where value != nil { merged[id] = value }
        derived = merged
        lastSweep[userID] = Date()
        for write in writes {
            try? await items.setRating(userID: userID, itemID: write.id, rating: write.value)
        }
    }

    private func fetchAll(_ kind: MediaKind, userID: String, library: LibraryBackend) async -> [MediaItem]? {
        var all: [MediaItem] = []
        var offset = 0
        // Small pages with a yield between them: each page is turned into items on the main actor,
        // and a thousand at once was a visible hitch.
        let pageSize = 300
        while true {
            await Task.yield()
            if Task.isCancelled { return nil }
            let query = MediaQuery(kinds: [kind],
                                   page: .offset(start: offset, limit: pageSize),
                                   fields: .minimal)
            guard let page = try? await library.getItems(userID: userID, query: query) else { return nil }
            all.append(contentsOf: page.items)
            offset += pageSize
            // Hackmanit: a short page is not the end. The server filters some items after paging
            // (parental rating, missing files), so a page can come back short with more behind it,
            // and stopping there left every show past it without a score. Only the total or an
            // empty page ends the walk.
            if page.items.isEmpty { return all }
            if let total = page.total {
                if offset >= total { return all }
            } else if page.items.count < pageSize {
                return all
            }
        }
    }

    private func fetchStored(ids: [String], userID: String, library: LibraryBackend) async -> [String: Double?] {
        var stored: [String: Double?] = [:]
        var start = 0
        while start < ids.count {
            let chunk = Array(ids[start..<min(start + 100, ids.count)])
            start += 100
            let query = MediaQuery(ids: chunk, kinds: [.series], fields: .minimal)
            guard let page = try? await library.getItems(userID: userID, query: query) else { continue }
            for item in page.items { stored[item.id] = .some(item.userState?.rating) }
        }
        return stored
    }
}
