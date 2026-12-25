import CarPlay
import flureadium

/// Adapts the CarPlay scene lifecycle to flureadium. Each connection runs a
/// `CarPlaySession`, which owns the channel bridge on the car engine, the
/// renderer and the refresh observer; this delegate only starts and ends it.
@available(iOS 14.0, *)
class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate,
  CPSessionConfigurationDelegate
{

  private var session: CarPlaySession?
  private var sessionConfiguration: CPSessionConfiguration?

  func templateApplicationScene(
    _ templateApplicationScene: CPTemplateApplicationScene,
    didConnect interfaceController: CPInterfaceController
  ) {
    let sessionConfiguration = CPSessionConfiguration(delegate: self)
    self.sessionConfiguration = sessionConfiguration
    let session = CarPlaySession(
      interfaceController: interfaceController,
      fallbackStrings: Self.fallbackStrings,
      isKeyboardAvailable: { [weak sessionConfiguration] in
        guard let sessionConfiguration else { return false }
        return !sessionConfiguration.limitedUserInterfaces.contains(.keyboard)
      })
    session.connect()
    // STAGE-1 stub's now-playing item is an audiobook, so the full button set
    // (Bookmark + Speed + Chapters) installs and round-trips over the channel.
    session.renderer?.installNowPlayingButtons(isAudiobook: true)
    self.session = session
  }

  func templateApplicationScene(
    _ templateApplicationScene: CPTemplateApplicationScene,
    didDisconnectInterfaceController interfaceController: CPInterfaceController
  ) {
    session?.disconnect()
    session = nil
    sessionConfiguration = nil
  }

  func sessionConfiguration(
    _ sessionConfiguration: CPSessionConfiguration,
    limitedUserInterfacesChanged limitedUserInterfaces: CPLimitableUserInterface
  ) {
    // The renderer reads keyboard availability live from the configuration when
    // it builds the Search tab, so no action is needed on change here.
  }

  /// The host's own status copy, shown synchronously before the Dart provider
  /// answers. The Dart `carMain` registers the same strings for the live path; a
  /// shipping app supplies its localized copy here.
  private static let fallbackStrings = CarContentStrings(
    emptyRootTitle: "Nothing to play yet",
    emptyRootSubtitle: "Add books to see them here",
    voiceUnavailable: "This voice is not installed",
    offline: "This book needs a connection")
}
