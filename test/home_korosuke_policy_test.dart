/// Korosuke's word on the torne-style home (owner
/// request 2026-12-02): the pure policy — which lines
/// the bubble can say, in which order, and the two
/// reductions behind the facts (the latest check's
/// reservation, today's remaining reservations).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/home_korosuke_policy.dart';

/// A JST instant on 2026-12-02 at [hour]:[minute].
DateTime _at(int hour, [int minute = 0]) => DateTime.parse(
  '2026-12-02T${hour.toString().padLeft(2, '0')}:'
  '${minute.toString().padLeft(2, '0')}:00+09:00',
);

RecordSchedule _schedule(String id, DateTime start, {String? title}) {
  return RecordSchedule(
    id: id,
    start: start,
    durationSeconds: 1800,
    conditionId: '1',
    channel: const ScheduleChannel(
      broadcastingType: 2,
      channelType: 0,
      serviceId: 1,
    ),
    desiredQualityMode: 100,
    desiredMatchingId: '0x0,0x0,0x0,0x0',
    reservationCreatorId: '2000',
    priorityFlag: 0,
    recordDestinationId: 'HDD',
    title: title,
  );
}

KorosukeLogLine _line(
  DateTime at, {
  String regName = 'nasne',
  bool created = false,
  bool autoPick = false,
  String title = '',
}) {
  return KorosukeLogLine(
    at: at,
    regName: regName,
    createdReservation: created,
    byAutoPick: autoPick,
    title: title,
  );
}

