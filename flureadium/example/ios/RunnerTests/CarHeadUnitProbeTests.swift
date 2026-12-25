import CarPlay
import Flutter
import MediaPlayer
import XCTest

@testable import flureadium

/// Forwards to a stub but holds each `children` reply until `release()`, so a
/// test can see the probe wait for a list still loading.
@available(iOS 14.0, *)
private final class HeldChildrenBridge: CarPlayContentBridging {
  let inner: StubCarPlayContentBridge
  /// When set, `strings` never replies, like a channel whose engine never ran.
  var holdStrings = false
  /// When set, `rootTabs` never replies, so the first live root never lands.
  var holdRootTabs = false
  private var held: [() -> Void] = []

  init(_ inner: StubCarPlayContentBridge) { self.inner = inner }

  func release() {
    let pending = held
    held = []
    pending.forEach { $0() }
  }

  func children(of nodeId: String, _ completion: @escaping ([CarBrowseNode]) -> Void) {
    held.append { self.inner.children(of: nodeId, completion) }
  }

  func rootTabs(_ completion: @escaping ([CarTab]) -> Void) {
    if !holdRootTabs { inner.rootTabs(completion) }
  }
  func search(_ query: String, _ completion: @escaping ([CarBrowseNode]) -> Void) {
    inner.search(query, completion)
  }
  func strings(_ completion: @escaping (CarContentStrings?) -> Void) {
    if !holdStrings { inner.strings(completion) }
  }
  func select(nodeId: String) { inner.select(nodeId: nodeId) }
  func addBookmark() {}
  func cycleSpeed() {}
  func nowPlayingChapters(_ completion: @escaping ([CarBrowseNode]) -> Void) { completion([]) }
}

@available(iOS 14.0, *)
final class CarHeadUnitProbeTests: XCTestCase {
  private var savedMessenger: (() -> FlutterBinaryMessenger)?
  private var savedNowPlaying: [String: Any]?
  private var stub: StubCarPlayContentBridge!

  private let dune = CarBrowseNode(
    id: "book:dune", title: "Dune", subtitle: "Frank Herbert", kind: .audiobook, isPlayable: true)
  private let sciFi = CarBrowseNode(id: "genre:sci-fi", title: "Science Fiction", kind: .container)

  override func setUp() {
    super.setUp()
    savedMessenger = CarPlaySession.engineMessenger
    savedNowPlaying = MPNowPlayingInfoCenter.default().nowPlayingInfo
    CarPlaySession.engineMessenger = { ReplyingMessenger() }
    stub = StubCarPlayContentBridge()
    stub.stubStrings = carStrings()
    stub.tabs = [CarTab(id: "library", title: "Library")]
    stub.childrenByNode = [
      "library": [sciFi, dune],
      "genre:sci-fi": [CarBrowseNode(id: "book:hail-mary", title: "Project Hail Mary", kind: .audiobook, isPlayable: true)],
    ]
  }

  override func tearDown() {
    CarPlaySession.engineMessenger = savedMessenger
    MPNowPlayingInfoCenter.default().nowPlayingInfo = savedNowPlaying
    MPNowPlayingInfoCenter.default().playbackState = .unknown
    super.tearDown()
  }

  private func probe(_ bridge: CarPlayContentBridging? = nil, connectTimeout: TimeInterval = 10) -> CarHeadUnitProbe {
    let content = bridge ?? stub!
    return CarHeadUnitProbe(makeContent: { _ in content }, connectTimeout: connectTimeout)
  }

  /// Calls [method] and waits for the probe's reply.
  private func reply(_ probe: CarHeadUnitProbe, _ method: String, _ args: [String: Any]? = nil) -> Any? {
    let done = expectation(description: method)
    var value: Any?
    probe.handle(FlutterMethodCall(methodName: method, arguments: args)) {
      value = $0
      done.fulfill()
    }
    wait(for: [done], timeout: asyncTimeout)
    return value
  }

  private func errorCode(_ value: Any?) -> String? { (value as? FlutterError)?.code }

  private func rows(_ value: Any?) -> [[String: Any]] { value as? [[String: Any]] ?? [] }

  private func connected(_ bridge: CarPlayContentBridging? = nil) -> CarHeadUnitProbe {
    let probe = probe(bridge)
    XCTAssertNil(reply(probe, "connect"))
    return probe
  }

  func testCallsBeforeConnectAnswerNotConnected() {
    XCTAssertEqual(errorCode(reply(probe(), "screen")), "not-connected")
  }

  func testUnknownMethodIsNotImplemented() {
    XCTAssertTrue(reply(probe(), "nope") as AnyObject === FlutterMethodNotImplemented)
  }

  func testConnectFailsWithoutEngineMessenger() {
    CarPlaySession.engineMessenger = nil
    XCTAssertEqual(errorCode(reply(probe(), "connect")), "connect-failed")
  }

