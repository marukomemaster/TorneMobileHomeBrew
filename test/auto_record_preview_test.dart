/// Auto record match-preview tests (user-fork
/// addition, owner request 2026-12-03): the rule
/// editor's preview list is the planning pass's own
/// candidate test — the future filter plus
/// [autoRecordRuleMatches] — so what the editor shows
/// for a rule is what a check would claim for it.
/// These tests pin that agreement: for a single rule
/// with nothing on the unit, the plan's reservations
/// are exactly the preview's matches, and every
/// condition that steers the match steers the preview
/// the same way, while the ones that do not steer it
/// (the recording quality, the one-shot mode) leave
/// the preview unchanged.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/auto_record_policy.dart';
import 'package:tmhb/ui/epg_search.dart';
import 'package:tmhb/ui/format.dart';

void main() {
  const channel = Channel(
    broadcastingType: 2,
    networkId: 1,
    transportStreamId: 1,
    serviceId: 100,
    serviceType: 1,
    channelNumber: 1,
    serviceName: 'テスト放送',
  );
  const otherChannel = Channel(
    broadcastingType: 2,
    networkId: 1,
    transportStreamId: 2,
    serviceId: 200,
    serviceType: 1,
    channelNumber: 2,
    serviceName: 'テスト放送２',
  );

  EpgSearchHit hit(
    DateTime start,
    int minutes, {
    String? title,
    String? description,
    String? cast,
    int? genre,
    Channel on = channel,
    int eventId = 1,
  }) {
    return EpgSearchHit(
      service: EpgServiceGuide(channel: on, events: const []),
      event: EpgEvent(
        eventId: eventId,
        start: start,
        duration: Duration(minutes: minutes),
        title: title,
        description: description,
        cast: cast,
        genreLevel1: genre,
      ),
    );
  }

  // A fixed "now" at noon; the programmes below are
  // placed around it. Times are built as JST wall
  // times so the tests read the same in any host
  // timezone (the existing policy tests' convention).
  // 2026-11-26 is a Thursday, the 27th a Friday.
  final now = instantFromJstWall(DateTime(2026, 11, 26, 12));
  DateTime at(int day, int hour, [int minute = 0]) =>
      instantFromJstWall(DateTime(2026, 11, day, hour, minute));

  group('autoRecordRulePreviewMatches', () {
    test('agrees with the plan for a single rule and an empty unit', () {
      const rule = AutoRecordRule(id: 'a', keyword: '深津絵里');
      final hits = [
        // In the cast, the background case from the
        // owner's report: the keyword names a person.
        hit(at(27, 21), 60, title: '踊る大捜査線 #5', cast: '深津絵里'),
        hit(at(27, 22), 60, title: '踊る大捜査線 #6', cast: '深津絵里'),
        hit(at(27, 23), 60, title: '別の番組', cast: '別人'),
        // Already started: never a candidate, in the
        // preview or in the plan.
        hit(at(26, 11), 60, title: '始まってしまった番組', cast: '深津絵里'),
      ];
      final preview = autoRecordRulePreviewMatches(
        rule: rule,
        hits: hits,
        now: now,
      );
      expect(preview.map((h) => h.event.title), [
        '踊る大捜査線 #5',
        '踊る大捜査線 #6',
      ]);

      final plan = planAutoRecord(
        rules: const [rule],
        hits: hits,
        existing: const [],
        now: now,
      );
      expect(
        plan.reservations.map((r) => r.hit.event.title),
        preview.map((h) => h.event.title),
      );
      expect(plan.skips, isEmpty);
    });

    test('only future programmes: one starting exactly now is out', () {
      const rule = AutoRecordRule(id: 'a', keyword: 'ニュース');
      final hits = [
        hit(at(26, 11, 59), 30, title: 'ニュース（過去）'),
        hit(now, 30, title: 'ニュース（ちょうど今）'),
        hit(at(26, 12, 30), 30, title: 'ニュース（未来）'),
      ];
      final preview = autoRecordRulePreviewMatches(
        rule: rule,
        hits: hits,
        now: now,
      );
      expect(preview.map((h) => h.event.title), ['ニュース（未来）']);
    });

    test('matches come back in start order, not guide order', () {
      const rule = AutoRecordRule(id: 'a', keyword: 'ドラマ');
      final hits = [
        hit(at(28, 21), 60, title: 'ドラマ（後）', eventId: 2),
        hit(at(27, 21), 60, title: 'ドラマ（先）', eventId: 1),
      ];
      final preview = autoRecordRulePreviewMatches(
        rule: rule,
        hits: hits,
        now: now,
      );
      expect(preview.map((h) => h.event.title), ['ドラマ（先）', 'ドラマ（後）']);
    });

    test('an exclusion keyword vetoes, as in the plan', () {
      const rule = AutoRecordRule(
        id: 'a',
        keyword: '大捜査線',
        excludeKeywords: ['総集編'],
      );
      final hits = [
        hit(at(27, 21), 60, title: '踊る大捜査線 #5'),
        hit(at(27, 22), 60, title: '踊る大捜査線 総集編'),
      ];
      final preview = autoRecordRulePreviewMatches(
        rule: rule,
        hits: hits,
        now: now,
      );
      expect(preview.map((h) => h.event.title), ['踊る大捜査線 #5']);
    });

    test('genre, channel, time-of-day and weekday filters all apply', () {
      const pinned = AutoRecordChannel(
        networkId: 1,
        transportStreamId: 1,
        serviceId: 100,
        name: 'テスト放送',
      );
      final rule = AutoRecordRule(
        id: 'a',
        keyword: '番組',
        genreLevel1: 7,
        channel: pinned,
        startMinuteOfDay: 20 * 60,
        endMinuteOfDay: 23 * 60,
        // Thursday only (2026-11-26 is a Thursday).
        weekdays: const {4},
      );
      final hits = [
        hit(at(26, 21), 60, title: '番組（全部合う）', genre: 7),
        hit(at(26, 21), 60, title: '番組（ジャンル違い）', genre: 3, eventId: 2),
        hit(at(26, 21), 60, title: '番組（局違い）', genre: 7, on: otherChannel, eventId: 3),
        hit(at(26, 19), 60, title: '番組（時間帯の前）', genre: 7, eventId: 4),
        // Friday: the weekday filter drops it.
        hit(at(27, 21), 60, title: '番組（曜日違い）', genre: 7, eventId: 5),
      ];
      final preview = autoRecordRulePreviewMatches(
        rule: rule,
        hits: hits,
        now: now,
      );
      expect(preview.map((h) => h.event.title), ['番組（全部合う）']);
    });

    test('an unconfigured rule matches nothing', () {
      const rule = AutoRecordRule(id: 'a');
      final hits = [hit(at(27, 21), 60, title: '何かの番組')];
      expect(
        autoRecordRulePreviewMatches(rule: rule, hits: hits, now: now),
        isEmpty,
      );
    });

    test('quality and one-shot mode do not change what matches', () {
      final hits = [
        hit(at(27, 21), 60, title: '対象の番組'),
        hit(at(27, 22), 60, title: '対象の番組 その2', eventId: 2),
      ];
      List<String?> titles(AutoRecordRule rule) => autoRecordRulePreviewMatches(
        rule: rule,
        hits: hits,
        now: now,
      ).map((h) => h.event.title).toList();
      const plain = AutoRecordRule(id: 'a', keyword: '対象');
      expect(titles(plain), ['対象の番組', '対象の番組 その2']);
      expect(
        titles(plain.copyWith(qualityMode: 230)),
        titles(plain),
      );
      expect(
        titles(plain.copyWith(onceOnly: true)),
        titles(plain),
      );
    });
  });
}
