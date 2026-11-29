/// Live channel menu policy tests (owner request
/// 2026-11-29): which actions the TV視聴 channel menu
/// offers — 視聴する always, 録画 only for a programme
/// on air on a guide-resolvable channel.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/ui/live_menu_policy.dart';

void main() {
  final now = DateTime(2026, 11, 29, 12, 0);
  final start = DateTime(2026, 11, 29, 11, 30);
  final end = DateTime(2026, 11, 29, 12, 30);

  group('liveMenuActions', () {
    test('an on-air programme on a resolvable channel offers both', () {
      expect(
        liveMenuActions(
          programStart: start,
          programEnd: end,
          now: now,
          canRecord: true,
        ),
        [LiveMenuAction.watch, LiveMenuAction.record],
      );
    });

    test('a programme that has not started offers no record', () {
      expect(
        liveMenuActions(
          programStart: DateTime(2026, 11, 29, 13, 0),
          programEnd: DateTime(2026, 11, 29, 13, 30),
          now: now,
          canRecord: true,
        ),
        [LiveMenuAction.watch],
      );
    });

    test('a programme that has ended offers no record', () {
      expect(
        liveMenuActions(
          programStart: DateTime(2026, 11, 29, 10, 30),
          programEnd: DateTime(2026, 11, 29, 11, 30),
          now: now,
          canRecord: true,
        ),
        [LiveMenuAction.watch],
      );
    });

    test('the end instant itself is no longer on air', () {
      expect(
        liveMenuActions(
          programStart: start,
          programEnd: now,
          now: now,
          canRecord: true,
        ),
        [LiveMenuAction.watch],
      );
    });

    test('the start instant itself is on air', () {
      expect(
        liveMenuActions(
          programStart: now,
          programEnd: end,
          now: now,
          canRecord: true,
        ),
        [LiveMenuAction.watch, LiveMenuAction.record],
      );
    });

    test('a channel the guide cannot resolve offers no record', () {
      expect(
        liveMenuActions(
          programStart: start,
          programEnd: end,
          now: now,
          canRecord: false,
        ),
        [LiveMenuAction.watch],
      );
    });

    test('a listing without programme times offers no record', () {
      expect(
        liveMenuActions(
          programStart: null,
          programEnd: null,
          now: now,
          canRecord: true,
        ),
        [LiveMenuAction.watch],
      );
      expect(
        liveMenuActions(
          programStart: start,
          programEnd: null,
          now: now,
          canRecord: true,
        ),
        [LiveMenuAction.watch],
      );
    });
  });
}
