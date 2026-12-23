#if DEBUG
import CarPlay
import Flutter
import MediaPlayer

/// A debug-only stand-in for a CarPlay head unit, for integration tests. It
/// answers `dev.mulev.flureadium/car_probe` (the Dart `CarHeadUnitProbe`) by
/// driving a `CarPlaySession` on a `RecordingInterfaceController` over the host's
/// real car engine, then reading back what CarPlay would show. A host registers
/// it from its `AppDelegate` under `#if DEBUG`; Release builds do not contain it.
@available(iOS 14.0, *)
public final class CarHeadUnitProbe {
  static let channelName = "dev.mulev.flureadium/car_probe"
  /// The channel bridge's own retry step while the car engine's handler starts.
  private static let pollDelay: TimeInterval = 0.15
  /// Keeps the registered channels alive for the app's lifetime.
  private static var channels: [FlutterMethodChannel] = []

  /// One live connection: what the probe drives and what it recorded.
  private struct Connection {
    let session: CarPlaySession
    let controller: RecordingInterfaceController
    let content: DeliveredNodes
  }

  private let makeContent: (FlutterBinaryMessenger) -> CarPlayContentBridging
  private let connectTimeout: TimeInterval
  private var connection: Connection?
  /// Bumped by every disconnect, so a slow connect that a later disconnect or
  /// connect replaced stands down.
  private var generation = 0

  /// Registers the probe's channel on [registrar]'s engine, the app engine the
  /// integration test runs on.
  public static func register(with registrar: FlutterPluginRegistrar) {
    let probe = CarHeadUnitProbe()
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler(probe.handle)
    channels.append(channel)
  }

  init(
    makeContent: @escaping (FlutterBinaryMessenger) -> CarPlayContentBridging = {
      CarPlayContentBridge(binaryMessenger: $0)
    },
    connectTimeout: TimeInterval = 10
  ) {
    self.makeContent = makeContent
    self.connectTimeout = connectTimeout
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "connect": return connect(result)
    case "disconnect":
      disconnect()
      return result(nil)
    case "screen", "items", "search", "play", "playback": break
    default: return result(FlutterMethodNotImplemented)
    }
    guard let c = connection else {
      return result(FlutterError(code: "not-connected", message: "Call connect() first.", details: nil))
    }
    switch call.method {
    case "screen": result(screen(c))
    case "items": items(args["id"] as? String ?? "", c, result)
    case "search": search(args["query"] as? String ?? "", c, result)
    case "play": play(args["id"] as? String ?? "", c, result)
    default: result(playback(c))
    }
  }

  private func connect(_ result: @escaping FlutterResult) {
    disconnect()
    let attempt = generation
    guard let messenger = CarPlaySession.engineMessenger?() else {
      return result(FlutterError(
        code: "connect-failed", message: "CarPlaySession.engineMessenger is not set.", details: nil))
    }
    let content = DeliveredNodes(makeContent(messenger))
    // A car engine that never started never answers, not even with nil, so the
    // deadline fails the connect by itself. Whichever fires first replies.
    var replied = false
    let reply: FlutterResult = {
      guard !replied else { return }
      replied = true
      result($0)
    }
    // A failed connect leaves no session behind, unless a later connect has
    // already replaced it.
    let fail = { [weak self] (message: String) in
      guard !replied else { return }
      if self?.generation == attempt { self?.disconnect() }
      reply(FlutterError(code: "connect-failed", message: message, details: nil))
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + connectTimeout) {
      fail("The car engine did not answer in time.")
    }
    awaitStrings(content, until: Date().addingTimeInterval(connectTimeout)) { [weak self] strings in
      guard let self, !replied else { return }
      guard attempt == self.generation else { return fail("A later connect replaced this one.") }
      guard let strings else { return fail("The car engine did not answer in time.") }
      let controller = RecordingInterfaceController()
      let session = CarPlaySession(makeBridge: { _ in content }) {
        controller.renderer(bridge: $0, fallbackStrings: strings, isKeyboardAvailable: { false })
      }
      // Root 1 is the renderer's synchronous fallback; root 2 is its first live answer.
      controller.onRootChange = { count in if count == 2 { reply(nil) } }
      self.connection = Connection(session: session, controller: controller, content: content)
      session.connect()
    }
  }

  /// Polls the car engine's strings until its Dart handler answers (a cold
  /// engine is still starting) or [deadline] passes.
  private func awaitStrings(
    _ content: CarPlayContentBridging, until deadline: Date,
    _ done: @escaping (CarContentStrings?) -> Void
  ) {
    content.strings { strings in
      if strings != nil || Date() >= deadline { return done(strings) }
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.pollDelay) {
        self.awaitStrings(content, until: deadline, done)
      }
    }
  }

  /// Ends the connection, and any connect still waiting for the car engine.
  private func disconnect() {
    generation += 1
    connection?.session.disconnect()
    connection = nil
  }

  private func screen(_ c: Connection) -> [String: Any] {
    switch c.controller.root {
    case let tabBar as CPTabBarTemplate:
      return ["title": NSNull(), "message": NSNull(), "tabs": tabBar.templates.map { $0.tabTitle ?? "" }]
    case let list as CPListTemplate where list.sections.isEmpty:
      return [
        "title": orNull(list.title), "message": orNull(list.emptyViewSubtitleVariants.first),
        "tabs": [String](),
      ]
    default:
      return ["title": NSNull(), "message": NSNull(), "tabs": [String]()]
    }
  }

  private func items(_ id: String, _ c: Connection, _ result: @escaping FlutterResult) {
    if findList(id, c) == nil, let row = findRow(id, c), c.content.node(id)?.isPlayable == false {
      row.handler?(row) {}  // a container: the renderer pushes its list
    }
    guard let list = findList(id, c) else { return result([]) }
    c.content.whenDelivered(id) { result(self.rows(of: list, parent: id, c)) }
  }

  private func search(_ query: String, _ c: Connection, _ result: @escaping FlutterResult) {
    CarSearchTemplate(bridge: c.content)
      .searchTemplate(CPSearchTemplate(), updatedSearchText: query) { items in
        result(items.map { self.rowValue($0, c) })
      }
  }

  private func play(_ id: String, _ c: Connection, _ result: @escaping FlutterResult) {
    guard let row = findRow(id, c) else {
      return result(FlutterError(code: "not-found", message: "No row \(id) on the car screen.", details: nil))
    }
    row.handler?(row) {}
    result(nil)
  }

  private func playback(_ c: Connection) -> [String: Any] {
    let center = MPNowPlayingInfoCenter.default()
    let info = center.nowPlayingInfo ?? [:]
    let elapsed = info[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double ?? 0
    return [
      // CarPlay draws play/pause from the published state, not the rate.
      "playing": center.playbackState == .playing,
      "positionMs": Int(elapsed * 1000),
      "title": orNull(info[MPMediaItemPropertyTitle] as? String),
      "nowPlayingShown": c.controller.nowPlayingShown,
    ]
  }

  /// The tab or pushed list stamped with [id], newest first.
  private func findList(_ id: String, _ c: Connection) -> CPListTemplate? {
    lists(c).last { $0.userInfo as? String == id }
  }

  /// The row stamped with [id] on any tab or pushed list.
  private func findRow(_ id: String, _ c: Connection) -> CPListItem? {
    lists(c).flatMap { $0.sections.flatMap { $0.items } }
      .compactMap { $0 as? CPListItem }
      .first { $0.userInfo as? String == id }
  }

  private func lists(_ c: Connection) -> [CPListTemplate] {
    let tabs = (c.controller.root as? CPTabBarTemplate)?.templates ?? []
    return (tabs + c.controller.pushed).compactMap { $0 as? CPListTemplate }
  }

  /// [list]'s rows. When CarPlay draws the Siri assistant cell on it, the
  /// `siri` node the provider sent for [parent] comes first.
  private func rows(of list: CPListTemplate, parent: String, _ c: Connection) -> [[String: Any]] {
    var rows = list.sections.flatMap { $0.items }.compactMap { $0 as? CPListItem }.map { rowValue($0, c) }
    if #available(iOS 15.0, *), list.assistantCellConfiguration != nil,
      let siri = c.content.delivered[parent]?.first(where: { $0.kind == .siri })
    {
      rows.insert(["id": siri.id, "title": siri.title, "subtitle": NSNull(), "playable": false], at: 0)
    }
    return rows
  }

  private func rowValue(_ item: CPListItem, _ c: Connection) -> [String: Any] {
    let id = item.userInfo as? String ?? ""
    return [
      "id": id,
      "title": item.text ?? "",
      "subtitle": orNull(item.detailText),
      "playable": c.content.node(id)?.isPlayable ?? false,
    ]
  }

  private func orNull(_ value: Any?) -> Any { value ?? NSNull() }
}

