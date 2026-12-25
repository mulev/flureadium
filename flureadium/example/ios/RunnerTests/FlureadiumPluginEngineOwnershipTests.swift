import Flutter
import XCTest

@testable import flureadium

/// A registrar for one engine, keeping what the plugin registers on it.
private final class EngineRegistrar: NSObject, FlutterPluginRegistrar {
  private(set) var plugin: FlureadiumPlugin?
  private(set) var factory: ReadiumReaderViewFactory?
  private let engineMessenger = ReplyingMessenger()
  private let textureRegistry = NoTextures()

  var viewController: UIViewController? { nil }

  func messenger() -> FlutterBinaryMessenger { engineMessenger }
  func textures() -> FlutterTextureRegistry { textureRegistry }
  func register(_ factory: FlutterPlatformViewFactory, withId factoryId: String) {
    self.factory = factory as? ReadiumReaderViewFactory
  }
  func register(
    _ factory: FlutterPlatformViewFactory, withId factoryId: String,
    gestureRecognizersBlockingPolicy: FlutterPlatformViewGestureRecognizersBlockingPolicy
  ) {
    register(factory, withId: factoryId)
  }
  func publish(_ value: NSObject) {}
  func valuePublished(byPlugin pluginKey: String) -> NSObject? { nil }
  func addMethodCallDelegate(_ delegate: FlutterPlugin, channel: FlutterMethodChannel) {
    plugin = delegate as? FlureadiumPlugin
  }
  func addApplicationDelegate(_ delegate: FlutterPlugin) {}
  func addSceneDelegate(_ delegate: FlutterSceneLifeCycleDelegate) {}
  func lookupKey(forAsset asset: String) -> String { asset }
  func lookupKey(forAsset asset: String, fromPackage package: String) -> String { asset }
}

private final class NoTextures: NSObject, FlutterTextureRegistry {
  func register(_ texture: FlutterTexture) -> Int64 { 0 }
  func textureFrameAvailable(_ textureId: Int64) {}
  func unregisterTexture(_ textureId: Int64) {}
}

/// Reader views send `reader-status`, `text-locator` and `error` through
/// `FlureadiumPlugin.shared`. A host also registers flureadium on its headless
/// car engine; that engine must not take the reader's events away from the
/// engine whose Dart shows the reader (fablum-d5zv).
final class FlureadiumPluginEngineOwnershipTests: XCTestCase {
  private var saved: FlureadiumPlugin?

  override func setUp() {
    super.setUp()
    saved = FlureadiumPlugin.shared
    FlureadiumPlugin.shared = nil
  }

  override func tearDown() {
    FlureadiumPlugin.shared = saved
    super.tearDown()
  }

  func testAHeadlessEngineRegisteredLaterDoesNotTakeOverReaderEvents() {
    let phone = EngineRegistrar()
    let car = EngineRegistrar()
    FlureadiumPlugin.register(with: phone)
    FlureadiumPlugin.register(with: car)

    XCTAssertNotNil(phone.plugin)
    XCTAssertTrue(FlureadiumPlugin.shared === phone.plugin)
  }

  /// A car-first cold launch: the car engine registers first, then the phone's
  /// first reader view hands the events to the phone engine.
  func testTheEngineThatBuildsReaderViewsOwnsReaderEvents() {
    let car = EngineRegistrar()
    let phone = EngineRegistrar()
    FlureadiumPlugin.register(with: car)
    FlureadiumPlugin.register(with: phone)

    phone.factory?.claimReaderEvents()

    XCTAssertNotNil(phone.plugin)
    XCTAssertTrue(FlureadiumPlugin.shared === phone.plugin)
  }
}
