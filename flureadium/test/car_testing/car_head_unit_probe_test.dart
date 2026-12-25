import 'package:flureadium/car_testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Spelled out on purpose: this name is the contract with both native probes.
  const channel = MethodChannel('dev.mulev.flureadium/car_probe');
  const probe = CarHeadUnitProbe();
  final calls = <MethodCall>[];
  Object? reply;

  setUp(() {
    calls.clear();
    reply = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          final r = reply;
          if (r is PlatformException) throw r;
          return r;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  void expectCall(String method, [Object? arguments]) {
    expect(calls.single.method, method);
    expect(calls.single.arguments, arguments);
  }

  test('connect and disconnect send their methods without arguments', () async {
    await probe.connect();
    expectCall('connect');
    calls.clear();
    await probe.disconnect();
    expectCall('disconnect');
  });

  test('screen decodes an empty-state reply', () async {
    reply = {
      'title': null,
      'message': 'Add books to see them here',
      'tabs': <Object?>[],
    };
    expect(
      await probe.screen(),
      const CarScreen(message: 'Add books to see them here', tabs: []),
    );
    expectCall('screen');
  });

  test('screen decodes tab titles in order', () async {
    reply = {
      'title': 'Example',
      'message': null,
      'tabs': ['Continue', 'Library'],
    };
    expect(
      await probe.screen(),
      const CarScreen(title: 'Example', tabs: ['Continue', 'Library']),
    );
  });

  test('items sends the id and decodes rows', () async {
    reply = [
      {
        'id': 'genre:sci-fi',
        'title': 'Science Fiction',
        'subtitle': null,
        'playable': false,
      },
      {
        'id': 'book:dune',
        'title': 'Dune',
        'subtitle': 'Frank Herbert',
        'playable': true,
      },
    ];
    expect(await probe.items('library'), const [
      CarRow(id: 'genre:sci-fi', title: 'Science Fiction', playable: false),
      CarRow(
        id: 'book:dune',
        title: 'Dune',
        subtitle: 'Frank Herbert',
        playable: true,
      ),
    ]);
    expectCall('items', {'id': 'library'});
  });

  test('search sends the query and decodes rows', () async {
    reply = [
      {
        'id': 'book:dune',
        'title': 'Dune',
        'subtitle': 'Frank Herbert',
        'playable': true,
      },
    ];
    expect(await probe.search('dune'), const [
      CarRow(
        id: 'book:dune',
        title: 'Dune',
        subtitle: 'Frank Herbert',
        playable: true,
      ),
    ]);
    expectCall('search', {'query': 'dune'});
  });

  test('play sends the id', () async {
    await probe.play('book:dune');
    expectCall('play', {'id': 'book:dune'});
  });

  test('playback decodes its reply', () async {
    reply = {
      'playing': true,
      'positionMs': 61000,
      'title': 'Dune',
      'nowPlayingShown': true,
    };
    expect(
      await probe.playback(),
      const CarPlayback(
        playing: true,
        positionMs: 61000,
        title: 'Dune',
        nowPlayingShown: true,
      ),
    );
    expectCall('playback');
  });

  test('a native error reaches the caller unchanged', () async {
    reply = PlatformException(
      code: 'not-connected',
      message: 'Call connect() first',
    );
    await expectLater(
      probe.screen(),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'not-connected'),
      ),
    );
  });

  group('value classes', () {
    void expectValueSemantics<T>(
      T Function() make,
      List<T> variants,
      List<String> names,
    ) {
      expect(make(), make());
      expect(make().hashCode, make().hashCode);
      for (final other in variants) {
        expect(other, isNot(make()));
      }
      for (final name in names) {
        expect(make().toString(), contains(name));
      }
    }

    test('CarScreen', () {
      CarScreen make() =>
          const CarScreen(title: 't', message: 'm', tabs: ['a']);
      expectValueSemantics(
        make,
        const [
          CarScreen(title: 'x', message: 'm', tabs: ['a']),
          CarScreen(title: 't', message: 'x', tabs: ['a']),
          CarScreen(title: 't', message: 'm', tabs: ['x']),
        ],
        ['title', 'message', 'tabs'],
      );
    });

    test('CarRow', () {
      CarRow make() =>
          const CarRow(id: 'i', title: 't', subtitle: 's', playable: true);
      expectValueSemantics(
        make,
        const [
          CarRow(id: 'x', title: 't', subtitle: 's', playable: true),
          CarRow(id: 'i', title: 'x', subtitle: 's', playable: true),
          CarRow(id: 'i', title: 't', subtitle: 'x', playable: true),
          CarRow(id: 'i', title: 't', subtitle: 's', playable: false),
        ],
        ['id', 'title', 'subtitle', 'playable'],
      );
    });

    test('CarPlayback', () {
      CarPlayback make() => const CarPlayback(
        playing: true,
        positionMs: 1,
        title: 't',
        nowPlayingShown: true,
      );
      expectValueSemantics(
        make,
        const [
          CarPlayback(
            playing: false,
            positionMs: 1,
            title: 't',
            nowPlayingShown: true,
          ),
          CarPlayback(
            playing: true,
            positionMs: 2,
            title: 't',
            nowPlayingShown: true,
          ),
          CarPlayback(
            playing: true,
            positionMs: 1,
            title: 'x',
            nowPlayingShown: true,
          ),
          CarPlayback(
            playing: true,
            positionMs: 1,
            title: 't',
            nowPlayingShown: false,
          ),
        ],
        ['playing', 'positionMs', 'title', 'nowPlayingShown'],
      );
    });
  });
}
