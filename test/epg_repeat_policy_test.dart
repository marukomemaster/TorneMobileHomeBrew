import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/auto_record_policy.dart';
import 'package:tmhb/ui/epg_repeat_policy.dart';

void main() {
  const channel = Channel(
    broadcastingType: 2,
    networkId: 0x1111,
    transportStreamId: 0x2222,
    serviceId: 0x3333,
    serviceType: 1,
    channelNumber: 1,
    serviceName: 'テスト局',
  );

  /// An instant at [hour]:[minute] JST on 2026-11-[day]
  /// (2026-11-29 is a Sunday).
  DateTime jst(int day, int hour, [int minute = 0]) =>
      DateTime.utc(2026, 11, day, hour, minute).subtract(
        const Duration(hours: 9),
      );

  EpgEvent event({
    String? title = '日曜の番組',
    required DateTime start,
    Duration duration = const Duration(minutes: 25),
  }) => EpgEvent(
    eventId: 1,
    start: start,
    duration: duration,
    title: title,
  );

  group('epgRepeatWeekdays', () {
    final sunday = jst(29, 17, 25);

    test('daily and once carry no weekday restriction', () {
      expect(epgRepeatWeekdays(EpgRepeatChoice.daily, sunday), isEmpty);
      expect(epgRepeatWeekdays(EpgRepeatChoice.once, sunday), isEmpty);
    });

    test('monday to saturday and monday to friday', () {
      expect(
        epgRepeatWeekdays(EpgRepeatChoice.monToSat, sunday),
        {1, 2, 3, 4, 5, 6},
      );
      expect(
        epgRepeatWeekdays(EpgRepeatChoice.monToFri, sunday),
        {1, 2, 3, 4, 5},
      );
    });

    test('weekly is the start\u2019s own JST weekday', () {
      // 17:25 JST on Sunday 2026-11-29: weekday 7, read on
      // the JST wall clock, not the host's.
      expect(epgRepeatWeekdays(EpgRepeatChoice.weekly, sunday), {7});
      // 08:25 JST on Monday 2026-11-30 (23:25 UTC on the
      // 29th): the UTC date is still Sunday.
      expect(epgRepeatWeekdays(EpgRepeatChoice.weekly, jst(30, 8, 25)), {1});
    });
  });

  group('epgRepeatChoiceLabel', () {
    test('the official sheet\u2019s words', () {
      expect(epgRepeatChoiceLabel(EpgRepeatChoice.once), '一回録画');
      expect(epgRepeatChoiceLabel(EpgRepeatChoice.daily), '毎日');
      expect(epgRepeatChoiceLabel(EpgRepeatChoice.monToSat), '月〜土');
      expect(epgRepeatChoiceLabel(EpgRepeatChoice.monToFri), '月〜金');
    });

    test('weekly names the start\u2019s weekday', () {
      expect(
        epgRepeatChoiceLabel(EpgRepeatChoice.weekly, start: jst(29, 17, 25)),
        '毎週日曜',
      );
      expect(
        epgRepeatChoiceLabel(EpgRepeatChoice.weekly, start: jst(30, 8, 25)),
        '毎週月曜',
      );
    });
  });

  group('buildAutoRecordRuleForRepeat', () {
    test('a weekly rule from a sunday programme', () {
      final rule = buildAutoRecordRuleForRepeat(
        id: 'r1',
        event: event(start: jst(29, 17, 25)),
        channel: channel,
        channelName: 'テスト局',
        choice: EpgRepeatChoice.weekly,
      )!;
      expect(rule.id, 'r1');
      expect(rule.keyword, '日曜の番組');
      expect(rule.channel?.networkId, 0x1111);
      expect(rule.channel?.transportStreamId, 0x2222);
      expect(rule.channel?.serviceId, 0x3333);
      expect(rule.channel?.name, 'テスト局');
      expect(rule.startMinuteOfDay, 17 * 60 + 25);
      expect(rule.endMinuteOfDay, 17 * 60 + 50);
      expect(rule.weekdays, {7});
      expect(rule.enabled, isTrue);
      // No quality specification: the create model's own
      // default (DR) stands.
      expect(rule.qualityMode, isNull);
      expect(rule.isConfigured, isTrue);
    });

    test('a daily rule carries no weekdays', () {
      final rule = buildAutoRecordRuleForRepeat(
        id: 'r2',
        event: event(start: jst(29, 17, 25)),
        channel: channel,
        channelName: 'テスト局',
        choice: EpgRepeatChoice.daily,
      )!;
      expect(rule.weekdays, isEmpty);
      expect(rule.hasWeekdays, isFalse);
    });

    test('a programme crossing midnight wraps its window', () {
      final rule = buildAutoRecordRuleForRepeat(
        id: 'r3',
        event: event(
          start: jst(29, 23),
          duration: const Duration(minutes: 120),
        ),
        channel: channel,
        channelName: 'テスト局',
        choice: EpgRepeatChoice.weekly,
      )!;
      expect(rule.startMinuteOfDay, 23 * 60);
      expect(rule.endMinuteOfDay, 60);
      // The wrapped window still claims a 23:30 start and
      // leaves a 22:30 start alone.
      expect(autoRecordStartInTimeRange(jst(29, 23, 30), 23 * 60, 60), isTrue);
      expect(autoRecordStartInTimeRange(jst(29, 22, 30), 23 * 60, 60), isFalse);
    });

    test('a programme ending at midnight ends its window at 0', () {
      final rule = buildAutoRecordRuleForRepeat(
        id: 'r4',
        event: event(
          start: jst(29, 23),
          duration: const Duration(minutes: 60),
        ),
        channel: channel,
        channelName: 'テスト局',
        choice: EpgRepeatChoice.daily,
      )!;
      expect(rule.endMinuteOfDay, 0);
      expect(autoRecordStartInTimeRange(jst(29, 23, 30), 23 * 60, 0), isTrue);
      expect(autoRecordStartInTimeRange(jst(30, 0, 30), 23 * 60, 0), isFalse);
    });

    test('a programme without a title generates no rule', () {
      expect(
        buildAutoRecordRuleForRepeat(
          id: 'r5',
          event: event(title: null, start: jst(29, 17, 25)),
          channel: channel,
          channelName: 'テスト局',
          choice: EpgRepeatChoice.weekly,
        ),
        isNull,
      );
      expect(
        buildAutoRecordRuleForRepeat(
          id: 'r6',
          event: event(title: '  ', start: jst(29, 17, 25)),
          channel: channel,
          channelName: 'テスト局',
          choice: EpgRepeatChoice.weekly,
        ),
        isNull,
      );
    });

    test('the generated rule matches the programme\u2019s next instance', () {
      final rule = buildAutoRecordRuleForRepeat(
        id: 'r7',
        event: event(start: jst(29, 17, 25)),
        channel: channel,
        channelName: 'テスト局',
        choice: EpgRepeatChoice.weekly,
      )!;
      // Next Sunday, same time, same channel: claimed.
      expect(
        autoRecordRuleMatches(
          rule,
          event(start: DateTime.utc(2026, 12, 6, 8, 25)),
          channel: channel,
        ),
        isTrue,
      );
      // The Monday instance at the same time: not claimed.
      expect(
        autoRecordRuleMatches(
          rule,
          event(start: jst(30, 17, 25)),
          channel: channel,
        ),
        isFalse,
      );
    });
  });

  group('hasEquivalentAutoRecordRule', () {
    AutoRecordRule generated({String id = 'new'}) => buildAutoRecordRuleForRepeat(
      id: id,
      event: event(start: jst(29, 17, 25)),
      channel: channel,
      channelName: 'テスト局',
      choice: EpgRepeatChoice.weekly,
    )!;

    test('the same rule under another id is equivalent', () {
      final existing = generated(id: 'old');
      expect(hasEquivalentAutoRecordRule([existing], generated()), isTrue);
    });

    test('a different weekday set is a different rule', () {
      final daily = buildAutoRecordRuleForRepeat(
        id: 'd',
        event: event(start: jst(29, 17, 25)),
        channel: channel,
        channelName: 'テスト局',
        choice: EpgRepeatChoice.daily,
      )!;
      expect(hasEquivalentAutoRecordRule([daily], generated()), isFalse);
    });

    test('a different time window is a different rule', () {
      final other = buildAutoRecordRuleForRepeat(
        id: 't',
        event: event(start: jst(29, 18, 25)),
        channel: channel,
        channelName: 'テスト局',
        choice: EpgRepeatChoice.weekly,
      )!;
      expect(hasEquivalentAutoRecordRule([other], generated()), isFalse);
    });

    test('a different channel is a different rule', () {
      const otherChannel = Channel(
        broadcastingType: 2,
        networkId: 0x1111,
        transportStreamId: 0x2222,
        serviceId: 0x4444,
        serviceType: 1,
        channelNumber: 2,
        serviceName: '別局',
      );
      final other = buildAutoRecordRuleForRepeat(
        id: 'c',
        event: event(start: jst(29, 17, 25)),
        channel: otherChannel,
        channelName: '別局',
        choice: EpgRepeatChoice.weekly,
      )!;
      expect(hasEquivalentAutoRecordRule([other], generated()), isFalse);
    });

    test('no rules: nothing is equivalent', () {
      expect(hasEquivalentAutoRecordRule(const [], generated()), isFalse);
    });
  });

  group('messages', () {
    test('the registered message names the mechanism and the choice', () {
      expect(
        epgRepeatRegisteredMessage(EpgRepeatChoice.weekly, jst(29, 17, 25)),
        'おまかせ録画ルールとして登録しました（毎週日曜）',
      );
      expect(
        epgRepeatRegisteredMessage(EpgRepeatChoice.daily, jst(29, 17, 25)),
        'おまかせ録画ルールとして登録しました（毎日）',
      );
    });
  });
}
