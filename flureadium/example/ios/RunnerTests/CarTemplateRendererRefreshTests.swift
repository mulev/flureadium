import CarPlay
import Flutter
import XCTest

@testable import flureadium

/// Pins `CarTemplateRenderer.refresh()`: an in-place repaint while the root tab
/// ids are unchanged, and a rebuilt root when they change — including the live
/// switch between the empty root and the tab bar.
@available(iOS 14.0, *)
final class CarTemplateRendererRefreshTests: XCTestCase {

  private func strings(
    title: String = "Nothing to play yet",
    subtitle: String = "Add books to see them here"
  ) -> CarContentStrings {
    CarContentStrings(
      emptyRootTitle: title,
      emptyRootSubtitle: subtitle,
      voiceUnavailable: "Voice not installed",
      offline: "Needs a connection")
  }

  private func makeRenderer(
    bridge: CarPlayContentBridging,
    fallback: CarContentStrings,
    setRoot: @escaping (CPTemplate) -> Void = { _ in }
  ) -> CarTemplateRenderer {
    CarTemplateRenderer(
      bridge: bridge, fallbackStrings: fallback, setRoot: setRoot, push: { _ in })
  }

  func testRefreshRefetchesRetainedTabTemplateFromNewChildren() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = strings()
    bridge.tabs = [CarTab(id: "library", title: "Library")]
    bridge.childrenByNode["library"] = [
      CarBrowseNode(id: "b1", title: "Book 1", kind: .audiobook, isPlayable: true)
    ]
    var root: CPTemplate?
    var rootCount = 0
    let renderer = makeRenderer(
      bridge: bridge, fallback: strings(), setRoot: { root = $0; rootCount += 1 })

    renderer.presentRoot()
    let libraryTab = (root as? CPTabBarTemplate)?.templates.first as? CPListTemplate
    XCTAssertEqual(libraryTab?.sections.first?.items.count, 1)

    // The library changes: a second book is added.
    bridge.childrenByNode["library"] = [
      CarBrowseNode(id: "b1", title: "Book 1", kind: .audiobook, isPlayable: true),
      CarBrowseNode(id: "b2", title: "Book 2", kind: .audiobook, isPlayable: true),
    ]
    renderer.refresh()