void main() {
  group('korosukeLines', () {
    test('all facts give all lines in priority order', () {
      final lines = korosukeLines(
        KorosukeFacts(
          autoRecordedTitle: 'ドキュメント72時間',
          todayScheduleCount: 3,
          nextScheduleStart: _at(21),
          nextScheduleTitle: 'ニュースウォッチ9',
          unwatchedCount: 5,
          hddFreePercent: 8,
        ),
        _at(13),
      );
      expect(lines, [
        'おまかせで『ドキュメント72時間』を予約しといたナリ',
        '今日の予約は 3 件ナリ。次は 21:00 から『ニュースウォッチ9』ナリよ',
        'まだ見てない録画が 5 件あるナリ',
        'HDD の空きが少なくなってきたナリ（残り 8%）',
        'こんにちはナリ。気になる番組は番組表で探すナリ',
      ]);
    });

    test('an auto pick reservation names the auto pick', () {
      final lines = korosukeLines(
        const KorosukeFacts(
          autoRecordedTitle: '静かな午後',
          autoRecordedByAutoPick: true,
        ),
        _at(13),
      );
      expect(lines.first, 'おまかせ自動録画で『静かな午後』を予約しといたナリ');
    });

    test('a blank auto record title drops the line', () {
      final lines = korosukeLines(
        const KorosukeFacts(autoRecordedTitle: '  '),
        _at(13),
      );
      expect(lines, hasLength(1)); // the greeting only
    });

    test('today without a next title omits the title', () {
      final lines = korosukeLines(
        KorosukeFacts(todayScheduleCount: 2, nextScheduleStart: _at(19, 30)),
        _at(13),
      );
      expect(lines.first, '今日の予約は 2 件ナリ。次は 19:30 からナリよ');
    });

    test('today without a next start is the count alone', () {
      final lines = korosukeLines(
        const KorosukeFacts(todayScheduleCount: 1),
        _at(13),
      );
      expect(lines.first, '今日の予約は 1 件ナリ');
    });

    test('zero or unknown unwatched drops the line', () {
      expect(
        korosukeLines(const KorosukeFacts(unwatchedCount: 0), _at(13)),
        hasLength(1),
      );
      expect(korosukeLines(const KorosukeFacts(), _at(13)), hasLength(1));
    });

    test('the disk line is at 10% and gone at 11%', () {
      expect(
        korosukeLines(const KorosukeFacts(hddFreePercent: 10), _at(13)),
        contains('HDD の空きが少なくなってきたナリ（残り 10%）'),
      );
      expect(
        korosukeLines(const KorosukeFacts(hddFreePercent: 11), _at(13)),
        hasLength(1),
      );
    });

    test('no facts is the greeting alone', () {
      expect(korosukeLines(const KorosukeFacts(), _at(8)), [
        'おはようナリ。今日の番組、チェックしたナリ？',
      ]);
    });
  });

  group('korosukeGreeting', () {
    test('the bands turn at 5, 11 and 18 JST', () {
      expect(korosukeGreeting(_at(4, 59)), startsWith('こんばんはナリ'));
      expect(korosukeGreeting(_at(5)), startsWith('おはようナリ'));
      expect(korosukeGreeting(_at(10, 59)), startsWith('おはようナリ'));
      expect(korosukeGreeting(_at(11)), startsWith('こんにちはナリ'));
      expect(korosukeGreeting(_at(17, 59)), startsWith('こんにちはナリ'));
      expect(korosukeGreeting(_at(18)), startsWith('こんばんはナリ'));
      expect(korosukeGreeting(_at(0)), startsWith('こんばんはナリ'));
    });
  });

  group('korosukeTodaySchedules', () {
    test('counts only what starts later today (JST)', () {
      final now = _at(13);
      final result = korosukeTodaySchedules([
        _schedule('past', _at(9), title: '朝の番組'),
        _schedule('next', _at(21), title: 'ニュースウォッチ9'),
        _schedule('later', _at(23, 30), title: '深夜番組'),
        _schedule('tomorrow', DateTime.parse('2026-12-03T00:30:00+09:00')),
        // In progress: started before now, ends after —
        // not これから, so not counted.
        _schedule('onair', _at(12), title: '放送中'),
      ], now);
      expect(result.count, 2);
      expect(result.nextStart, _at(21));
      expect(result.nextTitle, 'ニュースウォッチ9');
    });

    test('an unordered list still finds the earliest', () {
      final result = korosukeTodaySchedules([
        _schedule('b', _at(22), title: 'B'),
        _schedule('a', _at(19), title: 'A'),
      ], _at(13));
      expect(result.nextStart, _at(19));
      expect(result.nextTitle, 'A');
    });

    test('nothing left today is a zero count', () {
      final result = korosukeTodaySchedules([
        _schedule('past', _at(9)),
      ], _at(13));
      expect(result.count, 0);
      expect(result.nextStart, isNull);
    });
  });

  group('korosukeLatestCheckReservation', () {
    test('the newest batch reservation is picked', () {
      final now = _at(13);
      final lines = [
        _line(_at(12), created: true, title: 'ドキュメント72時間'),
        _line(_at(12)), // the same check's other line
        _line(_at(8), created: true, title: '古い予約'),
      ];
      final found = korosukeLatestCheckReservation(
        lines,
        regName: 'nasne',
        now: now,
      );
      expect(found?.title, 'ドキュメント72時間');
      expect(found?.byAutoPick, isFalse);
    });

    test('a newer batch that reserved nothing shadows an older one', () {
      final lines = [
        _line(_at(12)), // a conflict-only check
        _line(_at(8), created: true, title: '古い予約'),
      ];
      expect(
        korosukeLatestCheckReservation(lines, regName: 'nasne', now: _at(13)),
        isNull,
      );
    });

    test('another unit\'s newer batch does not shadow this unit\'s', () {
      final lines = [
        _line(_at(12), regName: 'nasne2'),
        _line(_at(8), created: true, title: 'この本体の予約'),
      ];
      final found = korosukeLatestCheckReservation(
        lines,
        regName: 'nasne',
        now: _at(13),
      );
      expect(found?.title, 'この本体の予約');
    });

    test('a batch older than the window is stale', () {
      final lines = [_line(_at(12), created: true, title: '昨日の予約')];
      expect(
        korosukeLatestCheckReservation(
          lines,
          regName: 'nasne',
          now: DateTime.parse('2026-12-03T12:00:01+09:00'),
        ),
        isNull,
      );
      // Exactly at the window's edge it still counts.
      expect(
        korosukeLatestCheckReservation(
          lines,
          regName: 'nasne',
          now: DateTime.parse('2026-12-03T12:00:00+09:00'),
        )?.title,
        '昨日の予約',
      );
    });

    test('an auto pick reservation carries its flag', () {
      final lines = [
        _line(_at(12), created: true, autoPick: true, title: '自動の予約'),
      ];
      final found = korosukeLatestCheckReservation(
        lines,
        regName: 'nasne',
        now: _at(13),
      );
      expect(found?.byAutoPick, isTrue);
    });

    test('an untitled reservation is skipped for a titled one', () {
      final lines = [
        _line(_at(12), created: true),
        _line(_at(12), created: true, title: 'タイトル付き'),
      ];
      expect(
        korosukeLatestCheckReservation(
          lines,
          regName: 'nasne',
          now: _at(13),
        )?.title,
        'タイトル付き',
      );
    });

    test('no lines is null', () {
      expect(
        korosukeLatestCheckReservation(
          const [],
          regName: 'nasne',
          now: _at(13),
        ),
        isNull,
      );
    });
  });
}
