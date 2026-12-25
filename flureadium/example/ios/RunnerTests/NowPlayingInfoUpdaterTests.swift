import XCTest
import ReadiumShared
import ReadiumNavigator
import MediaPlayer
@testable import flureadium

final class NowPlayingInfoUpdaterTests: XCTestCase {

    // MARK: - Helpers

    private func makePublication(
        title: String = "Test Book",
        authors: [String] = ["Author One"],
        chapters: [(href: String, title: String?)] = [
            ("ch1.xhtml", "First Chapter"),
            ("ch2.xhtml", "Second Chapter"),
            ("ch3.xhtml", nil),
        ]
    ) -> Publication {
        let readingOrder = chapters.map { ch in
            Link(href: ch.href, mediaType: .xhtml, title: ch.title)
        }
        let contributors = authors.map { Contributor(name: $0) }
        return Publication(manifest: Manifest(
            metadata: Metadata(
                title: title,
                authors: contributors
            ),
            readingOrder: readingOrder
        ))
    }

    override func setUp() {
        super.setUp()
        // NowPlayingInfo.shared is a process-wide singleton, and each updater's
        // init starts an async cover Task whose sink later writes media?.artwork.
        // Clearing on entry isolates every method from a previous method's
        // in-flight async writes to the shared state.
        NowPlayingInfo.shared.clear()
        MPNowPlayingInfoCenter.default().playbackState = .unknown
    }

    override func tearDown() {
        NowPlayingInfo.shared.clear()
        super.tearDown()
    }

    // MARK: - setupNowPlayingInfo

    func testSetupNowPlayingInfoSetsTitle() {
        let pub = makePublication(title: "My Book")
        let updater = NowPlayingInfoUpdater(withPublication: pub)
        updater.setupNowPlayingInfo()
        XCTAssertEqual(NowPlayingInfo.shared.media?.title, "My Book")
    }

    func testSetupNowPlayingInfoSetsArtist() {
        let pub = makePublication(authors: ["Alice", "Bob"])
        let updater = NowPlayingInfoUpdater(withPublication: pub)
        updater.setupNowPlayingInfo()
        XCTAssertEqual(NowPlayingInfo.shared.media?.artist, "Alice, Bob")
    }

    func testSetupNowPlayingInfoSetsChapterCount() {
        let pub = makePublication(chapters: [("a", "A"), ("b", "B")])
        let updater = NowPlayingInfoUpdater(withPublication: pub)
        updater.setupNowPlayingInfo()
        XCTAssertEqual(NowPlayingInfo.shared.media?.chapterCount, 2)
    }

    // MARK: - updateChapterNo: standard

    func testStandardInfoTypeUsesBookTitleAndAuthors() {
        let pub = makePublication(title: "Book", authors: ["Alice", "Bob"])
        let updater = NowPlayingInfoUpdater(withPublication: pub, infoType: .standard)
        updater.setupNowPlayingInfo()
        updater.updateChapterNo(0)
        XCTAssertEqual(NowPlayingInfo.shared.media?.title, "Book")
        XCTAssertEqual(NowPlayingInfo.shared.media?.artist, "Alice, Bob")
    }

    // MARK: - updateChapterNo: standardWCh

    func testStandardWChAppendsChapterToTitle() {
        let pub = makePublication(title: "Book", chapters: [("a", "Ch 1"), ("b", "Ch 2")])
        let updater = NowPlayingInfoUpdater(withPublication: pub, infoType: .standardWCh)
        updater.setupNowPlayingInfo()
        updater.updateChapterNo(0)
        XCTAssertEqual(NowPlayingInfo.shared.media?.title, "Book - Ch 1")
    }

    func testStandardWChFallsBackToGeneratedChapterTitle() {
        let pub = makePublication(title: "Book", chapters: [("a", nil)])
        let updater = NowPlayingInfoUpdater(withPublication: pub, infoType: .standardWCh)
        updater.setupNowPlayingInfo()
        updater.updateChapterNo(0)
        let title = NowPlayingInfo.shared.media?.title ?? ""
        XCTAssertTrue(title.hasPrefix("Book - "), "Title should start with 'Book - ' followed by fallback chapter name")
    }

    // MARK: - updateChapterNo: chapterTitle

    func testChapterTitleSetsChapterAsTitle() {
        let pub = makePublication(title: "Book", authors: ["Alice"])
        let updater = NowPlayingInfoUpdater(withPublication: pub, infoType: .chapterTitle)
        updater.setupNowPlayingInfo()
        updater.updateChapterNo(0)
        XCTAssertEqual(NowPlayingInfo.shared.media?.title, "First Chapter")
        XCTAssertEqual(NowPlayingInfo.shared.media?.artist, "Book")
    }

    // MARK: - updateChapterNo: chapterTitleAuthor

    func testChapterTitleAuthorSetsChapterAsTitleWithBookAndAuthors() {
        let pub = makePublication(title: "Book", authors: ["Alice"])
        let updater = NowPlayingInfoUpdater(withPublication: pub, infoType: .chapterTitleAuthor)
        updater.setupNowPlayingInfo()
        updater.updateChapterNo(0)
        XCTAssertEqual(NowPlayingInfo.shared.media?.title, "First Chapter")
        XCTAssertEqual(NowPlayingInfo.shared.media?.artist, "Book - Alice")
    }

    // MARK: - updateChapterNo: titleChapter

