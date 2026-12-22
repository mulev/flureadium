import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'car_browse_node.dart';
import 'car_tab.dart';

/// The contract a host app implements to answer a car head unit's browse,
/// search, and playback requests.
///
/// flureadium never constructs a provider; the host registers one via
/// `Flureadium.registerCarContentProvider`. Every method is async because the
/// car callbacks may run before any UI is alive (cold launch) and the host
/// answers from its own library store.
abstract class CarContentProvider {
  /// The root tabs, e.g. Continue · Library · Search.
  Future<List<CarTab>> rootTabs();

  /// The rows nested under [nodeId] (a tab id or a container node id).
  Future<List<CarBrowseNode>> children(String nodeId);

  /// The rows matching [query] across the host's library.
  Future<List<CarBrowseNode>> search(String query);

  /// Starts playback for [nodeId]; the host decides audiobook vs read-aloud.
  Future<void> play(String nodeId);

  /// The chapters of the currently playing publication, if any.
  Future<List<CarBrowseNode>> nowPlayingChapters();

  /// Records a bookmark at the current playback position; the host decides
  /// where it is stored and may no-op when the active content isn't bookmarkable.
  Future<void> addBookmark();

  /// Advances playback speed to the host's next preset and persists the choice.
  Future<void> cycleSpeed();
}

/// The channel [reportCarLibraryEmpty] writes to. Exposed for tests.
@visibleForTesting
const carLibraryHintChannel = MethodChannel('dev.mulev.flureadium/car_library');

/// Tells the Android media service whether the host library holds anything the
/// car could play.
///
/// Android Auto picks its first screen when it connects, before the car engine
/// can answer, so the service opens on the empty-library message only when it
/// already knows the library is empty. A library change otherwise leaves it
/// unsure. Call this after each library change, and once at startup, with a
/// cheap answer (a row count, not the full car root). Pass `false` when unsure.
///
/// Does nothing off Android: CarPlay rebuilds its root live. Web, where
/// `defaultTargetPlatform` follows the browser, has no car at all.
Future<void> reportCarLibraryEmpty(bool isEmpty) async {
  if (!carLibraryHintApplies()) return;
  await carLibraryHintChannel.invokeMethod<void>('setLibraryEmpty', isEmpty);
}

/// Whether [reportCarLibraryEmpty] reaches a media service. Exposed for tests,
/// because a VM test cannot flip the compile-time `kIsWeb`.
@visibleForTesting
bool carLibraryHintApplies({bool isWeb = kIsWeb, TargetPlatform? platform}) =>
    !isWeb && (platform ?? defaultTargetPlatform) == TargetPlatform.android;