  func testConnectWaitsForTheCarEngineStrings() {
    stub.stubStrings = nil
    let probe = probe()
    let done = expectation(description: "connect")
    var value: Any? = "unset"
    probe.handle(FlutterMethodCall(methodName: "connect", arguments: nil)) {
      value = $0
      done.fulfill()
    }
    stub.stubStrings = carStrings()
    wait(for: [done], timeout: asyncTimeout)
    XCTAssertNil(value)
  }

  func testConnectFailsWhenTheCarEngineNeverAnswersStrings() {
    stub.stubStrings = nil
    XCTAssertEqual(errorCode(reply(probe(connectTimeout: 0.3), "connect")), "connect-failed")
  }

  /// A car engine that never started never answers at all, not even with nil.
  func testConnectFailsWhenTheCarEngineNeverReplies() {
    let silent = HeldChildrenBridge(stub)
    silent.holdStrings = true
    XCTAssertEqual(errorCode(reply(probe(silent, connectTimeout: 0.3), "connect")), "connect-failed")
  }

  /// A connect that gives up must not leave a session answering `screen`.
  func testAConnectThatTimesOutLeavesNoSession() {
    let held = HeldChildrenBridge(stub)
    held.holdRootTabs = true
    let probe = probe(held, connectTimeout: 0.3)
    XCTAssertEqual(errorCode(reply(probe, "connect")), "connect-failed")
    XCTAssertEqual(errorCode(reply(probe, "screen")), "not-connected")
  }

  /// A slow connect that a later one replaced stands down instead of
  /// installing its own session over the newer one.
  func testASecondConnectReplacesASlowFirstOne() {
    stub.stubStrings = nil
    let probe = probe()
    let first = expectation(description: "first connect")
    let second = expectation(description: "second connect")
    var firstValue: Any?
    var secondValue: Any? = "unset"
    probe.handle(FlutterMethodCall(methodName: "connect", arguments: nil)) {
      firstValue = $0
      first.fulfill()
    }
    probe.handle(FlutterMethodCall(methodName: "connect", arguments: nil)) {
      secondValue = $0
      second.fulfill()
    }
    stub.stubStrings = carStrings()
    wait(for: [first, second], timeout: asyncTimeout)
    XCTAssertEqual(errorCode(firstValue), "connect-failed")
    XCTAssertNil(secondValue)
    XCTAssertEqual((reply(probe, "screen") as? [String: Any])?["tabs"] as? [String], ["Library"])
  }

  func testConnectOverTheChannelBridgeShowsTheLiveTabs() {
    let messenger = ReplyingMessenger()
    messenger.reply = { call in
      switch call.method {
      case "strings":
        return [
          "emptyRootTitle": "Nothing", "emptyRootSubtitle": "Add books",
          "voiceUnavailable": "Voice", "offline": "Offline",
        ]
      case "rootTabs": return [["id": "library", "title": "Library"]]
      default: return [Any]()
      }
    }
    CarPlaySession.engineMessenger = { messenger }
    let probe = CarHeadUnitProbe()
    XCTAssertNil(reply(probe, "connect"))
    XCTAssertEqual((reply(probe, "screen") as? [String: Any])?["tabs"] as? [String], ["Library"])
  }

  func testEmptyRootScreenShowsAppNameAndSubtitle() {
    stub.tabs = []
    stub.stubStrings = carStrings(title: "Nothing to play yet", subtitle: "Add books")
    let screen = reply(connected(), "screen") as? [String: Any]
    XCTAssertEqual(screen?["title"] as? String, CarTemplateRenderer.appDisplayName)
    XCTAssertNotEqual(screen?["title"] as? String, "Nothing to play yet")
    XCTAssertEqual(screen?["message"] as? String, "Add books")
    XCTAssertEqual(screen?["tabs"] as? [String], [])
  }

  func testTabBarScreenListsTabTitlesInOrder() {
    stub.tabs = [
      CarTab(id: "continue", title: "Continue"), CarTab(id: "library", title: "Library"),
      CarTab(id: "search", title: "Search"),
    ]
    let screen = reply(connected(), "screen") as? [String: Any]
    XCTAssertEqual(screen?["tabs"] as? [String], ["Continue", "Library", "Search"])
    XCTAssertTrue(screen?["title"] is NSNull)
    XCTAssertTrue(screen?["message"] is NSNull)
  }

  func testItemsOfATabMapRowsWithPlayable() {
    let rows = rows(reply(connected(), "items", ["id": "library"]))
    XCTAssertEqual(rows.map { $0["id"] as? String }, ["genre:sci-fi", "book:dune"])
    XCTAssertEqual(rows.map { $0["playable"] as? Bool }, [false, true])
    XCTAssertTrue(rows[0]["subtitle"] is NSNull)
    XCTAssertEqual(rows[1]["subtitle"] as? String, "Frank Herbert")
  }

