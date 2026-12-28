import Testing
import Foundation
import AetherEngine
@testable import Aventurin

/// upstream#65: iOS turns captions on by itself when playback is muted. The engine reports that as
/// a `SystemCaptionRequest` and the app answers it with its own subtitles; this type owns the
/// policy so it stays testable without an engine.
@MainActor
struct SystemCaptionWindowTests {

    private func stream(index: Int, codec: String? = "subrip", lang: String? = "en",
                        title: String? = nil, forced: Bool? = nil) -> MediaTrack {
        MediaTrack(index: index, kind: .subtitle, codec: codec, language: lang,
                    displayTitle: nil, title: title, isDefault: nil, isForced: forced,
                    isExternal: false, height: nil, width: nil, channels: nil,
                    dynamicRange: nil, averageFrameRate: nil,
                    realFrameRate: nil, profile: nil, bitRate: nil, dvProfile: nil)
    }

    // MARK: - Opening

    @Test("a request while the output is muted opens the window")
    func opensWhenMuted() {
        #expect(SystemCaptionWindow.shouldOpen(subtitlesActive: false, volume: 0))
    }

    @Test("a very low volume still counts as muted")
    func opensWhenVeryQuiet() {
        #expect(SystemCaptionWindow.shouldOpen(subtitlesActive: false, volume: 0.1))
    }

    /// The skip-back and language-mismatch triggers arrive through the same signal; they are
    /// answered elsewhere and must not switch a second track on here.
    @Test("a request at normal volume belongs to another trigger and is ignored")
    func ignoresRequestAtAudibleVolume() {
        #expect(!SystemCaptionWindow.shouldOpen(subtitlesActive: false, volume: 0.4))
    }

    @Test("a running subtitle is left alone")
    func ignoresRequestWhileSubtitlesRun() {
        #expect(!SystemCaptionWindow.shouldOpen(subtitlesActive: true, volume: 0))
    }

    // MARK: - Closing

    @Test("the window closes as soon as the output is audible again")
    func closesWhenAudible() {
        let state = SystemCaptionWindow.State(streamIndex: 3)
        #expect(SystemCaptionWindow.shouldClose(state: state, volume: 0.2))
    }

    @Test("the window stays open while the output is still muted")
    func staysOpenWhileMuted() {
        let state = SystemCaptionWindow.State(streamIndex: 3)
        #expect(!SystemCaptionWindow.shouldClose(state: state, volume: 0))
        #expect(!SystemCaptionWindow.shouldClose(state: state, volume: 0.05))
    }

    @Test("no window, nothing to close")
    func nothingToCloseWithoutState() {
        #expect(!SystemCaptionWindow.shouldClose(state: nil, volume: 1))
    }

    // MARK: - Track resolution

