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
  /// Publication lifecycle and content calls routed from `handle(_:result:)`.
  func handlePublicationCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "setCustomHeaders":
      guard let args = call.arguments as? [String: Any],
            let httpHeaders = args["httpHeaders"] as? [String: String] else {
        return result(FlutterError.init(
          code: "InvalidArgument",
          message: "Invalid custom headers map",
          details: nil))
      }
      sharedReadium.setAdditionalHeaders(httpHeaders)
      result(nil)
    case "dispose":
      Task.detached(priority: .high) {
        await self.closePublication()
        await MainActor.run {
          self.timebasedPlayerStateStreamHandler?.dispose()
          self.timebasedPlayerStateStreamHandler = nil
          self.errorStreamHandler?.dispose()
          self.errorStreamHandler = nil
          self.readerStatusStreamHandler?.dispose()
          self.readerStatusStreamHandler = nil
          self.textLocatorStreamHandler?.dispose()
          self.textLocatorStreamHandler = nil
          result(nil)
        }
      }
    case "closePublication":
      Task.detached(priority: .high) {
        await self.closePublication()
        await MainActor.run { result(nil) }
      }
    case "openPublication":
      let args = call.arguments as! [Any?]
      let pubUrlStr = args[0] as! String

      Task.detached(priority: .high) {
        do {
          // Fast path: if the same publication is already open, return its manifest.
          if let existingPub = currentPublication,
             currentPublicationUrlStr == pubUrlStr {
            let jsonManifest = existingPub.jsonManifest
            await MainActor.run { result(jsonManifest) }
            return
          }

          if (currentPublication != nil) {
            await self.closePublication()
          }
          let pub: Publication = try await self.loadPublication(fromUrlStr: pubUrlStr).get()
          currentPublication = pub
          currentPublicationUrlStr = pubUrlStr

          let jsonManifest = pub.jsonManifest
          await MainActor.run {
            result(jsonManifest)
          }
        } catch let err as ReadiumError {
          await MainActor.run {
            result(err.toFlutterError())
          }
        }
      }
    case "loadPublication":
      let args = call.arguments as! [Any?]
      let pubUrlStr = args[0] as! String

      Task.detached(priority: .high) {
        do {
          let pub: Publication = try await self.loadPublication(fromUrlStr: pubUrlStr).get()

          let jsonManifest = pub.jsonManifest
          pub.close()

          await MainActor.run {
            result(jsonManifest)
          }
        } catch let err as ReadiumError {
          await MainActor.run {
            result(err.toFlutterError())
          }
        }
      }
    case "getLinkContent":
      let args = call.arguments as! [Any?]
      // TODO: Do we need asString?
      //let asString = args[1] as? Bool ?? true
      let asString = true
      guard let linkStr = args[0] as? String,
            let publication = currentPublication,
            let link = try? Link(fromJsonString: linkStr) else {
        return result(FlutterError.init(
          code: "InvalidArgument",
          message: "Failed to get link content",
          details: nil))
      }
      Task.detached(priority: .background) {
        let resource = publication.get(link)
        do {
          if (asString) {
            let linkContent = try await resource?.readAsString(encoding: .utf8).get()
            await MainActor.run {
              result(linkContent)
            }
          } else {
            let data = try await resource!.read().get()
            await MainActor.run {
              result(FlutterStandardTypedData(bytes: data))
            }
          }
        } catch let err {
          await MainActor.run {
            print("\(TAG).getLinkContent exception: \(err)")
            result(
              FlutterError.init(
                code: "InternalError",
                message: err.localizedDescription,
                details: "Something went wrong fetching link content."))
          }
        }
      }
    case "extractPageThumbnail":
      guard let args = call.arguments as? [Any?],
            args.count >= 3,
            let href = args[0] as? String,
            let maxHeight = args[1] as? Int,
            let quality = args[2] as? Int else {
        return result(FlutterError.init(
          code: "InvalidArgument",
          message: "extractPageThumbnail requires [href: String, maxHeight: Int, quality: Int]",
          details: nil))
      }
      guard let publication = currentPublication,
            let url = AnyURL(legacyHREF: href) else {
        return result(nil)
      }
      Task.detached(priority: .userInitiated) {
        let resource = publication.get(url)
        guard let data = try? await resource?.read().get() else {
          await MainActor.run { result(nil) }
          return
        }
        let jpeg = PageThumbnailExtractor.extract(
          data: data, maxHeight: maxHeight, quality: quality
        )
        await MainActor.run {
          if let jpeg = jpeg {
            result(FlutterStandardTypedData(bytes: jpeg))
          } else {
            result(nil)
          }
        }
      }

    case "renderFirstPage":
      let args = call.arguments as! [Any?]
      let pubUrlStr = args[0] as! String
      let maxWidth = args[1] as! Int
      let maxHeight = args[2] as! Int

      Task.detached(priority: .background) {
        let imageData = Self.renderFirstPage(
          pubUrlStr: pubUrlStr,
          maxWidth: maxWidth,
          maxHeight: maxHeight
        )
        await MainActor.run {
          if let data = imageData {
            result(FlutterStandardTypedData(bytes: data))
          } else {
            result(nil)
          }
        }
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
