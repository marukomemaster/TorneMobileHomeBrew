/// Playback speed policy tests (plan 86, plan 85 item 7).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/ui/player_speed_policy.dart';

void main() {
  group('playbackSpeeds', () {
    test('contains normal speed and is ascending', () {
      expect(playbackSpeeds, contains(1.0));
      final sorted = [...playbackSpeeds]..sort();
      expect(playbackSpeeds, sorted);
    });

    test('covers the official fast-playback range within 2x', () {
      expect(playbackSpeeds, containsAll(<double>[1.5, 2.0]));
      expect(playbackSpeeds.every((r) => r > 0 && r <= 2.0), isTrue);
    });
  });

  group('canChangePlaybackSpeed', () {
    test('recordings yes, live no', () {
      expect(canChangePlaybackSpeed(live: false), isTrue);
      expect(canChangePlaybackSpeed(live: true), isFalse);
    });
  });

  group('nextPlaybackSpeed', () {
    test('advances through the offered rates in order', () {
      expect(nextPlaybackSpeed(1.0), 1.25);
      expect(nextPlaybackSpeed(1.25), 1.5);
      expect(nextPlaybackSpeed(1.5), 2.0);
    });

    test('wraps from the fastest back to normal speed', () {
      expect(nextPlaybackSpeed(2.0), 1.0);
    });

    test('a full cycle visits every offered rate once', () {
      final visited = <double>{};
      var rate = 1.0;
      for (var i = 0; i < playbackSpeeds.length; i++) {
        rate = nextPlaybackSpeed(rate);
        visited.add(rate);
      }
      expect(visited, playbackSpeeds.toSet());
      expect(rate, 1.0);
    });

    test('an unlisted rate restarts the cycle at normal speed', () {
      expect(nextPlaybackSpeed(1.75), 1.0);
      expect(nextPlaybackSpeed(0.5), 1.0);
    });
  });

  group('playbackSpeedLabel', () {
    test('drops trailing zeros', () {
      expect(playbackSpeedLabel(1.0), '1倍');
      expect(playbackSpeedLabel(2.0), '2倍');
      expect(playbackSpeedLabel(1.5), '1.5倍');
      expect(playbackSpeedLabel(1.25), '1.25倍');
    });
  });
}
