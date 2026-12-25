import CarPlay
import XCTest

@testable import flureadium

/// CarPlay parity with Android Auto: picking a playable row starts it and shows
/// Now Playing (Android Auto opens its playback view on a pick by itself), and
/// the empty root is titled with the app's name, so the status copy shows once.
@available(iOS 14.0, *)
final class CarTemplateRendererPickTests: XCTestCase {

  private func renderer(
    bridge: StubCarPlayContentBridge,
    setRoot: @escaping (CPTemplate) -> Void = { _ in },
    push: @escaping (CPTemplate) -> Void = { _ in },
    showNowPlaying: @escaping () -> Void = {}
  ) -> CarTemplateRenderer {
    CarTemplateRenderer(
      bridge: bridge, fallbackStrings: carStrings(), setRoot: setRoot, push: push,
      showNowPlaying: showNowPlaying, rootTitle: "Fablum")
  }

  private func firstRow(of root: CPTemplate?) -> CPListItem? {
    let list = (root as? CPTabBarTemplate)?.templates.first as? CPListTemplate
    return list?.sections.first?.items.first as? CPListItem
  }

  func testPickingAPlayableRowStartsItAndShowsNowPlayingOnce() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = carStrings()
    bridge.tabs = [CarTab(id: "library", title: "Library")]
    bridge.childrenByNode["library"] = [
      CarBrowseNode(id: "book:7", title: "Book 7", kind: .audiobook, isPlayable: true)
    ]
    var root: CPTemplate?
    var shown = 0
    let renderer = renderer(bridge: bridge, setRoot: { root = $0 }, showNowPlaying: { shown += 1 })

    renderer.presentRoot()
    let item = firstRow(of: root)
    item?.handler?(item!, {})

    XCTAssertEqual(bridge.selected, ["book:7"])
    XCTAssertEqual(shown, 1)
  }

  func testPickingAContainerRowPushesItsChildrenWithoutNowPlaying() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = carStrings()
    bridge.tabs = [CarTab(id: "library", title: "Library")]
    bridge.childrenByNode["library"] = [
      CarBrowseNode(id: "genre:sci-fi", title: "Sci-Fi", kind: .container)
    ]
    var root: CPTemplate?
    var pushed: CPTemplate?
    var shown = 0
    let renderer = renderer(
      bridge: bridge, setRoot: { root = $0 }, push: { pushed = $0 }, showNowPlaying: { shown += 1 })

    renderer.presentRoot()
    let item = firstRow(of: root)
    item?.handler?(item!, {})

    XCTAssertTrue(pushed is CPListTemplate)
    XCTAssertEqual(shown, 0)
    XCTAssertTrue(bridge.selected.isEmpty)
  }

  func testEmptyRootIsTitledWithTheAppNameAndShowsTheStatusOnce() {
    let bridge = StubCarPlayContentBridge()
    bridge.tabs = []
    bridge.stubStrings = carStrings(title: "Nothing to play yet", subtitle: "Add books")
    var roots: [CPTemplate] = []
    let renderer = renderer(bridge: bridge, setRoot: { roots.append($0) })

    renderer.presentRoot()

    // The synchronous fallback root and the live one both carry the app name;
    // the live one shows the live status copy once, in its empty view.
    XCTAssertEqual(roots.count, 2)
    XCTAssertEqual(roots.map { ($0 as? CPListTemplate)?.title }, ["Fablum", "Fablum"])
    let live = roots.last as? CPListTemplate
    XCTAssertEqual(live?.emptyViewTitleVariants, ["Nothing to play yet"])
    XCTAssertEqual(live?.emptyViewSubtitleVariants, ["Add books"])
  }
}
