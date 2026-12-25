import Foundation
import Flutter
import Combine
import UIKit
import MediaPlayer
import AVFoundation
import ReadiumNavigator
import ReadiumShared

private let TAG = "ReadiumReaderPlugin"

internal var currentPublicationUrlStr: String?
internal var currentPublication: Publication?
internal weak var currentReaderView: ReadiumReaderView?
internal weak var currentPdfReaderView: PdfReaderView?
internal weak var currentImageReaderView: ImageReaderView?

func getCurrentPublication() -> Publication? {
  return currentPublication
}

public extension Notification.Name {
  /// Posted when Dart calls `refreshCarContent`. The CarPlay scene observes this
  /// to re-fetch and repaint the browse tree on a live connection.
  static let flureadiumCarContentShouldRefresh =
    Notification.Name("dev.mulev.flureadium.carContentShouldRefresh")
}

public class FlureadiumPlugin: NSObject, FlutterPlugin, ReadiumShared.WarningLogger, TimebasedListener {

  /// The instance whose engine shows the reader. Reader views send
  /// `reader-status`, `text-locator` and `error` through it. The first engine to
  /// register takes it, and the engine that builds a reader view claims it (see
  /// `ReadiumReaderViewFactory.claimReaderEvents`), so a host's headless car
  /// engine registering later cannot take the reader's events away.
  static weak var shared: FlureadiumPlugin?

  /// TTS Decoration style
  internal var ttsUtteranceDecorationStyle: Decoration.Style? = .highlight(tint: .yellow)
  internal var ttsRangeDecorationStyle: Decoration.Style? = .underline(tint: .black)

  /// Timebased player events & state
  internal var timebasedPlayerStateStreamHandler: EventStreamHandler?
  internal var lastTimebasedPlayerState: ReadiumTimebasedState? = nil

  /// Single owner of the `dev.mulev.flureadium/error` channel. Reader views and
  /// (from Phase 2) the audio path forward errors here via `sendError`.
  internal var errorStreamHandler: EventStreamSink?

  /// Single owners of the `reader-status` and `text-locator` channels, for the
  /// same reason the `error` channel has one: a reader view is shorter-lived
  /// than the Dart subscription. Flutter builds the replacement platform view
  /// before disposing the one it replaces, so a view that owned these channels
  /// would end-stream them on teardown and close the host's subscription for
  /// good — `MethodChannelFlureadium` memoizes both streams, so nothing
  /// re-opens them. Owning them here matches Android, where
  /// `ReaderStatusEventChannel` lives on the plugin.
  ///
  /// Neither buffers a backlog, and neither is silent to a late subscriber:
  /// `reader-status` replays the latest status (see `ReaderStatusEventStream`)
  /// because a view reports its status from `init`, before a host subscribes
  /// from `onReady`; `text-locator` replays nothing but answers a new
  /// subscriber from the live navigator (see `TextLocatorEventStream`),
  /// because an image publication's only locator for the page lands in that
  /// same window.
  internal var readerStatusStreamHandler: EventStreamSink?
  internal var textLocatorStreamHandler: EventStreamSink?

  /// Timebased Navigator. Can be TTS, Audio or MediaOverlay implementations.
  internal var timebasedNavigator: FlutterTimebasedNavigator? = nil

