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

RecordSchedule _schedule(
  String id,
  DateTime start, {
  String? title,
  int serviceId = 1,
  int broadcastingType = 2,
}) {
  return RecordSchedule(
    id: id,
    start: start,
    durationSeconds: 1800,
    conditionId: '1',
    channel: ScheduleChannel(
      broadcastingType: broadcastingType,
      channelType: 0,
      serviceId: serviceId,
    ),
    desiredQualityMode: 100,
    desiredMatchingId: '0x0,0x0,0x0,0x0',
    reservationCreatorId: '2000',
    priorityFlag: 0,
    recordDestinationId: 'HDD',
    title: title,
  );
}

Channel _channel(int serviceId, {int broadcastingType = 2}) {
  return Channel(
    broadcastingType: broadcastingType,
    networkId: 1,
    transportStreamId: serviceId * 10,
    serviceId: serviceId,
    serviceType: 1,
    channelNumber: serviceId,
    serviceName: 'チャンネル$serviceId',
  );
}

EpgEvent _event(
  int id,
  DateTime start, {
  String? title,
  String? shortText,
  String? description,
  String? cast,
  String? extendedText,
}) {
  return EpgEvent(
    eventId: id,
    start: start,
    duration: const Duration(minutes: 30),
    title: title,
    shortText: shortText,
    description: description,
    cast: cast,
    extendedText: extendedText,
  );
}

EpgGuide _guide(int broadcastingType, Map<int, List<EpgEvent>> byService) {
  return EpgGuide(
    broadcastingType: broadcastingType,
    services: [
      for (final entry in byService.entries)
        EpgServiceGuide(
          channel: _channel(entry.key, broadcastingType: broadcastingType),
          events: entry.value,
        ),
    ],
  );
}

RecordedTitle _recorded(
  String id, {
  String? description,
  String? longDescription,
}) {
  return RecordedTitle(
    id: id,
    title: '録画$id',
    description: description,
    longDescription: longDescription,
  );
}

