import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flureadium_platform_interface/flureadium_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(carLibraryHintChannel, (call) async {
          calls.add(call);
          return null;
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(carLibraryHintChannel, null);
  });

  test('on Android, sends the hint to the media service', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    await reportCarLibraryEmpty(true);
    await reportCarLibraryEmpty(false);

    expect(calls.map((c) => (c.method, c.arguments)), [
      ('setLibraryEmpty', true),
      ('setLibraryEmpty', false),
    ]);
  });

  test('on iOS, sends nothing: CarPlay rebuilds its root live', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

    await reportCarLibraryEmpty(true);

    expect(calls, isEmpty);
  });
}
