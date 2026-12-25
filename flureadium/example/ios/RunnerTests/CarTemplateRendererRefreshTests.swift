import CarPlay
import XCTest

@testable import flureadium

/// Pins `CarTemplateRenderer.refresh()`: an in-place repaint while the root tab
/// set and the car strings are unchanged, and a rebuilt root when either changes
/// — including the live switch between the empty root and the tab bar.
@available(iOS 14.0, *)
final class CarTemplateRendererRefreshTests: XCTestCase {

  func testRefreshRefetchesRetainedTabTemplateFromNewChildren() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = carStrings()
    bridge.tabs = [CarTab(id: "library", title: "Library")]
    bridge.childrenByNode["library"] = [
      CarBrowseNode(id: "b1", title: "Book 1", kind: .audiobook, isPlayable: true)
    ]
    var root: CPTemplate?
    var rootCount = 0
    let renderer = makeCarRenderer(
      bridge: bridge, fallback: carStrings(), setRoot: { root = $0; rootCount += 1 })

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
    let renderer = makeCarRenderer(bridge: bridge, fallback: carStrings())

    // No presentRoot(): nothing is retained, so refresh fetches nothing and does not crash.
    renderer.refresh()

    XCTAssertTrue(
      bridge.requestedChildren.isEmpty,
      "refresh is a no-op before the root tab templates are built")
  }

  func testRefreshClearsStaleSiriAssistantCellWhenSiriNodeGone() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = carStrings()
    bridge.tabs = [CarTab(id: "search", title: "Search")]
    bridge.childrenByNode["search"] = [
      CarBrowseNode(id: "siri", title: "Ask Siri", kind: .siri)
    ]
    var root: CPTemplate?
    let renderer = makeCarRenderer(bridge: bridge, fallback: carStrings(), setRoot: { root = $0 })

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
    bridge.stubStrings = carStrings()
    bridge.tabs = []
    var roots: [CPTemplate] = []
    let renderer = makeCarRenderer(
      bridge: bridge, fallback: carStrings(), setRoot: { roots.append($0) })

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
    bridge.stubStrings = carStrings()
    bridge.tabs = [CarTab(id: "library", title: "Library")]
    var roots: [CPTemplate] = []
    let renderer = makeCarRenderer(
      bridge: bridge, fallback: carStrings(), setRoot: { roots.append($0) })

    renderer.presentRoot()
    XCTAssertTrue(roots.last is CPTabBarTemplate)

    bridge.tabs = []
    bridge.stubStrings = carStrings(title: "Live empty", subtitle: "Live subtitle")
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
    bridge.stubStrings = nil  // provider registered no strings: both roots use the fallback
    bridge.tabs = [
      CarTab(id: "library", title: "Library"),
      CarTab(id: "search", title: "Search"),
    ]
    var roots: [CPTemplate] = []
    let renderer = makeCarRenderer(
      bridge: bridge,
      fallback: carStrings(title: "Fallback empty", subtitle: "Fallback subtitle"),
      setRoot: { roots.append($0) })

    renderer.presentRoot()
    bridge.tabs = [CarTab(id: "library", title: "Library")]  // Search tab removed
    renderer.refresh()

    let tab = (roots.last as? CPTabBarTemplate)?.templates.first as? CPListTemplate
    XCTAssertEqual(roots.count, 3)
    XCTAssertEqual(
      (roots.last as? CPTabBarTemplate)?.templates.compactMap { ($0 as? CPListTemplate)?.tabTitle },
      ["Library"])
    XCTAssertEqual(tab?.emptyViewTitleVariants, ["Fallback empty"])
    XCTAssertEqual(tab?.emptyViewSubtitleVariants, ["Fallback subtitle"])

    renderer.refresh()  // same tabs, still no provider strings
    XCTAssertEqual(roots.count, 3, "the fallback stands in for nil strings, so nothing changed")
  }

  func testRefreshRebuildsRootWhenTabTitleChanges() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = carStrings()
    bridge.tabs = [CarTab(id: "library", title: "Library")]
    var roots: [CPTemplate] = []
    let renderer = makeCarRenderer(
      bridge: bridge, fallback: carStrings(), setRoot: { roots.append($0) })

    renderer.presentRoot()
    // Same id, new title: the app locale changed.
    bridge.tabs = [CarTab(id: "library", title: "Bibliotek")]
    renderer.refresh()

    XCTAssertEqual(roots.count, 3, "a renamed tab rebuilds the root")
    XCTAssertEqual(
      (roots.last as? CPTabBarTemplate)?.templates.compactMap { ($0 as? CPListTemplate)?.tabTitle },
      ["Bibliotek"])
  }

  func testRefreshAfterUnregisterShowsEmptyRootFromFallbackStrings() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = carStrings()
    bridge.tabs = [CarTab(id: "library", title: "Library")]
    var roots: [CPTemplate] = []
    let renderer = makeCarRenderer(
      bridge: bridge,
      fallback: carStrings(title: "Fallback empty", subtitle: "Fallback subtitle"),
      setRoot: { roots.append($0) })

    renderer.presentRoot()
    // unregisterCarContentProvider(): the transport answers [] tabs and nil strings.
    bridge.tabs = []
    bridge.stubStrings = nil
    renderer.refresh()

    let list = roots.last as? CPListTemplate
    XCTAssertEqual(roots.count, 3, "the dead tab bar is replaced")
    XCTAssertTrue(list?.sections.isEmpty ?? false)
    XCTAssertEqual(list?.emptyViewTitleVariants, ["Fallback empty"])
    XCTAssertEqual(list?.emptyViewSubtitleVariants, ["Fallback subtitle"])
  }

  func testRefreshReplacesFallbackEmptyRootWithLiveStrings() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = nil  // cold launch from the car: no provider registered yet
    bridge.tabs = []
    var roots: [CPTemplate] = []
    let renderer = makeCarRenderer(
      bridge: bridge,
      fallback: carStrings(title: "Fallback empty", subtitle: "Fallback subtitle"),
      setRoot: { roots.append($0) })

    renderer.presentRoot()
    // The provider registers; the library is still empty.
    bridge.stubStrings = carStrings(title: "Live empty", subtitle: "Live subtitle")
    renderer.refresh()

    let list = roots.last as? CPListTemplate
    XCTAssertEqual(roots.count, 3, "live strings rebuild the empty root")
    XCTAssertEqual(list?.emptyViewTitleVariants, ["Live empty"])
    XCTAssertEqual(list?.emptyViewSubtitleVariants, ["Live subtitle"])
  }

  func testRefreshRebuildsRootWhenStringsChange() {
    let bridge = StubCarPlayContentBridge()
    bridge.stubStrings = carStrings()
    bridge.tabs = [CarTab(id: "library", title: "Library")]
    var roots: [CPTemplate] = []
    let renderer = makeCarRenderer(
      bridge: bridge, fallback: carStrings(), setRoot: { roots.append($0) })

    renderer.presentRoot()
    // Same tabs, new locale: only the status copy changed.
    bridge.stubStrings = carStrings(title: "Inget att spela", subtitle: "Lägg till böcker")
    renderer.refresh()

    let tab = (roots.last as? CPTabBarTemplate)?.templates.first as? CPListTemplate
    XCTAssertEqual(roots.count, 3, "changed strings rebuild the root")
    XCTAssertEqual(tab?.emptyViewTitleVariants, ["Inget att spela"])
    XCTAssertEqual(tab?.emptyViewSubtitleVariants, ["Lägg till böcker"])
  }
}
