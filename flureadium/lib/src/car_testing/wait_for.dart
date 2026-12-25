import 'dart:async';

/// Calls [read] until [until] accepts its value, then returns that value.
///
/// Reads once every [interval]. When [timeout] passes without an accepted
/// value, it throws a [TimeoutException] whose message ends with the last
/// value read, so a failed wait says what the car showed instead. An error
/// thrown by [read] propagates at once.
Future<T> waitFor<T>(
  Future<T> Function() read,
  bool Function(T value) until, {
  Duration timeout = const Duration(seconds: 30),
  Duration interval = const Duration(milliseconds: 250),
}) async {
  final elapsed = Stopwatch()..start();
  while (true) {
    final value = await read();
    if (until(value)) return value;
    if (elapsed.elapsed >= timeout) {
      throw TimeoutException('waitFor gave up; last value: $value', timeout);
    }
    await Future<void>.delayed(interval);
  }
}
