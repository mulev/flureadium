import 'package:flutter/foundation.dart';

/// The car's root screen, as a head unit sees it.
@immutable
class CarScreen {
  /// Creates a reading. [tabs] are tab titles, in order.
  const CarScreen({this.title, this.message, required this.tabs});

  /// Decodes the probe channel's `screen` reply.
  factory CarScreen.fromMap(Map<Object?, Object?> map) => CarScreen(
    title: map['title'] as String?,
    message: map['message'] as String?,
    tabs: (map['tabs']! as List<Object?>).cast<String>(),
  );

  /// The root's title. Always null on Android, where Android Auto draws no
  /// title supplied by the app.
  final String? title;

  /// The empty-state message the car shows instead of a browse list, or null.
  /// On Android this is the session's error message, which Android Auto shows
  /// full screen.
  final String? message;

  /// The root's tab titles, in order. Empty when the root has no tabs.
  final List<String> tabs;

  @override
  bool operator ==(Object other) =>
      other is CarScreen &&
      other.title == title &&
      other.message == message &&
      listEquals(other.tabs, tabs);

  @override
  int get hashCode => Object.hash(title, message, Object.hashAll(tabs));

  @override
  String toString() =>
      'CarScreen(title: $title, message: $message, tabs: $tabs)';
}

/// One browse or search row on the car's screen.
@immutable
class CarRow {
  /// Creates a row reading.
  const CarRow({
    required this.id,
    required this.title,
    this.subtitle,
    required this.playable,
  });

  /// Decodes one row of an `items` or `search` reply.
  factory CarRow.fromMap(Map<Object?, Object?> map) => CarRow(
    id: map['id']! as String,
    title: map['title']! as String,
    subtitle: map['subtitle'] as String?,
    playable: map['playable']! as bool,
  );

  /// The node id the host's provider gave this row.
  final String id;

  /// The row's title.
  final String title;

  /// The row's second line, or null.
  final String? subtitle;

  /// Whether picking the row starts playback instead of opening a list.
  final bool playable;

  @override
  bool operator ==(Object other) =>
      other is CarRow &&
      other.id == id &&
      other.title == title &&
      other.subtitle == subtitle &&
      other.playable == playable;

  @override
  int get hashCode => Object.hash(id, title, subtitle, playable);

  @override
  String toString() =>
      'CarRow(id: $id, title: $title, subtitle: $subtitle, playable: $playable)';
}

/// The car's Now Playing state.
@immutable
class CarPlayback {
  /// Creates a playback reading.
  const CarPlayback({
    required this.playing,
    required this.positionMs,
    this.title,
    required this.nowPlayingShown,
  });

  /// Decodes the probe channel's `playback` reply.
  factory CarPlayback.fromMap(Map<Object?, Object?> map) => CarPlayback(
    playing: map['playing']! as bool,
    positionMs: map['positionMs']! as int,
    title: map['title'] as String?,
    nowPlayingShown: map['nowPlayingShown']! as bool,
  );

  /// Whether the car reports playback as running.
  final bool playing;

  /// The position the car shows, in milliseconds.
  final int positionMs;

  /// The title of the item playing, or null.
  final String? title;

  /// Whether the car's Now Playing view has something to show. On Android
  /// this is true when the session has a titled item that is playing, paused
  /// or buffering.
  final bool nowPlayingShown;

  @override
  bool operator ==(Object other) =>
      other is CarPlayback &&
      other.playing == playing &&
      other.positionMs == positionMs &&
      other.title == title &&
      other.nowPlayingShown == nowPlayingShown;

  @override
  int get hashCode => Object.hash(playing, positionMs, title, nowPlayingShown);

  @override
  String toString() =>
      'CarPlayback(playing: $playing, positionMs: $positionMs, '
      'title: $title, nowPlayingShown: $nowPlayingShown)';
}