    XCTAssertEqual(
      libraryTab?.sections.first?.items.count, 2,
      "refresh repaints the retained tab template from the re-fetched children")
    XCTAssertEqual(
      (libraryTab?.sections.first?.items.last as? CPListItem)?.text, "Book 2")
    XCTAssertEqual(rootCount, 2, "same tab ids → repaint in place, no new root")
  }

  func testRefreshBeforePresentRootIsANoOp() {
    let bridge = StubCarPlayContentBridge()
    bridge.tabs = [CarTab(id: "library", title: "Library")]
    bridge.childrenByNode["library"] = [
      CarBrowseNode(id: "b1", title: "Book 1", kind: .audiobook, isPlayable: true)
    ]
    let renderer = makeRenderer(bridge: bridge, fallback: strings())

    // No presentRoot(): nothing is retained, so refresh fetches nothing and does not crash.
    renderer.refresh()

    XCTAssertTrue(
      bridge.requestedChildren.isEmpty,
      "refresh is a no-op before the root tab templates are built")
  }

  func testRefreshClearsStaleSiriAssistantCellWhenSiriNodeGone() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = strings()
    bridge.tabs = [CarTab(id: "search", title: "Search")]
    bridge.childrenByNode["search"] = [
      CarBrowseNode(id: "siri", title: "Ask Siri", kind: .siri)
    ]
    var root: CPTemplate?
    let renderer = makeRenderer(bridge: bridge, fallback: strings(), setRoot: { root = $0 })

    renderer.presentRoot()
    let searchTab = (root as? CPTabBarTemplate)?.templates.first as? CPListTemplate
    if #available(iOS 15.0, *) {
      XCTAssertNotNil(searchTab?.assistantCellConfiguration)
    }

    // The provider stops offering the Siri cell on the next fetch.
    bridge.childrenByNode["search"] = []
    renderer.refresh()

    if #available(iOS 15.0, *) {
      XCTAssertNil(
        searchTab?.assistantCellConfiguration,
        "refresh clears the assistant cell when the refreshed children drop the siri node")
    }
  }

  func testRefreshSwitchesEmptyRootToTabBarWhenTabsArrive() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = strings()
    bridge.tabs = []
    var roots: [CPTemplate] = []
    let renderer = makeRenderer(bridge: bridge, fallback: strings(), setRoot: { roots.append($0) })

    renderer.presentRoot()
    XCTAssertTrue(roots.last is CPListTemplate, "no tabs → status-only empty root")

    // The first books arrive: the host now reports two tabs.
    bridge.tabs = [
      CarTab(id: "continue", title: "Continue"),
      CarTab(id: "library", title: "Library"),
    ]
    renderer.refresh()

    XCTAssertEqual(roots.count, 3, "refresh sets exactly one new root")
    XCTAssertEqual(
      (roots.last as? CPTabBarTemplate)?.templates.compactMap { ($0 as? CPListTemplate)?.tabTitle },
      ["Continue", "Library"])
    XCTAssertEqual(bridge.requestedChildren, ["continue", "library"])
  }

  func testRefreshSwitchesTabBarToEmptyRootWhenLibraryEmpties() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = strings()
    bridge.tabs = [CarTab(id: "library", title: "Library")]
    var roots: [CPTemplate] = []
    let renderer = makeRenderer(bridge: bridge, fallback: strings(), setRoot: { roots.append($0) })

    renderer.presentRoot()
    XCTAssertTrue(roots.last is CPTabBarTemplate)

    bridge.tabs = []
    bridge.stubStrings = strings(title: "Live empty", subtitle: "Live subtitle")
    renderer.refresh()

    let list = roots.last as? CPListTemplate
    XCTAssertEqual(roots.count, 3)
    XCTAssertTrue(list?.sections.isEmpty ?? false)
    XCTAssertEqual(list?.emptyViewTitleVariants, ["Live empty"])
    XCTAssertEqual(list?.emptyViewSubtitleVariants, ["Live subtitle"])

    renderer.refresh()  // still empty
    XCTAssertEqual(roots.count, 3, "an unchanged empty root is not set again")
  }

  func testRefreshRebuildsRootWhenTabIdsChange() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = strings()
    bridge.tabs = [
      CarTab(id: "library", title: "Library"),
      CarTab(id: "search", title: "Search"),
    ]
    var roots: [CPTemplate] = []
    let renderer = makeRenderer(bridge: bridge, fallback: strings(), setRoot: { roots.append($0) })

    renderer.presentRoot()
    bridge.tabs = [CarTab(id: "library", title: "Library")]  // Search tab removed
    renderer.refresh()

    XCTAssertEqual(roots.count, 3)
    XCTAssertEqual(
      (roots.last as? CPTabBarTemplate)?.templates.compactMap { ($0 as? CPListTemplate)?.tabTitle },
      ["Library"])
  }

  func testRefreshRebuildUsesFallbackStringsWhenProviderHasNone() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = strings()
    bridge.tabs = [CarTab(id: "library", title: "Library")]
    var roots: [CPTemplate] = []
    let renderer = makeRenderer(
      bridge: bridge,
      fallback: strings(title: "Fallback empty", subtitle: "Fallback subtitle"),
      setRoot: { roots.append($0) })

    renderer.presentRoot()
    bridge.tabs = []
    bridge.stubStrings = nil  // provider unregistered
    renderer.refresh()

    let list = roots.last as? CPListTemplate
    XCTAssertEqual(list?.emptyViewTitleVariants, ["Fallback empty"])
    XCTAssertEqual(list?.emptyViewSubtitleVariants, ["Fallback subtitle"])
  }

  func testRefreshThroughChannelBridgeSwitchesEmptyRootToTabBar() {
    let messenger = ReplyingMessenger()
    var tabs: [[String: Any]] = []
    messenger.reply = { call in
      switch call.method {
      case "strings":
        return [
          "emptyRootTitle": "Nothing to play yet", "emptyRootSubtitle": "Add books to see them here",
          "voiceUnavailable": "Voice not installed", "offline": "Needs a connection",
        ]
      case "rootTabs": return tabs
      case "children": return [Any]()
      default: return nil
      }
    }
    let presented = expectation(description: "empty root from the channel")
    let switched = expectation(description: "tab bar after refresh")
    var roots: [CPTemplate] = []
    let renderer = makeRenderer(
      bridge: CarPlayContentBridge(binaryMessenger: messenger),
      fallback: strings(title: "Fallback empty"),
      setRoot: { root in
        roots.append(root)
        if roots.count == 2 { presented.fulfill() }
        if roots.count == 3 { switched.fulfill() }
      })

    renderer.presentRoot()
    wait(for: [presented], timeout: asyncTimeout)
    XCTAssertEqual(
      (roots.last as? CPListTemplate)?.emptyViewTitleVariants, ["Nothing to play yet"])

    tabs = [["id": "library", "title": "Library"], ["id": "search", "title": "Search"]]
    renderer.refresh()
    wait(for: [switched], timeout: asyncTimeout)

    XCTAssertEqual((roots.last as? CPTabBarTemplate)?.templates.count, 2)
    XCTAssertEqual(messenger.calls.filter { $0.method == "rootTabs" }.count, 2)
  }
}
