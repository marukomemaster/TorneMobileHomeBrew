/// The repeat choice behind a guide programme's 録画
/// (owner request 2026-11-29: the official app's
/// reservation sheet offers 一回録画 / 毎日 / 月〜土 /
/// 月〜金 / 毎週, and the viewer asked for the same
/// choice here).
///
/// The honest limit, by the repository's own record
/// (plan 120): a native repeating reservation cannot
/// be created from this app — NewRecordSchedule and
/// the measured CreateSchedule XML carry no repeat
/// element; repeating reservations are the official
/// app's to create. So the repeats here are the
/// fork's standing substitute (the weekday condition
/// of おまかせ録画, 2026-11-27): choosing a repeat
/// registers an auto record rule generated from the
/// programme — its title as the keyword, its channel,
/// its time of day and the chosen weekdays — and the
/// checker's standing checks reserve each coming
/// instance. 一回録画 is no rule at all: the shared
/// guide-event create, exactly as before.
///
/// This file is the pure half: the choice's weekday
/// sets, the rule a choice generates, the duplicate
/// test and the words the sheet and the confirmation
/// use. Registering the rule and running the check
/// live with the guide screen (epg_screen.dart).
library;

import '../core/core.dart';
import 'auto_record_policy.dart';
import 'format.dart';

/// One entry of the repeat sheet, in display order.
enum EpgRepeatChoice {
  /// This programme only: the immediate reservation.
  once,

  /// Every day of the week.
  daily,

  /// Monday to Saturday.
  monToSat,

  /// Monday to Friday.
  monToFri,

  /// The same weekday as this programme's start.
  weekly,
}

/// The sheet's label for [choice]: the official app's
/// words. [start] is the programme's start, read only
/// by the weekly entry (its weekday names the day).
String epgRepeatChoiceLabel(EpgRepeatChoice choice, {DateTime? start}) =>
    switch (choice) {
      EpgRepeatChoice.once => '一回録画',
      EpgRepeatChoice.daily => '毎日',
      EpgRepeatChoice.monToSat => '月〜土',
      EpgRepeatChoice.monToFri => '月〜金',
      EpgRepeatChoice.weekly =>
        '毎週${start == null ? '' : formatWeekdayJst(start)}曜',
    };

/// The weekday set a repeat rule carries for
/// [choice] (DateTime.weekday numbers, 1 = Monday …
/// 7 = Sunday, judged on the programme's JST start —
/// see AutoRecordRule.weekdays): daily is the empty
/// set, the rule form's "every day"; weekly is the
/// start's own JST weekday. Once is no rule and
/// carries nothing.
Set<int> epgRepeatWeekdays(EpgRepeatChoice choice, DateTime start) =>
    switch (choice) {
      EpgRepeatChoice.once => const {},
      EpgRepeatChoice.daily => const {},
      EpgRepeatChoice.monToSat => const {1, 2, 3, 4, 5, 6},
      EpgRepeatChoice.monToFri => const {1, 2, 3, 4, 5},
      EpgRepeatChoice.weekly => {jstWallClock(start).weekday},
    };

/// The auto record rule a repeat choice generates from
/// one guide programme: the title as the keyword, the
/// programme's channel (the identity triple plus the
/// name it was picked by), the start–end time of day
/// on the JST wall clock, and the choice's weekdays.
/// Quality is no specification — the create model's
/// own default, DR (see AutoRecordRule.qualityMode).
///
/// The time-of-day window is judged on a programme's
/// start (see autoRecordStartInTimeRange): a programme
/// that ends past midnight wraps the window past
/// midnight with it, and one that ends exactly at
/// midnight ends the window at 0, which the wrap reads
/// as the day's end — both are the window the
/// programme itself occupies.
///
/// Null when the programme carries no title: a rule
/// matches by keyword, and a keywordless rule would
/// be unconfigured and claim nothing, so there is no
/// honest rule to register.
AutoRecordRule? buildAutoRecordRuleForRepeat({
  required String id,
  required EpgEvent event,
  required Channel channel,
  required String channelName,
  required EpgRepeatChoice choice,
}) {
  final title = event.title?.trim() ?? '';
  if (title.isEmpty) return null;
  final startWall = jstWallClock(event.start);
  final endWall = jstWallClock(event.end);
  return AutoRecordRule(
    id: id,
    keyword: title,
    channel: AutoRecordChannel(
      networkId: channel.networkId,
      transportStreamId: channel.transportStreamId,
      serviceId: channel.serviceId,
      name: channelName,
    ),
    startMinuteOfDay: startWall.hour * 60 + startWall.minute,
    endMinuteOfDay: endWall.hour * 60 + endWall.minute,
    weekdays: epgRepeatWeekdays(choice, event.start),
    enabled: true,
  );
}

/// Whether [candidate] is already among [rules] in
/// substance: same keyword, same channel, same
/// time-of-day window and same weekdays — the four
/// things a generated rule is made of. Ids, enablement
/// and the other conditions an editor-made rule may
/// carry do not take part: a rule the viewer already
/// keeps for this programme's repeats must not be
/// registered twice, and one that differs in any of
/// the four is a different rule.
bool hasEquivalentAutoRecordRule(
  List<AutoRecordRule> rules,
  AutoRecordRule candidate,
) {
  bool sameWeekdays(Set<int> a, Set<int> b) =>
      a.length == b.length && a.containsAll(b);
  return rules.any(
    (rule) =>
        rule.keyword.trim() == candidate.keyword.trim() &&
        rule.channel == candidate.channel &&
        rule.startMinuteOfDay == candidate.startMinuteOfDay &&
        rule.endMinuteOfDay == candidate.endMinuteOfDay &&
        sameWeekdays(rule.weekdays, candidate.weekdays),
  );
}

/// The confirmation shown when a repeat choice
/// registered its rule: the mechanism is named, so
/// the viewer knows the reservation lives in
/// おまかせ録画, and the choice is echoed back in the
/// sheet's words.
String epgRepeatRegisteredMessage(EpgRepeatChoice choice, DateTime start) =>
    'おまかせ録画ルールとして登録しました'
    '（${epgRepeatChoiceLabel(choice, start: start)}）';

/// The report shown when the generated rule is
/// already registered (see [hasEquivalentAutoRecordRule]):
/// nothing was added.
const String epgRepeatDuplicateMessage = '同じおまかせ録画ルールがすでに登録されています';

/// The report shown when a programme cannot generate
/// a rule at all (see [buildAutoRecordRuleForRepeat]).
const String epgRepeatUntitledMessage = '番組名がないため、繰り返しの登録はできませんでした';
