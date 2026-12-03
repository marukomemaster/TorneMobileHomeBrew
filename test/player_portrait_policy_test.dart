/// The portrait live layout's decisions (owner request
/// 2026-12-03): where the layout is offered at all, which
/// programme follows the one on air, and the wording of
/// the progress block and the buffer controls — the
/// parts that can be settled without a player.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/player_portrait_policy.dart';

EpgEvent _event(int id, int startMinute, int durationMinutes, {String? title}) {
  final start = DateTime.utc(2026, 12, 3, 1, 0).add(Duration(minutes: startMinute));
  return EpgEvent(
    eventId: id,
    start: start,
    duration: Duration(minutes: durationMinutes),
    title: title ?? '番組$id',
  );
}

void main() {
  group('portrait live layout gate', () {
    test('offers the layout only for Android standard live portrait', () {
      expect(
        usePortraitLiveLayout(
          live: true,
          tvVariant: false,
          isAndroid: true,
          portrait: true,
        ),
        isTrue,
      );
      // Recorded playback keeps its screen.
      expect(
        usePortraitLiveLayout(
          live: false,
          tvVariant: false,
          isAndroid: true,
          portrait: true,
        ),
        isFalse,
      );
      // The TV variant keeps its full-bleed picture.
      expect(
        usePortraitLiveLayout(
          live: true,
          tvVariant: true,
          isAndroid: true,
          portrait: true,
        ),
        isFalse,
      );
      // iOS and the desktops keep theirs.
      expect(
        usePortraitLiveLayout(
          live: true,
          tvVariant: false,
          isAndroid: false,
          portrait: true,
        ),
        isFalse,
      );
      // Sideways returns to the classic picture.
      expect(
        usePortraitLiveLayout(
          live: true,
          tvVariant: false,
          isAndroid: true,
          portrait: false,
        ),
        isFalse,
      );
    });
  });

  group('next live event', () {
    test('picks the back-to-back follower', () {
      final current = _event(1, 0, 30);
      final events = [_event(3, 60, 30), current, _event(2, 30, 30)];
      expect(nextLiveEvent(events, current)?.eventId, 2);
    });

    test('bridges a gap to the earliest later event', () {
      final current = _event(1, 0, 30);
      final events = [current, _event(2, 45, 30), _event(3, 90, 30)];
      expect(nextLiveEvent(events, current)?.eventId, 2);
    });

    test('answers null when nothing follows', () {
      final current = _event(1, 0, 30);
      expect(nextLiveEvent([current], current), isNull);
      expect(nextLiveEvent([_event(0, -60, 30), current], current), isNull);
    });
  });

  group('programme progress and remaining', () {
    final start = DateTime.utc(2026, 12, 3, 1, 55);
    final end = DateTime.utc(2026, 12, 3, 2, 25);

    test('progress is the elapsed fraction, clamped', () {
      expect(
        liveProgrammeProgress(
          start: start,
          end: end,
          now: DateTime.utc(2026, 12, 3, 2, 10),
        ),
        0.5,
      );
      expect(
        liveProgrammeProgress(
          start: start,
          end: end,
          now: DateTime.utc(2026, 12, 3, 1, 50),
        ),
        0,
      );
      expect(
        liveProgrammeProgress(
          start: start,
          end: end,
          now: DateTime.utc(2026, 12, 3, 2, 30),
        ),
        1,
      );
    });

    test('remaining rounds to the nearest minute', () {
      expect(
        liveProgrammeRemainingLabel(
          end: end,
          now: DateTime.utc(2026, 12, 3, 2, 5),
        ),
        '残り 20分',
      );
      expect(
        liveProgrammeRemainingLabel(
          end: end,
          now: DateTime.utc(2026, 12, 3, 2, 24, 50),
        ),
        '残り 1分',
      );
      expect(
        liveProgrammeRemainingLabel(
          end: end,
          now: DateTime.utc(2026, 12, 3, 2, 26),
        ),
        '残り 0分',
      );
    });
  });

  group('buffer wording', () {
    test('the chip shows whole seconds, never negative', () {
      expect(liveBufferChipLabel(const Duration(seconds: 1)), 'バッファ: 1秒');
      expect(liveBufferChipLabel(Duration.zero), 'バッファ: 0秒');
      expect(liveBufferChipLabel(const Duration(seconds: -3)), 'バッファ: 0秒');
    });

    test('the button names the standing choice', () {
      expect(liveBufferButtonLabel(playbackBufferStandardSeconds), 'バッファ: 標準');
      expect(liveBufferButtonLabel(30), 'バッファ: 30秒');
      expect(liveBufferButtonLabel(120), 'バッファ: 120秒');
    });

    test('a press cycles the choices and wraps to standard', () {
      expect(nextLiveBufferSeconds(0), 30);
      expect(nextLiveBufferSeconds(30), 60);
      expect(nextLiveBufferSeconds(60), 120);
      expect(nextLiveBufferSeconds(120), 0);
      expect(nextLiveBufferSeconds(45), 0);
    });
  });

  group('programme from guide events', () {
    test('carries the detail fields and the follower', () {
      const channel = Channel(
        broadcastingType: 2,
        networkId: 1,
        transportStreamId: 1,
        serviceId: 100,
        serviceType: 1,
        channelNumber: 61,
        serviceName: 'HTB1',
      );
      final current = EpgEvent(
        eventId: 1,
        start: DateTime.utc(2026, 12, 3, 1, 55),
        duration: const Duration(minutes: 30),
        title: '今の番組',
        shortText: '概要テキスト',
        description: '番組内容テキスト',
        cast: '出演者テキスト',
        genreLevel1: 5,
      );
      final programme = PlayerLiveProgramme.fromEvents(
        channel: channel,
        current: current,
        next: EpgEvent(
          eventId: 2,
          start: current.end,
          duration: const Duration(minutes: 5),
          title: '次の番組',
        ),
      );
      expect(programme.title, '今の番組');
      expect(programme.end, current.end);
      expect(programme.shortText, '概要テキスト');
      expect(programme.description, '番組内容テキスト');
      expect(programme.cast, '出演者テキスト');
      expect(programme.genreLabel, 'バラエティ');
      expect(programme.channelNumber, 61);
      expect(programme.serviceId, 100);
      expect(programme.hasNext, isTrue);
      expect(programme.nextTitle, '次の番組');
    });
  });
}
