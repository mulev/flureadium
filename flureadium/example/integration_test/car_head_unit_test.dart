import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:flureadium/car_testing.dart';
import 'package:flureadium/flureadium.dart';
import 'package:flureadium_example/car_stub.dart';
// Keeps `carMain` in this build. Run alone, this file is the root library, and
// the car engine finds the entrypoint in main.dart by library URI.
// ignore: unused_import
import 'package:flureadium_example/main.dart';

const _tabs = ['Continue', 'Library', 'Search'];

void _resetStub() {
  for (final file in [
    StubCarContentProvider.emptyFlag,
    StubCarContentProvider.playedLog,
  ]) {
    if (file.existsSync()) file.deleteSync();
  }
}

Future<List<String>> _played() async {
  final log = StubCarContentProvider.playedLog;
  return log.existsSync() ? await log.readAsLines() : const <String>[];
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const probe = CarHeadUnitProbe();

  group(
    'car head unit',
    () {
      // A flag left by a crashed run must not leak into this run or the next.
      setUp(_resetStub);
      tearDown(() async {
        await probe.disconnect();
        _resetStub();
        // Marks the remembered car root stale, so no later service start opens
        // on this case's outcome.
        Flureadium().refreshCarContent();
      });

      testWidgets(
        'normal library: tabs, items, search and play reach the car stub',
        (tester) async {
          await probe.connect();
          final screen = await waitFor(
            probe.screen,
            (s) => s.tabs.isNotEmpty && s.message == null,
          );
          expect(screen.tabs, _tabs);

          final library = await probe.items('library');
          expect(library.map((row) => row.id), ['genre:sci-fi', 'book:dune']);
          expect(library.map((row) => row.playable), [false, true]);

          final found = await probe.search('dune');
          expect(found.map((row) => row.id), ['book:dune']);

          await probe.play('book:dune');
          await waitFor(_played, (ids) => ids.contains('book:dune'));
        },
      );

      testWidgets(
        'empty library: the empty-state message at connect and no tabs',
        (tester) async {
          StubCarContentProvider.emptyFlag.createSync();
          await probe.connect();
          final screen = await waitFor(
            probe.screen,
            (s) =>
                s.message == StubCarContentProvider.strings.emptyRootSubtitle,
          );
          expect(screen.tabs, isEmpty);
          if (Platform.isAndroid) expect(screen.title, isNull);
        },
      );

      testWidgets(
        'library fills: refreshCarContent brings the tabs without a reconnect',
        (tester) async {
          StubCarContentProvider.emptyFlag.createSync();
          await probe.connect();
          await waitFor(probe.screen, (s) => s.message != null);

          StubCarContentProvider.emptyFlag.deleteSync();
          Flureadium().refreshCarContent();

          final screen = await waitFor(
            probe.screen,
            (s) => s.tabs.isNotEmpty && s.message == null,
          );
          expect(screen.tabs, _tabs);
        },
      );
    },
    skip: Platform.isIOS ? 'iOS car probe lands in Phase 14' : false,
  );
}