  lazy var fallbackChapterTitle: LocalizedString = LocalizedString.localized([
    "en": "Chapter",
    "da": "Kapitel",
    "sv": "Kapitel",
    "no": "Kapittel",
    "is": "Kafli",
  ])

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "dev.mulev.flureadium/main", binaryMessenger: registrar.messenger())
    let instance = FlureadiumPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
    instance.timebasedPlayerStateStreamHandler = EventStreamHandler(withName: "timebased-state", messenger: registrar.messenger())
    instance.errorStreamHandler = EventStreamHandler(withName: "error", messenger: registrar.messenger())
    instance.readerStatusStreamHandler = ReaderStatusEventStream(withName: "reader-status", messenger: registrar.messenger())
    instance.textLocatorStreamHandler = TextLocatorEventStream(
      withName: "text-locator",
      messenger: registrar.messenger(),
      currentLocatorJson: {
        (currentReaderView?.getCurrentLocation()
          ?? currentImageReaderView?.getCurrentLocation()
          ?? currentPdfReaderView?.getCurrentLocation())?.jsonString
      })

    // Register reader view factory
    let factory = ReadiumReaderViewFactory(registrar: registrar, plugin: instance)
    registrar.register(factory, withId: readiumReaderViewType)

    if shared == nil { shared = instance }
  }

  /// Forwards an error onto the plugin-owned `"error"` channel. Single send
  /// point for both reader views and the audio path. The payload is serialized
  /// to a `[String: Any?]` map because the `"error"` `EventChannel` uses the
  /// Flutter standard codec, which cannot encode a `FlureadiumError` object
  /// (Dart reads it back via `event as Map`).
  internal func sendError(message: String, code: String? = nil, data: Any? = nil) {
    let error = FlureadiumError(message: message, code: code, data: data)
    errorStreamHandler?.sendEvent(error.toJson())
  }

  /// Forwards a reader status onto the plugin-owned `"reader-status"` channel.
  internal func sendReaderStatus(_ status: String) {
    readerStatusStreamHandler?.sendEvent(status)
  }

  /// Forwards a text locator onto the plugin-owned `"text-locator"` channel.
  internal func sendTextLocator(_ locatorJson: String?) {
    textLocatorStreamHandler?.sendEvent(locatorJson)
  }

  public func log(_ warning: Warning) {
    print(TAG, "Error in Readium: \(warning)")
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "setCustomHeaders", "dispose", "closePublication", "openPublication", "loadPublication",
      "getLinkContent", "extractPageThumbnail", "renderFirstPage":
      handlePublicationCall(call, result: result)
    case "ttsEnable", "ttsGetAvailableVoices", "ttsGetSystemVoices", "ttsCanSpeak",
      "ttsRequestInstallVoice", "ttsSetVoice", "setDecorationStyle", "ttsSetPreferences":
      handleTtsCall(call, result: result)
    case "play", "stop", "pause", "resume", "togglePlayback", "next", "previous", "goToLocator":
      handlePlaybackCall(call, result: result)
    case "audioEnable", "audioSetPreferences", "audioSeekBy", "audiobookTrackDurations":
      handleAudioCall(call, result: result)
    case "refreshCarContent":
      NotificationCenter.default.post(name: .flureadiumCarContentShouldRefresh, object: nil)
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  public func timebasedNavigator(_: any FlutterTimebasedNavigator, didChangeState state: ReadiumTimebasedState) {
    print(TAG, "TimebasedNavigator state: \(state)")
    timebasedPlayerStateStreamHandler?.sendEvent(state.toJsonString())
  }

  public func timebasedNavigator(_: any FlutterTimebasedNavigator, encounteredError error: any Error, withDescription description: String?) {
    print(TAG, "TimebasedNavigator error: \(error), description: \(String(describing: description))")
    sendError(
      message: error.localizedDescription,
      code: "TimebasedError",
      data: description
    )
  }

  public func timebasedNavigator(_: any FlutterTimebasedNavigator, reachedLocator locator: ReadiumShared.Locator, readingOrderLink: ReadiumShared.Link?) {
    print(TAG, "TimebasedNavigator reachedLocator: \(locator), readingOrderLink: \(String(describing: readingOrderLink))")

    Task { @MainActor [locator] in
      await currentReaderView?.goToLocator(locator: locator, animated: false)
    }
  }

  public func timebasedNavigator(_: any FlutterTimebasedNavigator, requestsHighlightAt locator: ReadiumShared.Locator?, withWordLocator wordLocator: ReadiumShared.Locator?) {
    print(TAG, "TimebasedNavigator requestsHighlightAt: \(String(describing: locator)), withWordLocator: \(String(describing: wordLocator))")

    // Update Reader text decorations
    var decorations: [Decoration] = []
    if let uttLocator = locator,
       let uttDecorationStyle = ttsUtteranceDecorationStyle {
      decorations.append(Decoration(
        id: "tts-utt", locator: uttLocator, style: uttDecorationStyle
      ))
    }
    if let rangeLocator = wordLocator,
       let rangeDecorationStyle = ttsRangeDecorationStyle {
      decorations.append(Decoration(
        id: "tts-range", locator: rangeLocator, style: rangeDecorationStyle
      ))
    }
    Task { @MainActor [decorations] in
      updateReaderViewTimebasedDecorations(decorations)
    }
  }
}
