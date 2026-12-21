import CarPlay
import Flutter

/// One CarPlay connection. It builds the channel-backed bridge on the host's car
/// engine, presents the root, and repaints it whenever the host calls
/// `refreshCarContent()`. A host scene delegate creates one per connect, calls
/// `connect()`, and calls `disconnect()` when the scene disconnects.
@available(iOS 14.0, *)
public final class CarPlaySession {
  /// The messenger of the host-owned engine that runs the Dart car entrypoint,
  /// the iOS counterpart of Android's `FlureadiumCarEngine.source`. Set it in
  /// `application(_:didFinishLaunchingWithOptions:)`, before any scene
  /// connects. Main thread only.
  public static var engineMessenger: (() -> FlutterBinaryMessenger)?

  /// The live connection's renderer: nil before `connect()` and after
  /// `disconnect()`.
  public private(set) var renderer: CarTemplateRenderer?

  private let makeBridge: (FlutterBinaryMessenger) -> CarPlayContentBridging
  private let makeRenderer: (CarPlayContentBridging) -> CarTemplateRenderer
  private var refreshObserver: NSObjectProtocol?

  public convenience init(
    interfaceController: CPInterfaceController,
    fallbackStrings: CarContentStrings,
    isKeyboardAvailable: @escaping () -> Bool
  ) {
    self.init { bridge in
      CarTemplateRenderer(
        interfaceController: interfaceController, bridge: bridge,
        fallbackStrings: fallbackStrings, isKeyboardAvailable: isKeyboardAvailable)
    }
  }

  init(
    makeBridge: @escaping (FlutterBinaryMessenger) -> CarPlayContentBridging = {
      CarPlayContentBridge(binaryMessenger: $0)
    },
    makeRenderer: @escaping (CarPlayContentBridging) -> CarTemplateRenderer
  ) {
    self.makeBridge = makeBridge
    self.makeRenderer = makeRenderer
  }

  /// Presents the root and starts following `refreshCarContent()`. With no
  /// `engineMessenger` set, the head unit gets the fallback status root instead
  /// of a crash. Call once per connection.
  public func connect() {
    let bridge: CarPlayContentBridging
    if let messenger = Self.engineMessenger?() {
      bridge = makeBridge(messenger)
    } else {
      print("CarPlaySession: engineMessenger is not set; showing the status root")
      bridge = NoCarEngine()
    }
    let renderer = makeRenderer(bridge)
    self.renderer = renderer
    renderer.presentRoot()
    // The plugin posts from whatever queue the channel call arrived on;
    // CarPlay templates are main-thread only.
    refreshObserver = NotificationCenter.default.addObserver(
      forName: .flureadiumCarContentShouldRefresh, object: nil, queue: .main
    ) { [weak self] _ in
      self?.renderer?.refresh()
    }
  }

  /// Stops following refreshes and drops the renderer. Safe to call twice.
  public func disconnect() {
    if let refreshObserver { NotificationCenter.default.removeObserver(refreshObserver) }
    refreshObserver = nil
    renderer = nil
  }
}

/// Answers nothing. It is the content source when the host set no engine
/// messenger, so the renderer shows its fallback status root.
@available(iOS 14.0, *)
private struct NoCarEngine: CarPlayContentBridging {
  func rootTabs(_ completion: @escaping ([CarTab]) -> Void) { completion([]) }
  func children(of nodeId: String, _ completion: @escaping ([CarBrowseNode]) -> Void) {
    completion([])
  }
  func search(_ query: String, _ completion: @escaping ([CarBrowseNode]) -> Void) { completion([]) }
  func strings(_ completion: @escaping (CarContentStrings?) -> Void) { completion(nil) }
  func select(nodeId: String) {}
  func addBookmark() {}
  func cycleSpeed() {}
  func nowPlayingChapters(_ completion: @escaping ([CarBrowseNode]) -> Void) { completion([]) }
}
