import 'dart:async';

import 'package:flureadium/car_testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('returns the first accepted value', () async {
    var reads = 0;
    final value = await waitFor(
      () async => ++reads,
      (n) => n == 3,
      interval: const Duration(milliseconds: 1),
    );
    expect(value, 3);
    expect(reads, 3);
  });

  test('times out with the last value read', () async {
    var reads = 0;
    final error = await waitFor(
      () async => ++reads,
      (_) => false,
      timeout: const Duration(milliseconds: 20),
      interval: const Duration(milliseconds: 1),
    ).then<Object?>((_) => null, onError: (Object e) => e);
    expect(error, isA<TimeoutException>());
    error as TimeoutException;
    expect(error.message, endsWith('last value: $reads'));
    expect(error.duration, const Duration(milliseconds: 20));
  });

  test('a failing read propagates at once', () async {
    var reads = 0;
    await expectLater(
      waitFor<int>(() async {
        reads++;
        throw StateError('boom');
      }, (_) => true),
      throwsA(isA<StateError>()),
    );
    expect(reads, 1);
  });
}
