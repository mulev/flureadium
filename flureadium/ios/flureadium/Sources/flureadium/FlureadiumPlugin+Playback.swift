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
  /// Transport and navigation calls routed from `handle(_:result:)`.
  func handlePlaybackCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "play":
      let args = call.arguments as! [Any?]
      var locator: Locator? = nil
      if let locatorJson = args.first as? Dictionary<String, Any> {
        locator = try? Locator(json: locatorJson, warnings: self)
      }

      Task.detached(priority: .high) {
        // If no locator provided, try to start from current ReaderView position.
        if (locator == nil) {
          locator = await currentReaderView?.getFirstVisibleLocator()
        }
        await self.timebasedNavigator?.play(fromLocator: locator)

        await MainActor.run {
          result(nil)
        }
      }
    case "stop":
      // Capture the navigator being stopped now: teardown is deferred onto the
      // main actor, so a straggler stop from a previous session must not clear a
      // navigator a newer session has since installed.
      let navToStop = self.timebasedNavigator
      Task.detached(priority: .high) {
        await MainActor.run {
          if self.teardownTimebasedNavigator(navToStop) {
            CarPlayPlaybackBridge.shared.unregister()
            self.updateReaderViewTimebasedDecorations([])
          }
        }
        await MainActor.run { result(nil) }
      }
    case "pause":
      Task { @MainActor in
        await self.timebasedNavigator?.pause()
      }
      result(nil)
    case "resume":
      Task { @MainActor in
        await self.timebasedNavigator?.resume()
      }
      result(nil)
    case "togglePlayback":
      Task { @MainActor in
        await self.timebasedNavigator?.togglePlayPause()
      }
      result(nil)
    case "next":
      Task { @MainActor in
        await self.timebasedNavigator?.skipForward()
      }
      result(nil)
    case "previous":
      Task { @MainActor in
        await self.timebasedNavigator?.skipBackward()
      }
      result(nil)
    case "goToLocator":
      Task.detached(priority: .high) {
        guard let args = call.arguments as? [Any?],
              let locatorJson = args.first as? Dictionary<String, Any>,
              let locator = try? Locator(json: locatorJson, warnings: self)
        else {
          await MainActor.run {
            result(FlutterError.init(
              code: "InvalidArgument",
              message: "Failed to parse locator",
              details: nil))
          }
          return
        }
        var navigated = false

        // Timebased Naviagor seek
        if (self.timebasedNavigator != nil) {
          navigated = await self.timebasedNavigator?.seek(toLocator: locator) ?? false
        }
        // ReaderView goTo (EPUB)
        else if (currentReaderView != nil) {
          await currentReaderView?.goToLocator(locator: locator, animated: false)
          navigated = true
        }
        // ImageReaderView goTo (CBZ / DiViNa)
        else if (currentImageReaderView != nil) {
          navigated = await currentImageReaderView?.goToLocator(locator: locator, animated: false) ?? false
        }
        // PdfReaderView goTo
        else if (currentPdfReaderView != nil) {
          await currentPdfReaderView?.goToLocator(locator: locator, animated: false)
          navigated = true
        }
        await MainActor.run { [navigated] in
          result(navigated)
        }
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
