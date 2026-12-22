import XCTest
import AVFoundation
import Combine
import MediaPlayer
import ReadiumShared
import ReadiumNavigator
@testable import flureadium

// MARK: - Mock Listener

private final class MockTimebasedListener: TimebasedListener {
    var reachedLocatorCalls: [(locator: Locator, link: Link?)] = []
    var highlightCalls: [(locator: Locator?, wordLocator: Locator?)] = []
    var stateChanges: [ReadiumTimebasedState] = []
    var errors: [(error: Error, description: String?)] = []

    /// Fired after `errors` is appended: the playback-failure observers hop to
    /// the main actor, so a test cannot assert straight after posting.
    var onError: ((Error, String?) -> Void)?

    func timebasedNavigator(_ nav: FlutterTimebasedNavigator, didChangeState state: ReadiumTimebasedState) {
        stateChanges.append(state)
    }
    func timebasedNavigator(_ nav: FlutterTimebasedNavigator, encounteredError error: Error, withDescription desc: String?) {
        errors.append((error, desc))
        onError?(error, desc)
    }
    func timebasedNavigator(_ nav: FlutterTimebasedNavigator, reachedLocator locator: Locator, readingOrderLink: Link?) {
        reachedLocatorCalls.append((locator, readingOrderLink))
    }
    func timebasedNavigator(_ nav: FlutterTimebasedNavigator, requestsHighlightAt locator: Locator?, withWordLocator wordLocator: Locator?) {
        highlightCalls.append((locator, wordLocator))
    }
}

/// Guards the chapter-transition deadlock fix: the two delegate callbacks that
/// used to re-read `_audioNavigator?.playbackInfo` (a re-entrant
/// `AVPlayer.currentTime()` inside `AudioNavigator.go(to:)`) must now serve
/// state from cached off-lock values. Every test runs with `_audioNavigator`
/// left nil — proof the callback bodies never reach the live navigator.
@MainActor
final class FlutterAudioNavigatorTests: XCTestCase {

    // MARK: - Helpers

    private func makePublication() -> Publication {
        Publication(manifest: Manifest(metadata: Metadata(title: "Audio")))
    }

    /// Builds a publication with `count` resources in the `readingOrder`, so
    /// `resourceIndex` math in `shouldPlayNextResource` is meaningful.
    private func makePublication(readingOrderCount count: Int) -> Publication {
        let links = (0..<count).map { Link(href: "track\($0).mp3", mediaType: .mp3) }
        return Publication(manifest: Manifest(metadata: Metadata(title: "Audio"), readingOrder: links))
    }

    private func makeNavigator(readingOrderCount count: Int) -> (FlutterAudioNavigator, MockTimebasedListener) {
        let nav = FlutterAudioNavigator(
            publication: makePublication(readingOrderCount: count),
            preferences: FlutterAudioPreferences(),
            initialLocator: nil
        )
        let mock = MockTimebasedListener()
        nav.listener = mock
        return (nav, mock)
    }

    private func makeLocator(href: String = "track1.mp3") -> Locator {
        Locator(href: URL(string: href)!, mediaType: .mp3)
    }

    /// Builds the navigator WITHOUT `initNavigator()`, so `_audioNavigator`
    /// stays nil. The callbacks must still work from cached state.
    private func makeNavigator() -> (FlutterAudioNavigator, MockTimebasedListener) {
        let nav = FlutterAudioNavigator(
            publication: makePublication(),
            preferences: FlutterAudioPreferences(),
            initialLocator: nil
        )
        let mock = MockTimebasedListener()
        nav.listener = mock
        return (nav, mock)
    }

    // MARK: - Emission from cached state (the deadlock guard)

    func testLocationDidChangeEmitsFromCachedInfoWithoutNavigator() {
        let (nav, mock) = makeNavigator()
        nav._lastPlaybackInfo = MediaPlaybackInfo()
        nav.handleLocationChange(makeLocator())
        XCTAssertEqual(mock.stateChanges.count, 1,
            "locationDidChange must emit using cached info, not _audioNavigator.playbackInfo")
    }

