import CarPlay
import Flutter
import XCTest

@testable import flureadium

@available(iOS 14.0, *)
final class CarPlaySessionTests: XCTestCase {
  private var savedMessenger: (() -> FlutterBinaryMessenger)?

  override func setUp() {
    super.setUp()
    savedMessenger = CarPlaySession.engineMessenger
  }

  override func tearDown() {
    CarPlaySession.engineMessenger = savedMessenger
    super.tearDown()
  }

  private func session(
    on recorder: RecordingInterfaceController,
    bridge: @escaping (FlutterBinaryMessenger) -> CarPlayContentBridging
  ) -> CarPlaySession {
    CarPlaySession(makeBridge: bridge) {
      recorder.renderer(bridge: $0, fallbackStrings: carStrings(), isKeyboardAvailable: { false })
    }
  }

  private func tabTitles(_ template: CPTemplate?) -> [String]? {
    (template as? CPTabBarTemplate)?.templates.map { $0.tabTitle ?? "" }
  }

  func testConnectPresentsTheFallbackThenTheLiveTabs() {
    CarPlaySession.engineMessenger = { ReplyingMessenger() }
    let stub = StubCarPlayContentBridge()
    stub.tabs = [CarTab(id: "continue", title: "Continue"), CarTab(id: "library", title: "Library")]
    stub.stubStrings = carStrings()
    let recorder = RecordingInterfaceController()
    let session = session(on: recorder) { _ in stub }

    session.connect()

    XCTAssertEqual(recorder.rootChanges, 2)
    XCTAssertEqual(tabTitles(recorder.root), ["Continue", "Library"])
    XCTAssertNotNil(session.renderer)
  }

  func testConnectBuildsTheChannelBridgeOnTheEngineMessenger() {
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
    let recorder = RecordingInterfaceController()
    let session = CarPlaySession {
      recorder.renderer(bridge: $0, fallbackStrings: carStrings(), isKeyboardAvailable: { false })
    }

    session.connect()

    let methods = messenger.calls.map { $0.method }
    XCTAssertTrue(methods.contains("strings"))
    XCTAssertTrue(methods.contains("rootTabs"))
    XCTAssertEqual(tabTitles(recorder.root), ["Library"])
  }

  func testMissingEngineMessengerShowsTheFallbackStatusRoot() {
    CarPlaySession.engineMessenger = nil
    var bridgeBuilt = false
    let recorder = RecordingInterfaceController()
    let session = session(on: recorder) { _ in
      bridgeBuilt = true
      return StubCarPlayContentBridge()
    }

    session.connect()

    XCTAssertFalse(bridgeBuilt)
    let root = recorder.root as? CPListTemplate
    XCTAssertEqual(root?.title, CarTemplateRenderer.appDisplayName)
    XCTAssertEqual(root?.emptyViewTitleVariants, [carStrings().emptyRootTitle])
    XCTAssertEqual(root?.emptyViewSubtitleVariants, [carStrings().emptyRootSubtitle])
  }

  @MainActor
  func testRefreshNotificationRebuildsTheRoot() async {
    CarPlaySession.engineMessenger = { ReplyingMessenger() }
    let stub = StubCarPlayContentBridge()
    stub.stubStrings = carStrings()
    let recorder = RecordingInterfaceController()
    let session = session(on: recorder) { _ in stub }
    session.connect()
    XCTAssertTrue(recorder.root is CPListTemplate)

    stub.tabs = [CarTab(id: "library", title: "Library")]
    NotificationCenter.default.post(name: .flureadiumCarContentShouldRefresh, object: nil)

    let deadline = Date().addingTimeInterval(asyncTimeout)
    while !(recorder.root is CPTabBarTemplate), Date() < deadline {
      try? await Task.sleep(nanoseconds: 10_000_000)
    }
    XCTAssertEqual(tabTitles(recorder.root), ["Library"])
    session.disconnect()
  }

  @MainActor
  func testDisconnectStopsRefreshing() async {
    CarPlaySession.engineMessenger = { ReplyingMessenger() }
    let stubA = StubCarPlayContentBridge()
    stubA.stubStrings = carStrings()
    let recorderA = RecordingInterfaceController()
    let sessionA = session(on: recorderA) { _ in stubA }
    sessionA.connect()
    sessionA.disconnect()
    XCTAssertNil(sessionA.renderer)

    let stubB = StubCarPlayContentBridge()
    stubB.stubStrings = carStrings()
    let recorderB = RecordingInterfaceController()
    let sessionB = session(on: recorderB) { _ in stubB }
    sessionB.connect()

    stubA.tabs = [CarTab(id: "library", title: "Library")]
    stubB.tabs = [CarTab(id: "library", title: "Library")]
    NotificationCenter.default.post(name: .flureadiumCarContentShouldRefresh, object: nil)

    let deadline = Date().addingTimeInterval(asyncTimeout)
    while !(recorderB.root is CPTabBarTemplate), Date() < deadline {
      try? await Task.sleep(nanoseconds: 10_000_000)
    }
    XCTAssertTrue(recorderB.root is CPTabBarTemplate)
    XCTAssertEqual(recorderA.rootChanges, 2)
    sessionB.disconnect()
  }
}
