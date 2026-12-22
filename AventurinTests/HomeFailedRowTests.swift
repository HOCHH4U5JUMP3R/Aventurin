import Foundation
import Testing
@testable import Aventurin

/// A Latest request that failed was read as "the server has nothing here": the row left Home, the
/// cached copy included, and nothing asked again while the rest of Home was fine.
@Suite(.serialized)
@MainActor
struct HomeFailedRowTests {
    final class FlakyService: LibraryBackend, @unchecked Sendable {
        var latestFails = false
        /// Libraries that fail while the others answer.
        var failingLibraries: Set<String> = []
        var movies: [MediaItem] = []
        var libraries = [MediaLibrary(id: "lib-movies", name: "Movies", collectionType: "movies")]

        struct Down: Error {}

        func getLibraries(userID: String) async throws -> [MediaLibrary] { libraries }
        func getLatestMedia(userID: String, parentID: String?, kinds: [MediaKind]?, limit: Int) async throws -> [MediaItem] {
            if latestFails || failingLibraries.contains(parentID ?? "") { throw Down() }
            return kinds == [.movie] ? movies : []
        }
        func getItems(userID: String, query: MediaQuery) async throws -> Page<MediaItem> { .init(items: [], total: 0) }
        func getResumeItems(userID: String, mediaType: String, limit: Int) async throws -> Page<MediaItem> {
            .init(items: [MediaItem(seriesStub: "resume", name: "resume")], total: 1)
        }
        func getNextUp(userID: String, seriesID: String?, limit: Int, rewatching: Bool) async throws -> Page<MediaItem> { .init(items: [], total: 0) }
        func getGenres(userID: String) async throws -> [NamedItem] { [] }
    }

    private func makeViewModel(_ service: FlakyService, serverID: String) -> HomeViewModel {
        let vm = HomeViewModel(
            libraryService: service,
            imageService: ArtworkService(baseURLProvider: { nil }),
            userID: "u1",
            serverID: serverID
        )
        // Each test starts its own retry.
        vm.rowRetryDelays = []
        return vm
    }

    private func withServer(_ body: (String) async throws -> Void) async throws {
        let serverID = "failedrow-\(UUID().uuidString)"
        let scope = ProfileKey(serverID: serverID, userID: "u1").storageScope
        HomeRowConfig.saveToStorage(HomeRowConfig.defaultConfig(), scope: scope)
        defer {
            UserDefaults.standard.removeObject(forKey: "homeRowConfigs.\(scope)")
            FilterCache.shared.evict(identity: CacheIdentity(serverID: serverID, userID: "u1"))
        }
        try await body(serverID)
    }

    private func movieIDs(_ vm: HomeViewModel) -> [String]? {
        vm.rows.first { $0.type == .latestMovies }?.items.map(\.id)
    }

    @Test func aFailedLatestKeepsTheRowOnScreenAndInTheCache() async throws {
        try await withServer { serverID in
            let service = FlakyService()
            service.movies = [MediaItem(seriesStub: "m1", name: "m1")]
            let vm = makeViewModel(service, serverID: serverID)
            await vm.loadContent()
            #expect(movieIDs(vm) == ["m1"])

            service.latestFails = true
            await vm.loadContent()

            #expect(movieIDs(vm) == ["m1"])
            #expect(vm.failedRowIDs.contains(HomeRowType.latestMovies.rawValue))
            #expect(movieIDs(makeViewModel(service, serverID: serverID)) == ["m1"])
        }
    }

    @Test func aRowThatFailedOnTheFirstLoadComesBackByItself() async throws {
        try await withServer { serverID in
            let service = FlakyService()
            service.movies = [MediaItem(seriesStub: "m1", name: "m1")]
            service.latestFails = true
            let vm = makeViewModel(service, serverID: serverID)
            vm.rowRetryDelays = Array(repeating: .milliseconds(100), count: 50)
            await vm.loadContent()
            #expect(movieIDs(vm) == nil)

            service.latestFails = false
            for _ in 0..<100 where movieIDs(vm) == nil { try await Task.sleep(for: .milliseconds(50)) }

            #expect(movieIDs(vm) == ["m1"])
            #expect(!vm.failedRowIDs.contains(HomeRowType.latestMovies.rawValue))
        }
    }

    @Test func anAnsweredEmptyRowStillLeaves() async throws {
        try await withServer { serverID in
            let service = FlakyService()
            service.movies = [MediaItem(seriesStub: "m1", name: "m1")]
            let vm = makeViewModel(service, serverID: serverID)
            await vm.loadContent()

            service.movies = []
            await vm.loadContent()

            #expect(movieIDs(vm) == nil)
            #expect(!vm.failedRowIDs.contains(HomeRowType.latestMovies.rawValue))
        }
    }

    @Test func oneFailedLibraryDoesNotHideTheOthers() async throws {
        try await withServer { serverID in
            let service = FlakyService()
            service.movies = [MediaItem(seriesStub: "m1", name: "m1")]
            service.failingLibraries = ["b"]
            let vm = makeViewModel(service, serverID: serverID)

            let lists = try await vm.latestLists(source: vm.sources[0], libraryIDs: ["a", "b"], kinds: [.movie], limit: 16)

            #expect(lists.map { $0.map(\.id) } == [["m1"], []])
        }
    }
}
