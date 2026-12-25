/// Drives an app's car surface (Android Auto, CarPlay) from an integration
/// test, the way a head unit does.
///
/// Debug builds only: the native side exists only in debug builds of the app,
/// so in profile and release builds every call throws
/// [MissingPluginException].
///
/// On Android the probe binds the app's own media browser service with a
/// legacy `MediaBrowserCompat` client, which is how Android Auto connects.
/// Browse, search and play run through the plugin's real media session and
/// the host's car engine (`carMain`), with no fakes in between.
///
/// The car engine runs its own entrypoint. A test file run on its own is the
/// root library of the build, so it must import the app library that declares
/// the entrypoint (for example `package:my_app/main.dart`), and the host must
/// start the car engine with that library URI. Otherwise the test build has no
/// entrypoint for the car engine to find.
///
/// ```dart
/// const probe = CarHeadUnitProbe();
/// await probe.connect();
/// final screen = await waitFor(probe.screen, (s) => s.tabs.isNotEmpty);
/// await probe.disconnect();
/// ```
library;

import 'package:flutter/services.dart';

import 'src/car_testing/car_probe_readings.dart';

export 'src/car_testing/car_probe_readings.dart';
export 'src/car_testing/wait_for.dart';

/// A head-unit stand-in for integration tests. See the library docs.
class CarHeadUnitProbe {
  /// Every probe talks to the same native stand-in.
  const CarHeadUnitProbe();

  static const _channel = MethodChannel('dev.mulev.flureadium/car_probe');

  /// Connects to the app's car surface and waits for its first root result.
  ///
  /// Throws a [PlatformException] with code `connect-failed` when the car
  /// surface cannot be reached.
  Future<void> connect() => _channel.invokeMethod<void>('connect');

  /// What the car's root screen shows right now.
  Future<CarScreen> screen() async => CarScreen.fromMap(
    (await _channel.invokeMapMethod<Object?, Object?>('screen'))!,
  );

  /// The rows under the tab or node [tabOrNodeId].
  Future<List<CarRow>> items(String tabOrNodeId) =>
      _rows('items', {'id': tabOrNodeId});

  /// The rows the car's search returns for [query].
  Future<List<CarRow>> search(String query) =>
      _rows('search', {'query': query});

  /// Picks the row [id], as a tap on the head unit does. Returns once the pick
  /// is sent; poll [playback] for its effect.
  Future<void> play(String id) =>
      _channel.invokeMethod<void>('play', {'id': id});

  /// What the car's Now Playing surface reports right now.
  Future<CarPlayback> playback() async => CarPlayback.fromMap(
    (await _channel.invokeMapMethod<Object?, Object?>('playback'))!,
  );

  /// Drops the connection. Safe to call when not connected.
  Future<void> disconnect() => _channel.invokeMethod<void>('disconnect');

  Future<List<CarRow>> _rows(
    String method,
    Map<String, String> arguments,
  ) async {
    final rows = (await _channel.invokeListMethod<Map<Object?, Object?>>(
      method,
      arguments,
    ))!;
    return [for (final row in rows) CarRow.fromMap(row)];
  }
}