    func testTitleChapterSetsChapterAsArtist() {
        let pub = makePublication(title: "Book")
        let updater = NowPlayingInfoUpdater(withPublication: pub, infoType: .titleChapter)
        updater.setupNowPlayingInfo()
        updater.updateChapterNo(0)
        XCTAssertEqual(NowPlayingInfo.shared.media?.title, "Book")
        XCTAssertEqual(NowPlayingInfo.shared.media?.artist, "First Chapter")
    }

    // MARK: - updateChapterNo: dedup

    func testUpdateChapterNoSkipsDuplicate() {
        let pub = makePublication()
        let updater = NowPlayingInfoUpdater(withPublication: pub, infoType: .chapterTitle)
        updater.setupNowPlayingInfo()
        updater.updateChapterNo(0)

        XCTAssertEqual(updater.lastReportedChapterNo, 0)
        XCTAssertNotNil(NowPlayingInfo.shared.media)

        // Mark the now-playing item, then repeat the same chapter. The dedup
        // guard (lastReportedChapterNo) must early-return, leaving the marker
        // intact. Snapshotting the media struct around the synchronous call
        // measures only what updateChapterNo did — no runloop spins between the
        // snapshots, so the async cover/throttle writes to the shared singleton
        // cannot land in the window.
        NowPlayingInfo.shared.media?.title = "sentinel-unchanged"
        let before = NowPlayingInfo.shared.media
        updater.updateChapterNo(0)
        let after = NowPlayingInfo.shared.media

        XCTAssertEqual(after, before)
        XCTAssertEqual(after?.title, "sentinel-unchanged")
    }

    func testUpdateChapterNoUpdatesOnDifferentChapter() {
        let pub = makePublication()
        let updater = NowPlayingInfoUpdater(withPublication: pub, infoType: .chapterTitle)
        updater.setupNowPlayingInfo()
        updater.updateChapterNo(0)
        XCTAssertEqual(NowPlayingInfo.shared.media?.title, "First Chapter")

        updater.updateChapterNo(1)
        XCTAssertEqual(NowPlayingInfo.shared.media?.title, "Second Chapter")
    }

    func testUpdateChapterNoSetsChapterNumber() {
        let pub = makePublication()
        let updater = NowPlayingInfoUpdater(withPublication: pub, infoType: .standard)
        updater.setupNowPlayingInfo()
        updater.updateChapterNo(2)
        XCTAssertEqual(NowPlayingInfo.shared.media?.chapterNumber, 2)
    }

    func testUpdateChapterNoNilResetsChapterNumber() {
        let pub = makePublication()
        let updater = NowPlayingInfoUpdater(withPublication: pub, infoType: .standard)
        updater.setupNowPlayingInfo()
        updater.updateChapterNo(0)
        XCTAssertEqual(NowPlayingInfo.shared.media?.chapterNumber, 0)
        updater.updateChapterNo(nil)
        XCTAssertNil(NowPlayingInfo.shared.media?.chapterNumber)
    }

    // MARK: - clearNowPlaying

    func testClearNowPlaying() {
        let pub = makePublication()
        let updater = NowPlayingInfoUpdater(withPublication: pub)
        updater.setupNowPlayingInfo()
        XCTAssertNotNil(NowPlayingInfo.shared.media)
        updater.clearNowPlaying()
        XCTAssertNil(NowPlayingInfo.shared.media)
    }

    // MARK: - playbackState (fablum-oylc.32)

    // CarPlay draws play/pause from MPNowPlayingInfoCenter.playbackState. Left
    // unset, MediaRemote infers it, and the simulator infers Paused forever.

    private var center: MPNowPlayingInfoCenter { .default() }

    private func owner() -> NowPlayingInfoUpdater {
        let updater = NowPlayingInfoUpdater(withPublication: makePublication())
        updater.setupNowPlayingInfo()
        return updater
    }

    func testEachStatePublishesItsPlaybackState() {
        let updater = owner()
        let table: [(TimebasedState, MPNowPlayingPlaybackState)] = [
            (.playing, .playing), (.paused, .paused), (.loading, .playing),
            (.ended, .stopped), (.failure, .stopped),
        ]
        for (state, expected) in table {
            updater.updatePlaybackState(state)
            XCTAssertEqual(center.playbackState, expected, "\(state)")
        }
    }

    func testPlaybackInfoPublishesItsState() {
        let updater = owner()
        updater.updatePlaybackFromInfo(
            MediaPlaybackInfo(resourceIndex: 0, state: .playing, time: 3, duration: 10),
            withSpeedSetting: 1.0
        )
        XCTAssertEqual(center.playbackState, .playing)
        updater.updatePlaybackFromInfo(
            MediaPlaybackInfo(resourceIndex: 0, state: .paused, time: 3, duration: 10),
            withSpeedSetting: 1.0
        )
        XCTAssertEqual(center.playbackState, .paused)
    }

    func testANonOwnerCannotChangeTheOwnersState() {
        let playing = owner()
        let stale = NowPlayingInfoUpdater(withPublication: makePublication())
        playing.updatePlaybackState(.playing)
        stale.updatePlaybackState(.paused)
        stale.clearNowPlaying()
        XCTAssertEqual(center.playbackState, .playing)
    }

    func testTheOwnersClearStops() {
        let updater = owner()
        updater.updatePlaybackState(.playing)
        updater.clearNowPlaying()
        XCTAssertEqual(center.playbackState, .stopped)
    }
}
