import Foundation
import Flutter
import Combine
import UIKit
import MediaPlayer
import AVFoundation
import ReadiumNavigator
import ReadiumShared

private let TAG = "ReadiumReaderPlugin"

extension FlureadiumPlugin {
  /// Audiobook calls routed from `handle(_:result:)`.
  func handleAudioCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "audioEnable":
      guard let args = call.arguments as? [Any?],
            let publication = currentPublication,
            let pubUrlStr = currentPublicationUrlStr else {
        return result(FlutterError.init(
          code: "InvalidArgument",
          message: "No publication open or Invalid parameters to audioEnable: \(call.arguments.debugDescription)",
          details: nil))
      }
      Task.detached(priority: .high) {
        // Every throwing call below is answered. `initNavigator()` is declared
        // `async throws` by FlutterTimebasedNavigator, and this Task's error is
        // discarded, so without this the throw would leave Dart's audioEnable
        // future uncompleted forever with no error event - the same hole the
        // Android method-channel guard closed in flureadium-2xw.4. Neither
        // conforming navigator throws today; the protocol allows it, which is
        // enough for the call site to have to handle it.
        do {
          // Get preferences via arg, or use defaults (empty map).
          let prefsMap = args[0] as? Dictionary<String, Any>,
              prefs = try FlutterAudioPreferences.init(fromMap: prefsMap ?? [:])
          var locator: Locator? = nil
          if let locatorJson = args[1] as? Dictionary<String, Any> {
            locator = try? Locator(json: locatorJson, warnings: self)
          }

          if (publication.containsMediaOverlays) {
            do {
              // MediaOverlayNavigator will modify the Publication readingOrder, so we first load a modifiable copy.
              let modifiablePublicationCopy = try await self.loadPublication(fromUrlStr: pubUrlStr).get()
              await MainActor.run { [locator] in
                self.timebasedNavigator = FlutterMediaOverlayNavigator(publication: modifiablePublicationCopy, preferences: prefs, initialLocator: locator)
              }
            } catch (let err) {
              return result(FlutterError.init(
                code: "Error",
                message: "Failed to reload a modifiable publication copy from: \(pubUrlStr)",
                details: err))
            }
          } else {
            if (!publication.conforms(to: Publication.Profile.audiobook)) {
              return result(FlutterError.init(
                code: "InvalidArgument",
                message: "Publication does not contain MediaOverlays or conforms to AudioBook profile. Args: \(call.arguments.debugDescription)",
                details: nil))
            }
            let audioNavigator = await FlutterAudioNavigator(publication: publication, preferences: prefs, initialLocator: locator)
            self.timebasedNavigator = audioNavigator
            CarPlayPlaybackBridge.shared.register(publication: publication) { [weak audioNavigator] selected in
              Task { @MainActor in
                await audioNavigator?.play(fromLocator: selected)
              }
            }
          }

          self.timebasedNavigator?.listener = self
          try await self.timebasedNavigator?.initNavigator()

          await MainActor.run {
            result(nil)
          }
        } catch is CancellationError {
          // A torn-down call answers nothing, matching Android: the Dart side
          // is gone with the reader that made the call.
          return
        } catch {
          await MainActor.run {
            self.sendError(
              message: error.localizedDescription,
              code: "ReaderFailure",
              data: String(describing: error))
            result(FlutterError(
              code: "ReaderFailure",
              message: "audioEnable failed: \(error.localizedDescription)",
              details: nil))
          }
        }
      }
    case "audioSetPreferences":
      Task.detached(priority: .high) {
        guard let audioNavigator = self.timebasedNavigator as? FlutterAudioNavigator,
              let prefsMap = call.arguments as? Dictionary<String, Any>,
              let prefs = try? FlutterAudioPreferences.init(fromMap: prefsMap) else {
          return result(FlutterError.init(
            code: "InvalidArgument",
            message: "AudioNavigator not initialized or Invalid parameters to audioSetPreferences: \(call.arguments.debugDescription)",
            details: nil))
        }
        Task { @MainActor in
          audioNavigator.setAudioPreferences(prefs)
          result(nil)
        }
      }
    case "audioSeekBy":
      Task { @MainActor in
        guard let seekOffset = call.arguments as? Double else {
          return result(FlutterError.init(
            code: "InvalidArgument",
            message: "Invalid parameters to audioSeek: \(call.arguments.debugDescription)",
            details: nil))
        }
        let _ = await self.timebasedNavigator?.seekRelative(byOffsetSeconds: seekOffset)
        result(nil)
      }
    case "audiobookTrackDurations":
      // iOS resolves nothing up front: FlutterAudioNavigator reads a track's length
      // from playback info as it plays, so there is no probed list to report. Answering
      // still matters - an unhandled method reaches Dart as MissingPluginException.
      result([])

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