KorosukeLogLine _line(
  DateTime at, {
  String regName = 'nasne',
  bool created = false,
  bool autoPick = false,
  String title = '',
  bool conflict = false,
}) {
  return KorosukeLogLine(
    at: at,
    regName: regName,
    createdReservation: created,
    byAutoPick: autoPick,
    title: title,
    sawConflict: conflict,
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

    test('a conflict count speaks right after the check reservation', () {
      final lines = korosukeLines(
        const KorosukeFacts(
          autoRecordedTitle: 'ドキュメント72時間',
          autoRecordConflictCount: 2,
        ),
        _at(13),
      );
      expect(lines, [
        'おまかせで『ドキュメント72時間』を予約しといたナリ',
        'おまかせ録画で 2 件、競合で見送ったナリ',
        'こんにちはナリ。気になる番組は番組表で探すナリ',
      ]);
    });

    test('a conflict count speaks on its own too', () {
      final lines = korosukeLines(
        const KorosukeFacts(autoRecordConflictCount: 1),
        _at(13),
      );
      expect(lines.first, 'おまかせ録画で 1 件、競合で見送ったナリ');
    });

    test('zero or unknown conflicts drop the line', () {
      expect(
        korosukeLines(
          const KorosukeFacts(autoRecordConflictCount: 0),
          _at(13),
        ),
        hasLength(1),
      );
      expect(korosukeLines(const KorosukeFacts(), _at(13)), hasLength(1));
    });
  });

  group('korosukeLatestCheckConflictCount', () {
    test('counts the newest batch conflicts', () {
      final lines = [
        _line(_at(12), conflict: true, title: '見送った番組１'),
        _line(_at(12), created: true, title: '予約した番組'),
        _line(_at(12), conflict: true, title: '見送った番組２'),
        _line(_at(8), conflict: true, title: '古い見送り'),
      ];
      expect(
        korosukeLatestCheckConflictCount(lines, regName: 'nasne', now: _at(13)),
        2,
      );
    });

    test('a newer batch without conflicts shadows an older one', () {
      final lines = [
        _line(_at(12), created: true, title: '予約した番組'),
        _line(_at(8), conflict: true, title: '古い見送り'),
      ];
      expect(
        korosukeLatestCheckConflictCount(lines, regName: 'nasne', now: _at(13)),
        0,
      );
    });

    test('another unit\'s batch does not count', () {
      final lines = [
        _line(_at(12), regName: 'nasne2', conflict: true),
        _line(_at(11), conflict: true),
      ];
      expect(
        korosukeLatestCheckConflictCount(lines, regName: 'nasne', now: _at(13)),
        1,
      );
      expect(
        korosukeLatestCheckConflictCount(
          lines,
          regName: 'nasne2',
          now: _at(13),
        ),
        1,
      );
    });

    test('a batch older than the window is stale', () {
      final lines = [_line(_at(12), conflict: true)];
      expect(
        korosukeLatestCheckConflictCount(
          lines,
          regName: 'nasne',
          now: DateTime.parse('2026-12-03T12:00:01+09:00'),
        ),
        isNull,
      );
      // Exactly at the window's edge it still counts.
      expect(
        korosukeLatestCheckConflictCount(
          lines,
          regName: 'nasne',
          now: DateTime.parse('2026-12-03T12:00:00+09:00'),
        ),
        1,
      );
    });

    test('no lines is null', () {
      expect(
        korosukeLatestCheckConflictCount(
          const [],
          regName: 'nasne',
          now: _at(13),
        ),
        isNull,
      );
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

  group('korosukeHasNewProgrammeMarker', () {
    test('bracketed 新 in any bracket pair counts', () {
      expect(korosukeHasNewProgrammeMarker('[新]ドラマ「新しい朝」'), isTrue);
      expect(korosukeHasNewProgrammeMarker('【新】バラエティ'), isTrue);
      expect(korosukeHasNewProgrammeMarker('［新］特番'), isTrue);
    });

    test('first episode / first part counts, either digit width', () {
      expect(korosukeHasNewProgrammeMarker('ドラマ 第1話'), isTrue);
      expect(korosukeHasNewProgrammeMarker('ドラマ 第１話'), isTrue);
      expect(korosukeHasNewProgrammeMarker('特番 第1回'), isTrue);
      expect(korosukeHasNewProgrammeMarker('特番 第１回'), isTrue);
    });

    test('later episodes and plain titles do not count', () {
      expect(korosukeHasNewProgrammeMarker('ドラマ 第2話'), isFalse);
      expect(korosukeHasNewProgrammeMarker('ニュースウォッチ9'), isFalse);
      // The stricter set: 初回 alone (a rerun's first
      // showing) is not a premiere for the bubble.
      expect(korosukeHasNewProgrammeMarker('映画 [初回放送]'), isFalse);
    });
  });

  group('korosukeNewProgramme', () {
    test('the earliest premiere within 24 hours is picked', () {
      final guides = [
        _guide(2, {
          1: [
            _event(1, _at(21), title: '[新]夜のドラマ'),
            _event(2, _at(19), title: '[新]夕方のドラマ'),
            _event(3, _at(20), title: '普通の番組'),
          ],
        }),
      ];
      final found = korosukeNewProgramme(guides, const [], _at(13));
      expect(found?.start, _at(19));
      expect(found?.title, '[新]夕方のドラマ');
    });

    test('a premiere on another band can be the earliest', () {
      final guides = [
        _guide(2, {
          1: [_event(1, _at(21), title: '[新]地デジのドラマ')],
        }),
        _guide(3, {
          101: [_event(2, _at(18), title: '【新】BSのドラマ')],
        }),
      ];
      final found = korosukeNewProgramme(guides, const [], _at(13));
      expect(found?.title, '【新】BSのドラマ');
    });

    test('past and beyond-window premieres are out', () {
      final guides = [
        _guide(2, {
          1: [
            _event(1, _at(12), title: '[新]終わったドラマ'),
            _event(
              2,
              DateTime.parse('2026-12-03T13:00:01+09:00'),
              title: '[新]明日のドラマ',
            ),
          ],
        }),
      ];
      expect(korosukeNewProgramme(guides, const [], _at(13)), isNull);
      // Exactly at the window's edge it still counts.
      final atEdge = [
        _guide(2, {
          1: [
            _event(
              3,
              DateTime.parse('2026-12-03T13:00:00+09:00'),
              title: '[新]明日のドラマ',
            ),
          ],
        }),
      ];
      expect(
        korosukeNewProgramme(atEdge, const [], _at(13))?.title,
        '[新]明日のドラマ',
      );
    });

    test('an already-reserved premiere is skipped', () {
      final guides = [
        _guide(2, {
          1: [
            _event(1, _at(19), title: '[新]予約済みのドラマ'),
            _event(2, _at(21), title: '[新]次のドラマ'),
          ],
        }),
      ];
      final schedules = [_schedule('r1', _at(19), serviceId: 1)];
      final found = korosukeNewProgramme(guides, schedules, _at(13));
      expect(found?.title, '[新]次のドラマ');
    });

    test('a reservation on another service does not shadow', () {
      final guides = [
        _guide(2, {
          1: [_event(1, _at(19), title: '[新]ドラマ')],
        }),
      ];
      final schedules = [_schedule('r1', _at(19), serviceId: 3)];
      expect(korosukeNewProgramme(guides, schedules, _at(13))?.title, '[新]ドラマ');
    });

    test('untitled events are skipped', () {
      final guides = [
        _guide(2, {
          1: [_event(1, _at(19))],
        }),
      ];
      expect(korosukeNewProgramme(guides, const [], _at(13)), isNull);
    });
  });

  group('korosukeCastNames', () {
    test('a bracketed cast section in the extended text', () {
      // The shape the extended-event text takes on the
      // movie / CS channels: sections in 【】, the cast
      // list 、-separated, other sections ignored.
      const text =
          '江戸の町を舞台にした時代劇。\n'
          '【出演】市川中車、中村壱太郎、中村歌六\n'
          '【原作】山田太郎';
      expect(korosukeCastNames(text), ['市川中車', '中村壱太郎', '中村歌六']);
    });

    test('a bracketed section joined on one line', () {
      const text = '若き医師の成長を描く。【出演者】田中一郎、鈴木花子【スタッフ】脚本：佐藤次郎';
      expect(korosukeCastNames(text), ['田中一郎', '鈴木花子']);
    });

    test('the label form, with ほか dropped', () {
      expect(korosukeCastNames('出演：田中一郎、鈴木花子、佐藤次郎 ほか'), [
        '田中一郎',
        '鈴木花子',
        '佐藤次郎',
      ]);
    });

    test('the label form after a sentence end', () {
      expect(korosukeCastNames('医療ドラマ。出演：田中一郎、鈴木花子'), ['田中一郎', '鈴木花子']);
    });

    test('role notes in parentheses are cut', () {
      expect(korosukeCastNames('出演者：田中一郎（主演）、鈴木花子(ヒロイン)'), ['田中一郎', '鈴木花子']);
    });

    test('a ▼-headed name list', () {
      // The other extended-text shape: the cast listed
      // after a ▼ at the head of a line.
      const text = '▼岸惠子、佐田啓二\n老夫婦の穏やかな物語。';
      expect(korosukeCastNames(text), ['岸惠子', '佐田啓二']);
    });

    test('a ▼ line that is not a list yields nothing', () {
      expect(korosukeCastNames('▼今回は総集編をお送りします'), isEmpty);
      expect(korosukeCastNames('▼見どころは後半の対決シーンです'), isEmpty);
    });

    test('a sentence merely mentioning 出演 yields nothing', () {
      expect(korosukeCastNames('田中一郎が出演するドラマ。'), isEmpty);
      expect(korosukeCastNames('ゲストが出演します'), isEmpty);
    });

    test('junk tokens are dropped, real names kept', () {
      // A digit-bearing token and a Latin-only token do
      // not read as names; a katakana foreign name with
      // its ・ does.
      expect(korosukeCastNames('【出演】MC、田中一郎2、ブラッド・ピット、鈴木花子'), [
        'ブラッド・ピット',
        '鈴木花子',
      ]);
    });

    test('duplicates within one text come out once', () {
      expect(korosukeCastNames('【出演】田中一郎、田中一郎、鈴木花子'), ['田中一郎', '鈴木花子']);
    });

    test('null and blank texts yield nothing', () {
      expect(korosukeCastNames(null), isEmpty);
      expect(korosukeCastNames('  '), isEmpty);
    });
  });

  group('korosukeFrequentCast', () {
    test('a name in two titles is frequent, one is not', () {
      final titles = [
        _recorded('1', description: '【出演】田中一郎、鈴木花子'),
        _recorded('2', description: '【出演】田中一郎、佐藤次郎'),
        _recorded('3', longDescription: '【出演】田中一郎'),
      ];
      expect(korosukeFrequentCast(titles), ['田中一郎']);
    });

    test('a name repeated inside one title counts once', () {
      final titles = [
        _recorded(
          '1',
          description: '【出演】田中一郎',
          longDescription: '出演：田中一郎、鈴木花子',
        ),
      ];
      expect(korosukeFrequentCast(titles), isEmpty);
    });

    test('most frequent first, name order on ties', () {
      final titles = [
        _recorded('1', description: '【出演】鈴木花子、佐藤次郎、田中一郎'),
        _recorded('2', description: '【出演】鈴木花子、佐藤次郎、田中一郎'),
        _recorded('3', description: '【出演】田中一郎'),
      ];
      // 田中一郎 3 titles; 佐藤次郎・鈴木花子 2 each,
      // 佐藤 before 鈴木 by name order.
      expect(korosukeFrequentCast(titles), ['田中一郎', '佐藤次郎', '鈴木花子']);
    });

    test('no cast text is an empty list', () {
      expect(korosukeFrequentCast([_recorded('1')]), isEmpty);
      expect(korosukeFrequentCast(const []), isEmpty);
    });
  });

  group('korosukeCastProgramme', () {
    test('the next programme naming a familiar face is picked', () {
      final guides = [
        _guide(2, {
          1: [
            _event(
              1,
              DateTime.parse('2026-12-03T19:00:00+09:00'),
              title: '映画「遠い山」',
              cast: '田中一郎、鈴木花子',
            ),
          ],
        }),
      ];
      final found = korosukeCastProgramme(guides, const [], ['田中一郎'], _at(13));
      expect(found?.name, '田中一郎');
      expect(found?.title, '映画「遠い山」');
    });

    test('a name in the outline text also matches', () {
      final guides = [
        _guide(2, {
          1: [
            _event(1, _at(21), title: 'ドラマスペシャル', description: '田中一郎が主演する話題作。'),
          ],
        }),
      ];
      expect(
        korosukeCastProgramme(guides, const [], ['田中一郎'], _at(13))?.title,
        'ドラマスペシャル',
      );
    });

    test('the earliest programme wins over a bigger name later', () {
      final guides = [
        _guide(2, {
          1: [
            _event(1, _at(23), title: '遅い番組', cast: '田中一郎'),
            _event(2, _at(18), title: '早い番組', cast: '鈴木花子'),
          ],
        }),
      ];
      // 田中一郎 is the more frequent name, but 鈴木花子's
      // programme starts first.
      final found = korosukeCastProgramme(guides, const [], [
        '田中一郎',
        '鈴木花子',
      ], _at(13));
      expect(found?.title, '早い番組');
      expect(found?.name, '鈴木花子');
    });

    test('past and beyond-window programmes are out', () {
      final guides = [
        _guide(2, {
          1: [
            _event(1, _at(12), title: '終わった番組', cast: '田中一郎'),
            _event(
              2,
              DateTime.parse('2026-12-04T13:00:01+09:00'),
              title: '先の番組',
              cast: '田中一郎',
            ),
          ],
        }),
      ];
      expect(
        korosukeCastProgramme(guides, const [], ['田中一郎'], _at(13)),
        isNull,
      );
      // Exactly at the 48-hour edge it still counts.
      final atEdge = [
        _guide(2, {
          1: [
            _event(
              3,
              DateTime.parse('2026-12-04T13:00:00+09:00'),
              title: '先の番組',
              cast: '田中一郎',
            ),
          ],
        }),
      ];
      expect(
        korosukeCastProgramme(atEdge, const [], ['田中一郎'], _at(13))?.title,
        '先の番組',
      );
    });

    test('an already-reserved programme is skipped', () {
      final guides = [
        _guide(2, {
          1: [_event(1, _at(19), title: '予約済みの映画', cast: '田中一郎')],
        }),
      ];
      final schedules = [_schedule('r1', _at(19), serviceId: 1)];
      expect(
        korosukeCastProgramme(guides, schedules, ['田中一郎'], _at(13)),
        isNull,
      );
    });

    test('no frequent names or no match is null', () {
      final guides = [
        _guide(2, {
          1: [_event(1, _at(19), title: '映画', cast: '田中一郎')],
        }),
      ];
      expect(
        korosukeCastProgramme(guides, const [], const [], _at(13)),
        isNull,
      );
      expect(
        korosukeCastProgramme(guides, const [], ['佐藤次郎'], _at(13)),
        isNull,
      );
    });
  });

  group('korosukeLineTitle', () {
    test('leading broadcast marks are stripped', () {
      expect(korosukeLineTitle('[新]ドラマ「静かな午後」'), 'ドラマ「静かな午後」');
      expect(korosukeLineTitle('【字】ニュース'), 'ニュース');
      expect(korosukeLineTitle('[新][字]ドラマ'), 'ドラマ');
      expect(korosukeLineTitle('ドラマ 第1話'), 'ドラマ 第1話');
    });

    test('a long title is cut with an ellipsis', () {
      // 21 runes: the first 20 stay, the rest becomes ….
      final title = korosukeLineTitle('あいうえおかきくけこさしすせそたちつてとな');
      expect(title, 'あいうえおかきくけこさしすせそたちつてと…');
    });

    test('a title at the cap is left whole', () {
      expect(korosukeLineTitle('あいうえおかきくけこさしすせそたちつてと'), 'あいうえおかきくけこさしすせそたちつてと');
    });
  });

  group('korosukeLines news', () {
    test('all facts give all lines in priority order', () {
      final lines = korosukeLines(
        KorosukeFacts(
          autoRecordedTitle: 'ドキュメント72時間',
          newProgrammeStart: _at(21),
          newProgrammeTitle: '[新]ドラマ「新しい朝」',
          castPerformerName: '田中一郎',
          castProgrammeStart: DateTime.parse('2026-12-03T19:00:00+09:00'),
          castProgrammeTitle: '映画「遠い山」',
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
        '今日 21:00 から新番組『ドラマ「新しい朝」』が始まるナリ',
        'よく見てる 田中一郎さんが出る『映画「遠い山」』が明日 19:00 からあるナリよ',
        '今日の予約は 3 件ナリ。次は 21:00 から『ニュースウォッチ9』ナリよ',
        'まだ見てない録画が 5 件あるナリ',
        'HDD の空きが少なくなってきたナリ（残り 8%）',
        'こんにちはナリ。気になる番組は番組表で探すナリ',
      ]);
    });

    test('a premiere tomorrow says 明日', () {
      final lines = korosukeLines(
        KorosukeFacts(
          newProgrammeStart: DateTime.parse('2026-12-03T09:00:00+09:00'),
          newProgrammeTitle: '【新】朝のドラマ',
        ),
        _at(13),
      );
      expect(lines.first, '明日 09:00 から新番組『朝のドラマ』が始まるナリ');
    });

    test('a familiar face the day after tomorrow says 明後日', () {
      final lines = korosukeLines(
        KorosukeFacts(
          castPerformerName: '岸惠子',
          castProgrammeStart: DateTime.parse('2026-12-04T10:00:00+09:00'),
          castProgrammeTitle: '映画「古い港」',
        ),
        _at(13),
      );
      expect(lines.first, 'よく見てる 岸惠子さんが出る『映画「古い港」』が明後日 10:00 からあるナリよ');
    });

    test('a news fact without its start drops the line', () {
      expect(
        korosukeLines(
          const KorosukeFacts(newProgrammeTitle: '[新]ドラマ'),
          _at(13),
        ),
        hasLength(1),
      );
      expect(
        korosukeLines(
          KorosukeFacts(castProgrammeStart: _at(19), castProgrammeTitle: '映画'),
          _at(13),
        ),
        hasLength(1),
      );
    });

    test('a long news title is cut in the line', () {
      final lines = korosukeLines(
        KorosukeFacts(
          newProgrammeStart: _at(21),
          newProgrammeTitle: '[新]あいうえおかきくけこさしすせそたちつてとな',
        ),
        _at(13),
      );
      expect(lines.first, '今日 21:00 から新番組『あいうえおかきくけこさしすせそたちつてと…』が始まるナリ');
    });
  });
}