  func testItemsWaitsForChildrenInFlight() {
    let held = HeldChildrenBridge(stub)
    let probe = probe(held)
    let connect = expectation(description: "connect")
    probe.handle(FlutterMethodCall(methodName: "connect", arguments: nil)) { _ in connect.fulfill() }
    wait(for: [connect], timeout: asyncTimeout)

    let done = expectation(description: "items")
    var value: Any?
    probe.handle(FlutterMethodCall(methodName: "items", arguments: ["id": "library"])) {
      value = $0
      done.fulfill()
    }
    XCTAssertNil(value)
    held.release()
    wait(for: [done], timeout: asyncTimeout)
    XCTAssertEqual(rows(value).map { $0["id"] as? String }, ["genre:sci-fi", "book:dune"])
  }

  func testItemsOfAContainerOpensItsListOnce() {
    let probe = connected()
    _ = reply(probe, "items", ["id": "library"])
    let first = rows(reply(probe, "items", ["id": "genre:sci-fi"]))
    let second = rows(reply(probe, "items", ["id": "genre:sci-fi"]))
    XCTAssertEqual(first.map { $0["id"] as? String }, ["book:hail-mary"])
    XCTAssertEqual(second.map { $0["id"] as? String }, ["book:hail-mary"])
    XCTAssertEqual(stub.requestedChildren.filter { $0 == "genre:sci-fi" }.count, 1)
  }

  func testItemsOfAPlayableRowIsEmptyAndPlaysNothing() {
    let probe = connected()
    _ = reply(probe, "items", ["id": "library"])
    XCTAssertEqual(rows(reply(probe, "items", ["id": "book:dune"])).count, 0)
    XCTAssertEqual(stub.selected, [])
  }

  func testSearchTabListsTheAssistantCellFirst() throws {
    guard #available(iOS 15.0, *) else { throw XCTSkip("The assistant cell needs iOS 15") }
    stub.tabs = [CarTab(id: "search", title: "Search")]
    stub.childrenByNode["search"] = [CarBrowseNode(id: "siri", title: "Search with Siri", kind: .siri)]
    let rows = rows(reply(connected(), "items", ["id": "search"]))
    XCTAssertEqual(rows.count, 1)
    XCTAssertEqual(rows.first?["id"] as? String, "siri")
    XCTAssertEqual(rows.first?["title"] as? String, "Search with Siri")
    XCTAssertTrue(rows.first?["subtitle"] is NSNull)
    XCTAssertEqual(rows.first?["playable"] as? Bool, false)
  }

  func testSearchMapsResultsThroughTheSearchTemplate() {
    stub.searchResults = [dune]
    let rows = rows(reply(connected(), "search", ["query": "dune"]))
    XCTAssertEqual(rows.map { $0["id"] as? String }, ["book:dune"])
    XCTAssertEqual(rows.first?["playable"] as? Bool, true)
    XCTAssertEqual(stub.searched, ["dune"])
  }

  func testPlayTapsTheRowAndShowsNowPlaying() {
    let probe = connected()
    _ = reply(probe, "items", ["id": "library"])
    XCTAssertNil(reply(probe, "play", ["id": "book:dune"]))
    XCTAssertEqual(stub.selected, ["book:dune"])
    XCTAssertEqual((reply(probe, "playback") as? [String: Any])?["nowPlayingShown"] as? Bool, true)
  }

  func testPlayOfAnIdNotOnScreenIsNotFound() {
    XCTAssertEqual(errorCode(reply(connected(), "play", ["id": "book:none"])), "not-found")
  }

  func testPlaybackReadsTheNowPlayingInfoCenter() {
    MPNowPlayingInfoCenter.default().nowPlayingInfo = [
      MPMediaItemPropertyTitle: "Dune",
      MPNowPlayingInfoPropertyPlaybackRate: 1.0,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: 12.5,
    ]
    MPNowPlayingInfoCenter.default().playbackState = .playing
    let playback = reply(connected(), "playback") as? [String: Any]
    XCTAssertEqual(playback?["playing"] as? Bool, true)
    XCTAssertEqual(playback?["positionMs"] as? Int, 12500)
    XCTAssertEqual(playback?["title"] as? String, "Dune")
    XCTAssertEqual(playback?["nowPlayingShown"] as? Bool, false)
  }

  /// CarPlay draws play/pause from `playbackState`, not the info's rate: a
  /// rate of 1.0 with no published state shows a paused player
  /// (fablum-oylc.32).
  func testPlayingFollowsPlaybackStateNotTheRate() {
    MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPNowPlayingInfoPropertyPlaybackRate: 1.0]
    let probe = connected()
    for state in [MPNowPlayingPlaybackState.unknown, .paused, .stopped] {
      MPNowPlayingInfoCenter.default().playbackState = state
      XCTAssertEqual((reply(probe, "playback") as? [String: Any])?["playing"] as? Bool, false)
    }
  }

  func testDisconnectIsIdempotentAndEndsTheConnection() {
    let probe = probe()
    XCTAssertNil(reply(probe, "disconnect"))
    XCTAssertNil(reply(probe, "connect"))
    XCTAssertNil(reply(probe, "disconnect"))
    XCTAssertEqual(errorCode(reply(probe, "screen")), "not-connected")
  }
}