    func testLoadedTimeRangesEmitsFromCachedStateWithoutNavigator() {
        let (nav, mock) = makeNavigator()
        nav._lastPlaybackInfo = MediaPlaybackInfo()
        nav.handleLocationChange(makeLocator())
        let before = mock.stateChanges.count
        nav.handleLoadedTimeRanges([0.0..<42.0])
        XCTAssertGreaterThan(mock.stateChanges.count, before,
            "loadedTimeRangesDidChange must emit using cached info + cached location")
    }

    // MARK: - Guard before any playback info is cached

    func testCallbacksDoNotEmitBeforeAnyPlaybackInfoCached() {
        let (nav, mock) = makeNavigator()
        nav.handleLocationChange(makeLocator())
        nav.handleLoadedTimeRanges([0.0..<10.0])
        XCTAssertEqual(mock.stateChanges.count, 0,
            "with no cached playback info, callbacks must guard and not emit timebased state")
    }

    // MARK: - End-of-book emits .ended

    func testShouldPlayNextResourceAtLastResourceEmitsEnded() {
        let (nav, mock) = makeNavigator(readingOrderCount: 3)
        let shouldContinue = nav.shouldPlayNext(info: MediaPlaybackInfo(resourceIndex: 2))
        XCTAssertFalse(shouldContinue,
            "at the last resource, playback must stop (return false)")
        XCTAssertEqual(mock.stateChanges.count, 1,
            "last resource must emit exactly one state change")
        XCTAssertEqual(mock.stateChanges.first?.state, .ended,
            "last resource must emit a .ended timebased state")
    }

    func testShouldPlayNextResourceBeforeLastReturnsTrueAndEmitsNothing() {
        let (nav, mock) = makeNavigator(readingOrderCount: 3)
        let shouldContinue = nav.shouldPlayNext(info: MediaPlaybackInfo(resourceIndex: 1))
        XCTAssertTrue(shouldContinue,
            "before the last resource, playback must continue (return true)")
        XCTAssertEqual(mock.stateChanges.count, 0,
            "a non-last resource must not emit any timebased state")
    }

    // MARK: - dispose() must not emit a phantom .ended

    func testDisposeDoesNotEmitEnded() {
        let (nav, mock) = makeNavigator(readingOrderCount: 3)
        nav.dispose()
        XCTAssertEqual(mock.stateChanges.count, 0,
            "dispose() is teardown, not end-of-book — it must not emit any timebased state")
        XCTAssertFalse(mock.stateChanges.contains { $0.state == .ended },
            "dispose() must not emit a phantom .ended; only shouldPlayNext at the last resource may emit .ended")
    }

    /// A closed audiobook must leave nothing on the lock screen or in CarPlay's
    /// Now Playing: `closePublication()` disposes the navigator, and stale info
    /// kept reporting rate 1.0 for a book that no longer plays (fablum-0wxs).
    func testDisposeClearsNowPlaying() {
        let saved = MPNowPlayingInfoCenter.default().nowPlayingInfo
        defer { MPNowPlayingInfoCenter.default().nowPlayingInfo = saved }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: "First Chapter",
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
        ]
        let (nav, _) = makeNavigator(readingOrderCount: 3)
        nav._nowPlayingUpdater.setupNowPlayingInfo()

