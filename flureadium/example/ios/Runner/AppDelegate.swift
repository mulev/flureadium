import Flutter
import UIKit
import flureadium

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Every CarPlay session (the scene's, and the debug car probe's) reaches the
    // car engine through this registry.
    if #available(iOS 14.0, *) {
      CarPlaySession.engineMessenger = { CarPlayEngine.shared.messenger() }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Under the UIScene lifecycle the Flutter view runs on an implicit engine
  // created per scene. Plugins are registered here, against that engine's
  // registry, and only here — also registering in didFinishLaunching would
  // register every plugin on the same engine twice and abort in
  // registrarForPlugin:.
  func didInitializeImplicitFlutterEngine(_ engineBridge: any FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Debug builds only: the head-unit stand-in integration tests drive
    // (car_head_unit_test.dart). The plugin cannot attach it on iOS, see
    // docs/platform-specific/ios.md "Testing the car surface".
    #if DEBUG
      if #available(iOS 14.0, *),
        let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CarHeadUnitProbe")
      {
        CarHeadUnitProbe.register(with: registrar)
      }
    #endif
  }

  // No configurationForConnecting override: the Info.plist scene manifest routes
  // each connecting scene by role on its own — the window role to SceneDelegate
  // (a FlutterSceneDelegate, loading Main.storyboard) and the CarPlay role to
  // CarPlaySceneDelegate. Overriding it to build the window config by hand black-
  // screened on iOS 17.5, and calling super crashes because FlutterAppDelegate
  // does not implement this optional UIApplicationDelegate method.

  @objc func onCustomEditingAction() {
    debugPrint("onCustomEditingAction")
  }
}
