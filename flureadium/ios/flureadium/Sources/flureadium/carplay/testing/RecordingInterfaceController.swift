#if DEBUG
import CarPlay

/// Stands in for `CPInterfaceController`, which has no initializer outside a
/// live CarPlay scene. It records every call a `CarTemplateRenderer` makes on it.
@available(iOS 14.0, *)
final class RecordingInterfaceController {
  private(set) var root: CPTemplate?
  private(set) var rootChanges = 0
  private(set) var pushed: [CPTemplate] = []
  private(set) var nowPlayingShown = false
  /// Called after each root change with the running count.
  var onRootChange: ((Int) -> Void)?

  /// A renderer whose interface-controller calls land here.
  func renderer(
    bridge: CarPlayContentBridging,
    fallbackStrings: CarContentStrings,
    isKeyboardAvailable: @escaping () -> Bool
  ) -> CarTemplateRenderer {
    CarTemplateRenderer(
      bridge: bridge, fallbackStrings: fallbackStrings,
      setRoot: { [weak self] in self?.setRoot($0) },
      push: { [weak self] in self?.pushed.append($0) },
      isKeyboardAvailable: isKeyboardAvailable,
      showNowPlaying: { [weak self] in self?.nowPlayingShown = true },
      rootTitle: CarTemplateRenderer.appDisplayName)
  }

  /// Like `setRootTemplate`, a new root replaces the whole stack.
  private func setRoot(_ template: CPTemplate) {
    root = template
    pushed = []
    rootChanges += 1
    onRootChange?(rootChanges)
  }
}
#endif
