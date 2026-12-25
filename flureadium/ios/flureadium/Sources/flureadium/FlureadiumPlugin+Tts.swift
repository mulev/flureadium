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
  /// Text-to-speech and decoration-style calls routed from `handle(_:result:)`.
  func handleTtsCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "ttsEnable":
      guard let args = call.arguments as? [Any?] else {
        return result(FlutterError.init(
          code: "InvalidArgument",
          message: "Invalid parameters to ttsEnable: \(call.arguments.debugDescription)",
          details: nil))
      }
      Task.detached(priority: .high) {
        do {
          let prefsMap = args[0] as? Dictionary<String, Any>,
              ttsPrefs = (try? TTSPreferences(fromMap: prefsMap ?? [:])) ?? TTSPreferences()

          var locator: Locator? = nil
          if let locatorJson = args[1] as? Dictionary<String, Any> {
            locator = try? Locator(json: locatorJson, warnings: self)
          }

          guard let publication = getCurrentPublication() else {
            throw ReadiumError.notFound("No publication opened")
          }

          let navigator = await MainActor.run { () -> FlutterTTSNavigator in
            let initialLocation = locator ?? currentReaderView?.getCurrentLocation()
            let nav = FlutterTTSNavigator(publication: publication, preferences: ttsPrefs, initialLocator: initialLocation)
            nav.listener = self
            self.timebasedNavigator = nav
            return nav
          }

          try await navigator.initNavigator()

          await MainActor.run {
            result(nil)
          }
        } catch {
          await MainActor.run {
            self.timebasedNavigator = nil
            result(FlutterError.init(
              code: "TTSError",
              message: "Failed to enable TTS: \(error.localizedDescription)",
              details: nil))
          }
        }
      }
    case "ttsGetAvailableVoices":
      // No session installed is an empty answer, not a failure: Android's
      // PublicationChannel.ttsGetAvailableVoices returns listOf(), and Web
      // queries the browser's speech synthesis directly.
      // Raising here made a benign read fatal on iOS only.
      guard let ttsNavigator = self.timebasedNavigator as? FlutterTTSNavigator else {
        return result([String]())
      }
      let availableVoices = ttsNavigator.ttsGetAvailableVoices()
      result(availableVoices.compactMap { $0.jsonString })
    case "ttsGetSystemVoices":
      let voices = AVSpeechSynthesisVoice.speechVoices()
      let voiceJsons: [String] = voices.compactMap { voice in
        let json: [String: Any] = [
          "identifier": voice.identifier,
          "name": voice.name,
          "language": voice.language,
          "networkRequired": false,
          "gender": "unspecified",
          "quality": voice.quality.rawValue >= AVSpeechSynthesisVoiceQuality.enhanced.rawValue ? "high" : "normal"
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let str = String(data: data, encoding: .utf8) else { return nil }
        return str
      }
      result(voiceJsons)
    case "ttsCanSpeak":
      guard let publication = currentPublication else {
        result(false)
        return
      }
      result(PublicationSpeechSynthesizer.canSpeak(publication: publication))
    case "ttsRequestInstallVoice":
      result(nil) // No-op on iOS — voices managed by OS
    case "ttsSetVoice":
      let args = call.arguments as! [Any?]
      let voiceIdentifier = args[0] as! String
      // TODO: language might be supplied as args[1], ignored on iOS for now.

      guard let ttsNavigator = self.timebasedNavigator as? FlutterTTSNavigator else {
        return result(FlutterError.init(
          code: "TTSError",
          message: "TTS Navigator not initialized",
          details: nil))
      }

      do {
        try ttsNavigator.ttsSetVoice(voiceIdentifier: voiceIdentifier)
        result(nil)
      } catch {
        result(FlutterError.init(
          code: "TTSError",
          message: "Invalid voice identifier: \(error.localizedDescription)",
          details: nil))
      }
    case "setDecorationStyle":
      let args = call.arguments as! [Any?]

      do {
        if let uttDecorationMap = args[0] as? Dictionary<String, String> {
          ttsUtteranceDecorationStyle = try Decoration.Style(fromMap: uttDecorationMap)
        }

        if let rangeDecorationMap = args[1] as? Dictionary<String, String> {
          ttsRangeDecorationStyle = try Decoration.Style(fromMap: rangeDecorationMap)
        }
        result(nil)
      } catch {
        // A style map missing `style` or `tint` is a wrong payload, not a reason
        // to take the host process down. Both styles are optional to begin with.
        result(FlutterError.init(
          code: "InvalidArgument",
          message: "setDecorationStyle: unusable decoration style: \(error)",
          details: nil))
      }
    case "ttsSetPreferences":
      let args = call.arguments as? Dictionary<String, Any> ?? [:]
      guard let ttsNavigator = self.timebasedNavigator as? FlutterTTSNavigator else {
        return result(FlutterError.init(
          code: "TTSError",
          message: "TTS Navigator not initialized",
          details: nil))
      }
      do {
        let ttsPrefs = try TTSPreferences(fromMap: args)
        ttsNavigator.ttsSetPreferences(prefs: ttsPrefs)
        result(nil)
      } catch {
        result(FlutterError.init(
          code: "TTSError",
          message: "Failed to deserialize TTSPreferences: \(error.localizedDescription)",
          details: nil))
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