    /// Device-observed: on a German device with English audio, iOS asked for the English rendition.
    /// The app's own subtitle language has to win over that.
    @Test("the subtitle language set in the app beats the language the system picked")
    func configuredSubtitleLanguageWins() {
        let streams = [stream(index: 1, lang: "de"), stream(index: 2, lang: "en")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "en",
            preferredSubtitleLanguage: "de", preferredLanguage: "de", audioLanguage: "en") == 1)
    }

    /// `preferredLanguage` is the app's effective audio language, which falls back to the device
    /// locale, so this is the "my language" case with nothing configured at all.
    @Test("without a configured subtitle language the app's own language wins")
    func appLanguageWinsWhenNothingConfigured() {
        let streams = [stream(index: 1, lang: "de"), stream(index: 2, lang: "en")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "en",
            preferredSubtitleLanguage: nil, preferredLanguage: "de", audioLanguage: "en") == 1)
    }

    @Test("with nothing in the configured languages the language being heard is used")
    func fallsBackToAudioLanguage() {
        let streams = [stream(index: 1, lang: "en"), stream(index: 2, lang: "fr")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "fr",
            preferredSubtitleLanguage: "de", preferredLanguage: "de", audioLanguage: "en") == 1)
    }

    @Test("the system's own pick is the last resort, not the first")
    func requestedLanguageIsTheLastResort() {
        let streams = [stream(index: 1, lang: "fr")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "fr",
            preferredSubtitleLanguage: "de", preferredLanguage: "de", audioLanguage: "en") == 1)
    }

    @Test("nothing matching means nothing is switched on")
    func resolvesToNothing() {
        let streams = [stream(index: 1, lang: "de")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "fr",
            preferredSubtitleLanguage: nil, preferredLanguage: "ja", audioLanguage: "ja") == nil)
    }

    /// Same live exception as the skip-back window: a broadcast subtitle stream states no language,
    /// so none of the four candidate languages can match it.
    @Test("on live an unlabelled track counts as the language being heard")
    func liveTakesTheUnlabelledTrack() {
        let streams = [stream(index: 1, codec: "dvb_teletext", lang: "und")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "en",
            preferredSubtitleLanguage: nil, preferredLanguage: "de", audioLanguage: "deu",
            unlabelledCountsAsHeard: true) == 1)
    }

    @Test("off live an unlabelled track is not taken")
    func vodLeavesUnlabelledTrackAlone() {
        let streams = [stream(index: 1, lang: "und")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "en",
            preferredSubtitleLanguage: nil, preferredLanguage: "de", audioLanguage: "deu") == nil)
    }

    @Test("a full track beats an SDH or forced one in the chosen language")
    func picksTheMostUsefulTrack() {
        let streams = [
            stream(index: 1, lang: "en", forced: true),
            stream(index: 2, lang: "en", title: "SDH"),
            stream(index: 3, lang: "en")
        ]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: nil,
            preferredSubtitleLanguage: "en", preferredLanguage: nil, audioLanguage: nil) == 3)
    }

    // MARK: - Moving back with "Subtitles on Skip Back" off

    private func makeViewModel() throws -> PlayerViewModel {
        let item = try JSONDecoder().decodeJellyfinItem(
            from: Data(#"{"Id":"ep-1","Name":"Episode","Type":"Episode","RunTimeTicks":36000000000}"#.utf8))
        return PlayerViewModel(
            item: item, startFromBeginning: false, playbackService: RecordingPlaybackService(), userID: "user",
            preferences: PlaybackPreferences(store: UserDefaults(suiteName: "test.rewind.\(UUID().uuidString)")!))
    }

    /// A scrub or a held rewind never passes `seekJump`, so its caption request used to be read as
    /// muted playback and opened subtitles that only a volume change closed.
    @Test("a scrub back claims the system's caption request, a seek forward does not")
    func scrubBackClaimsTheRequest() async throws {
        let vm = try makeViewModel()
        defer { vm.stopPlayback() }
        vm.playbackTime = 600
        await vm.seekItem(to: 700)
        #expect(!vm.isRightAfterBackwardSeek())
        await vm.seekItem(to: 300)
        #expect(vm.lastBackwardJumpAt == nil)
        #expect(vm.isRightAfterBackwardSeek())
        #expect(!vm.isRightAfterBackwardSeek(now: Date().addingTimeInterval(10)))
    }

    @Test("system captions are removed only on the bypass, after a move back, with the setting off")
    func removalRule() {
        func removes(route: VideoRoute = .remoteBypass, setting: Bool = false, active: Bool = false,
                     back: Bool = true, removals: Int = 0) -> Bool {
            PlayerViewModel.removesSystemCaptions(route: route, subtitlesOnSkipBack: setting, subtitlesActive: active,
                                                  rightAfterBackwardSeek: back, removals: removals)
        }
        #expect(removes())
        #expect(!removes(route: .loopback))
        #expect(!removes(setting: true))
        #expect(!removes(active: true))
        #expect(!removes(back: false))
        #expect(!removes(removals: PlayerViewModel.maximumSystemCaptionRemovals))
    }

    /// Closing a temporary window runs an automatic Off, which used to bring the forced track back.
    @Test("Off picked by the viewer survives an automatic Off")
    func viewerOffKeepsForcedFallbackOff() throws {
        let vm = try makeViewModel()
        defer { vm.stopPlayback() }
        vm.activePlayMethod = .directPlay
        vm.subtitleStreams = [stream(index: 3, lang: nil, forced: true)]
        vm.selectSubtitleTrack(id: nil)
        #expect(vm.forcedSubtitleFallback == .forcedTrack(streamIndex: 3))
        vm.selectSubtitleTrack(id: nil, userInitiated: true)
        #expect(vm.forcedSubtitleFallback == .none)
        vm.selectSubtitleTrack(id: nil, transient: true)
        #expect(vm.forcedSubtitleFallback == .none)
    }
}