/// The car engine's bridge, keeping every node it delivered. A `CPListItem`
/// carries only its node id, so `playable` and the Siri cell's node come from
/// here.
@available(iOS 14.0, *)
private final class DeliveredNodes: CarPlayContentBridging {
  private let inner: CarPlayContentBridging
  private(set) var delivered: [String: [CarBrowseNode]] = [:]
  private var searched: [CarBrowseNode] = []
  private var pending: Set<String> = []
  private var waiters: [String: [() -> Void]] = [:]

  init(_ inner: CarPlayContentBridging) { self.inner = inner }

  func node(_ id: String) -> CarBrowseNode? {
    (delivered.values.flatMap { $0 } + searched).first { $0.id == id }
  }

  /// Runs [then] now, or once the children fetch of [parentId] in flight lands.
  func whenDelivered(_ parentId: String, _ then: @escaping () -> Void) {
    guard pending.contains(parentId) else { return then() }
    waiters[parentId, default: []].append(then)
  }

  func children(of nodeId: String, _ completion: @escaping ([CarBrowseNode]) -> Void) {
    pending.insert(nodeId)
    inner.children(of: nodeId) { nodes in
      self.pending.remove(nodeId)
      self.delivered[nodeId] = nodes
      completion(nodes)  // the renderer fills the list first
      self.waiters.removeValue(forKey: nodeId)?.forEach { $0() }
    }
  }

  func search(_ query: String, _ completion: @escaping ([CarBrowseNode]) -> Void) {
    inner.search(query) { nodes in
      self.searched = nodes
      completion(nodes)
    }
  }

  func rootTabs(_ completion: @escaping ([CarTab]) -> Void) { inner.rootTabs(completion) }
  func strings(_ completion: @escaping (CarContentStrings?) -> Void) { inner.strings(completion) }
  func select(nodeId: String) { inner.select(nodeId: nodeId) }
  func addBookmark() { inner.addBookmark() }
  func cycleSpeed() { inner.cycleSpeed() }
  func nowPlayingChapters(_ completion: @escaping ([CarBrowseNode]) -> Void) {
    inner.nowPlayingChapters(completion)
  }
}
#endif
