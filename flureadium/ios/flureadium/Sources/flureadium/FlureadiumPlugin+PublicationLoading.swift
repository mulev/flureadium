import Foundation
import Flutter
import Combine
import UIKit
import MediaPlayer
import AVFoundation
import ReadiumNavigator
import ReadiumShared

private let TAG = "ReadiumReaderPlugin"
/// Extension for handling publication interactions
extension FlureadiumPlugin {

  @MainActor
  func updateReaderViewTimebasedDecorations(_ decorations: [Decoration]) {
    currentReaderView?.applyDecorations(decorations, forGroup: "timebased-highlight")
  }

  func loadPublication (
    fromUrlStr: String,
  ) async -> Result<Publication, ReadiumError> {
    var pubUrlStr = fromUrlStr
    if (!pubUrlStr.hasPrefix("http") && !pubUrlStr.hasPrefix("file")) {
      // Assume URLs without a supported prefix are local file paths.
      pubUrlStr = "file://\(pubUrlStr)"
    }

    let encodedUrlStr = "\(pubUrlStr)".addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed)
    guard let url = URL(string: encodedUrlStr!) else {
      return .failure(ReadiumError.notFound("Invalid pub URL: \(pubUrlStr)"))
    }
    guard let absUrl = url.anyURL.absoluteURL else {
      return .failure(ReadiumError.notFound("Failed to get AbsoluteUrl: \(pubUrlStr)"))
    }

    print("Attempting to open publication at: \(absUrl)")
    do {
      let pub: (Publication, Format) = try await self.openPublication(at: absUrl, allowUserInteraction: true, sender: nil)
      let mediaType: String = pub.1.mediaType?.string ?? "unknown"
      print("Opened publication: identifier: \(pub.0.metadata.identifier ?? "[no-ident]") format: \(mediaType)")
      return .success(pub.0)
    } catch let error {
      print("Failed to open publication: \(error)")
      return .failure(error)
    }
  }

  func openPublication(
    at url: AbsoluteURL,
    allowUserInteraction: Bool,
    sender: UIViewController?
  ) async throws(ReadiumError) -> (Publication, Format) {
    do {
      let asset = try await sharedReadium.assetRetriever!.retrieve(url: url).get()

      let publication = try await sharedReadium.publicationOpener!.open(
        asset: asset,
        allowUserInteraction: allowUserInteraction,
        sender: sender
      ).get()

      return (publication, asset.format)
    } catch let err {
      throw err.toReadiumError()
    }
  }

  /// Disposes `navigator` and clears the shared timebased slot — but only if the
  /// slot still holds `navigator`. Teardown (`stop`) is fire-and-forget onto the
  /// main actor; without this identity guard a straggler teardown from a prior
  /// session would nil a navigator a newer session already installed (e.g.
  /// clearing a freshly-enabled TTS navigator, which then reports "TTS Navigator
  /// not initialized"). Returns whether the shared slot was cleared.
  @MainActor
  @discardableResult
  internal func teardownTimebasedNavigator(_ navigator: FlutterTimebasedNavigator?) -> Bool {
    navigator?.dispose()
    guard self.timebasedNavigator === navigator else { return false }
    self.timebasedNavigator = nil
    return true
  }

  func closePublication() async {
    // Clean-up any resources associated with the publication.
    await MainActor.run {
      self.timebasedNavigator?.dispose()
      self.timebasedNavigator = nil
      CarPlayPlaybackBridge.shared.unregister()
      currentReaderView = nil
      currentPdfReaderView = nil
      currentImageReaderView = nil
      currentPublication?.close()
      currentPublication = nil
      currentPublicationUrlStr = nil
    }
  }

  /// Renders the first page of a PDF file as a JPEG image using Core Graphics.
  static func renderFirstPage(pubUrlStr: String, maxWidth: Int, maxHeight: Int) -> Data? {
    var urlStr = pubUrlStr
    if !urlStr.hasPrefix("file://") && !urlStr.hasPrefix("http") {
      urlStr = "file://\(urlStr)"
    }

    guard let url = URL(string: urlStr),
          let document = CGPDFDocument(url as CFURL),
          let page = document.page(at: 1) else {
      return nil
    }

    let pageRect = page.getBoxRect(.mediaBox)
    let scale = min(
      CGFloat(maxWidth) / pageRect.width,
      CGFloat(maxHeight) / pageRect.height,
      1.0
    )
    let width = Int(pageRect.width * scale)
    let height = Int(pageRect.height * scale)

    UIGraphicsBeginImageContextWithOptions(
      CGSize(width: width, height: height),
      true,
      1.0
    )
    guard let context = UIGraphicsGetCurrentContext() else {
      UIGraphicsEndImageContext()
      return nil
    }

    context.setFillColor(UIColor.white.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))

    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: scale, y: -scale)
    context.drawPDFPage(page)

    let image = UIGraphicsGetImageFromCurrentImageContext()
    UIGraphicsEndImageContext()

    return image?.jpegData(compressionQuality: 0.85)
  }
}
