import Flutter
import Foundation
import UIKit
import ReadiumShared

class ReadiumReaderViewFactory: NSObject, @preconcurrency FlutterPlatformViewFactory {
    private weak var registrar: FlutterPluginRegistrar?
    /// The flureadium instance of the engine this factory builds views for.
    private weak var plugin: FlureadiumPlugin?

  init(registrar: FlutterPluginRegistrar?, plugin: FlureadiumPlugin?) {
    self.registrar = registrar
    self.plugin = plugin
    super.init()
  }

  /// Points the reader's event channels at this factory's engine. The engine
  /// that builds reader views is the one whose Dart listens to them; a
  /// headless car engine registers flureadium too, but never builds a view.
  func claimReaderEvents() {
    if let plugin { FlureadiumPlugin.shared = plugin }
  }

  @MainActor func create(
        withFrame frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?
    ) -> FlutterPlatformView {
        claimReaderEvents()
        if let publication = getCurrentPublication() {
            switch readerViewKind(for: publication) {
            case .pdf:
                return PdfReaderView(
                    frame: frame,
                    viewIdentifier: viewId,
                    arguments: args,
                    registrar: registrar!)
            case .image:
                return ImageReaderView(
                    frame: frame,
                    viewIdentifier: viewId,
                    arguments: args,
                    registrar: registrar!)
            case .audio:
                // No frame or arguments: the host renders nothing, and
                // preferences and initialLocator only mean something to a
                // navigator.
                return AudioReaderView(
                    viewIdentifier: viewId,
                    messenger: registrar!.messenger())
            case .epub:
                break
            }
        }

        // Default to EPUB reader
        return ReadiumReaderView(
            frame: frame,
            viewIdentifier: viewId,
            arguments: args,
            registrar: registrar!)
    }

  // Undocumented, but boilerplate function required for creationParams to not silently become nil!
  // https://github.com/flutter/flutter/issues/28124
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}