        nav.dispose()

        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        XCTAssertNil(info[MPMediaItemPropertyTitle])
        XCTAssertNil(info[MPNowPlayingInfoPropertyPlaybackRate])
    }

    /// Now Playing is one record per process. A navigator that is not the one
    /// showing in it (an older session's late teardown, or another engine's
    /// navigator) must not blank the book that is playing.
    func testDisposeOfANavigatorNotShowingInNowPlayingLeavesIt() {
        let saved = MPNowPlayingInfoCenter.default().nowPlayingInfo
        defer { MPNowPlayingInfoCenter.default().nowPlayingInfo = saved }
        let (playing, _) = makeNavigator(readingOrderCount: 3)
        let (other, _) = makeNavigator(readingOrderCount: 3)
        playing._nowPlayingUpdater.setupNowPlayingInfo()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: "First Chapter",
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
        ]

        other.dispose()

        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        XCTAssertNotNil(info[MPMediaItemPropertyTitle])
        playing.dispose()
    }

    // MARK: - Locator listener still fires

    func testLocationDidChangeStillReachesLocatorListener() {
        let (nav, mock) = makeNavigator()
        nav.handleLocationChange(makeLocator(href: "track2.mp3"))
        XCTAssertEqual(mock.reachedLocatorCalls.count, 1,
            "locationDidChange must still forward the locator to the listener")
    }

    // MARK: - Playback-failure seam

    func testHandlePlaybackFailureForwardsErrorToListener() {
        let (nav, mock) = makeNavigator()
        let underlying = NSError(domain: "avf", code: 42)
        nav.handlePlaybackFailure(underlying, description: "boom")
        XCTAssertEqual(mock.errors.count, 1,
            "handlePlaybackFailure must forward the failure to the listener")
        XCTAssertEqual((mock.errors.first?.error as NSError?)?.code, 42,
            "the underlying error must be forwarded unchanged")
        XCTAssertEqual(mock.errors.first?.description, "boom")
    }

    func testHandlePlaybackFailureSynthesizesErrorWhenNil() {
        let (nav, mock) = makeNavigator()
        nav.handlePlaybackFailure(nil, description: "no underlying error")
        XCTAssertEqual(mock.errors.count, 1,
            "a nil AVFoundation error must still reach the listener")
        XCTAssertEqual((mock.errors.first?.error as NSError?)?.localizedDescription, "no underlying error",
            "the synthesized error must carry the description")
    }

    // MARK: - NotificationCenter observer lifecycle

    func testRegisterPlaybackFailureObserversAddsTokens() {
        let (nav, _) = makeNavigator()
        nav.registerPlaybackFailureObservers()
        XCTAssertEqual(nav.playbackFailureObservers.count, 2,
            "both failed-to-play and new-error-log observers must be registered")
        nav.removePlaybackFailureObservers()
    }

    func testDisposeRemovesPlaybackFailureObservers() {
        let (nav, _) = makeNavigator()
        nav.registerPlaybackFailureObservers()
        nav.dispose()
        XCTAssertTrue(nav.playbackFailureObservers.isEmpty,
            "dispose() must remove all playback-failure observers (leak-free)")
    }

    func testFailedToPlayNotificationRoutesToListener() {
        let (nav, mock) = makeNavigator()
        let routed = expectation(description: "listener received the playback failure")
        mock.onError = { _, _ in routed.fulfill() }
        nav.registerPlaybackFailureObservers()

        let underlying = NSError(domain: "avf", code: 7)
        NotificationCenter.default.post(
            name: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            userInfo: [AVPlayerItemFailedToPlayToEndTimeErrorKey: underlying]
        )

        wait(for: [routed], timeout: asyncTimeout)
        XCTAssertEqual(mock.errors.count, 1,
            "a failed-to-play-to-end notification must forward an error to the listener")
        XCTAssertEqual((mock.errors.first?.error as NSError?)?.code, 7)
        nav.removePlaybackFailureObservers()
    }

    /// Inverted expectation waited to the full timeout: a leaked observer fails
    /// the case however late the main-actor hop lands.
    func testRemovedObserverDoesNotRouteAfterDispose() {
        let (nav, mock) = makeNavigator()
        let routed = expectation(description: "listener must not hear from a removed observer")
        routed.isInverted = true
        mock.onError = { _, _ in routed.fulfill() }
        nav.registerPlaybackFailureObservers()
        nav.dispose()

        NotificationCenter.default.post(
            name: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            userInfo: [AVPlayerItemFailedToPlayToEndTimeErrorKey: NSError(domain: "avf", code: 1)]
        )

        wait(for: [routed], timeout: 0.5)  // inverted: the timeout is the assertion window, not a deadline
        XCTAssertEqual(mock.errors.count, 0,
            "after dispose(), a posted notification must not reach the listener")
    }
}
