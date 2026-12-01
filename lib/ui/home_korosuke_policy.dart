/// Korosuke's word on the torne-style home (owner
/// request 2026-12-02): the launcher moved to the bottom
/// of the screen (see torne_style_policy.dart) and left
/// the top feeling empty, so the assistant Korosuke
/// speaks one line there, in a speech bubble, about what
/// the app knows — the official app's mascot bubble,
/// re-cast with this app's own assistant (no Sony artwork
/// is used; the bubble carries the name Korosuke and a
/// line of text, nothing more).
///
/// The line is chosen from the facts the home can read
/// cheaply, in a fixed priority order, and every line
/// ends in Korosuke's ナリ speech. All applicable lines
/// are returned in order: the bubble shows the first and
/// a tap cycles to the next, so a lower-priority fact is
/// one tap away rather than invisible. The greeting is
/// always applicable, so the list is never empty.
///
/// This file is the pure half: facts in, lines out, plus
/// the two reductions the widget would otherwise have to
/// get right inline (the latest check's reservation out
/// of the auto record log, and today's remaining
/// reservations out of the schedule list). Fetching stays
/// with the providers (app/state.dart,
/// app/auto_record_providers.dart).
library;

import '../core/core.dart';
import 'format.dart';

/// How far back the latest-check scan reaches: a check
/// that reserved something is news for a day — the
/// morning's startup check is still worth mentioning in
/// the evening — and stale after that. A check that
/// reserved nothing leaves no log entries at all, so the
/// log's newest batch is the newest check that did
/// anything; the window is what keeps an old batch from
/// posing as the latest check forever.
const Duration korosukeLatestCheckWindow = Duration(hours: 24);

/// The remaining-space percentage at or below which the
/// bubble warns about the disk.
const int korosukeLowFreePercent = 10;

/// One auto record log line, reduced to the fields the
/// latest-check scan reads (the widget maps
/// AutoRecordLogEntry onto this; the log itself lives in
/// the app layer, which this policy does not import).
class KorosukeLogLine {
  const KorosukeLogLine({
    required this.at,
    required this.regName,
    required this.createdReservation,
    required this.byAutoPick,
    required this.title,
  });

  /// When the check that wrote the line ran. One check
  /// stamps every line it writes for a unit with the same
  /// instant, so the lines sharing the newest [at] are
  /// one check's batch.
  final DateTime at;

  /// The unit the line is about (its friendly name, as
  /// the checker records it).
  final String regName;

  /// The line reports a reservation created (a rule's, or
  /// the auto pick's).
  final bool createdReservation;

  /// The reservation was the auto pick's, not a rule's.
  final bool byAutoPick;

  /// The reserved programme's title ('' when the line
  /// carried none).
  final String title;
}

/// What the latest check on the unit [regName] reserved,
/// if anything: the first titled reservation in the
/// newest check batch for that unit, or null when the
/// unit has no log lines, the newest batch reserved
/// nothing with a title, or the batch is older than
/// [korosukeLatestCheckWindow].
({String title, bool byAutoPick})? korosukeLatestCheckReservation(
  List<KorosukeLogLine> lines, {
  required String regName,
  required DateTime now,
}) {
  DateTime? latestAt;
  for (final line in lines) {
    if (line.regName != regName) continue;
    if (latestAt == null || line.at.isAfter(latestAt)) latestAt = line.at;
  }
  if (latestAt == null) return null;
  if (now.difference(latestAt) > korosukeLatestCheckWindow) return null;
  for (final line in lines) {
    if (line.regName != regName || line.at != latestAt) continue;
    if (line.createdReservation && line.title.trim().isNotEmpty) {
      return (title: line.title, byAutoPick: line.byAutoPick);
    }
  }
  return null;
}

/// Today's remaining reservations out of [schedules]:
/// how many start after [now] on [now]'s JST calendar
/// day, and the earliest of them. A reservation already
/// in progress (started, not yet ended) is not "これから"
/// and does not count.
({int count, DateTime? nextStart, String? nextTitle}) korosukeTodaySchedules(
  List<RecordSchedule> schedules,
  DateTime now,
) {
  final today = jstWallClock(now);
  var count = 0;
  DateTime? nextStart;
  String? nextTitle;
  for (final s in schedules) {
    if (!s.start.isAfter(now)) continue;
    final w = jstWallClock(s.start);
    if (w.year != today.year || w.month != today.month || w.day != today.day) {
      continue;
    }
    count++;
    if (nextStart == null || s.start.isBefore(nextStart)) {
      nextStart = s.start;
      nextTitle = s.title;
    }
  }
  return (count: count, nextStart: nextStart, nextTitle: nextTitle);
}

/// The facts the bubble's lines are chosen from. A null
/// field means the fact is unknown (its fetch has not
/// landed or failed), never that it is zero: an unknown
/// unwatched count must not read as "nothing unwatched",
/// it simply drops its line.
class KorosukeFacts {
  const KorosukeFacts({
    this.autoRecordedTitle,
    this.autoRecordedByAutoPick = false,
    this.todayScheduleCount = 0,
    this.nextScheduleStart,
    this.nextScheduleTitle,
    this.unwatchedCount,
    this.hddFreePercent,
  });

  /// Title of a reservation the latest auto record check
  /// created (see [korosukeLatestCheckReservation]).
  final String? autoRecordedTitle;

  /// That reservation was the auto pick's, not a rule's.
  final bool autoRecordedByAutoPick;

  /// Reservations still to come today (JST).
  final int todayScheduleCount;

  /// The earliest of today's remaining reservations.
  final DateTime? nextScheduleStart;
  final String? nextScheduleTitle;

  /// Recorded titles the unit still flags as new.
  final int? unwatchedCount;

  /// The unit's remaining HDD space, percent.
  final int? hddFreePercent;
}

/// The bubble's lines for [facts] at [now], in priority
/// order: what a check just reserved, today's
/// reservations, unwatched recordings, a low disk, and
/// always the time-of-day greeting last.
List<String> korosukeLines(KorosukeFacts facts, DateTime now) {
  final lines = <String>[];
  final autoTitle = facts.autoRecordedTitle?.trim();
  if (autoTitle != null && autoTitle.isNotEmpty) {
    lines.add(
      facts.autoRecordedByAutoPick
          ? 'おまかせ自動録画で『$autoTitle』を予約しといたナリ'
          : 'おまかせで『$autoTitle』を予約しといたナリ',
    );
  }
  if (facts.todayScheduleCount > 0) {
    final start = facts.nextScheduleStart;
    if (start == null) {
      lines.add('今日の予約は ${facts.todayScheduleCount} 件ナリ');
    } else {
      final time = formatTimeJst(start);
      final title = facts.nextScheduleTitle?.trim();
      lines.add(
        title == null || title.isEmpty
            ? '今日の予約は ${facts.todayScheduleCount} 件ナリ。'
                  '次は $time からナリよ'
            : '今日の予約は ${facts.todayScheduleCount} 件ナリ。'
                  '次は $time から『$title』ナリよ',
      );
    }
  }
  final unwatched = facts.unwatchedCount;
  if (unwatched != null && unwatched > 0) {
    lines.add('まだ見てない録画が $unwatched 件あるナリ');
  }
  final free = facts.hddFreePercent;
  if (free != null && free <= korosukeLowFreePercent) {
    lines.add('HDD の空きが少なくなってきたナリ（残り $free%）');
  }
  lines.add(korosukeGreeting(now));
  return lines;
}

/// The greeting line, by the JST hour of [now]: morning,
/// daytime and evening bands, each with one short
/// follow-on line.
String korosukeGreeting(DateTime now) {
  final hour = jstWallClock(now).hour;
  if (hour >= 5 && hour < 11) {
    return 'おはようナリ。今日の番組、チェックしたナリ？';
  }
  if (hour >= 11 && hour < 18) {
    return 'こんにちはナリ。気になる番組は番組表で探すナリ';
  }
  return 'こんばんはナリ。今夜の番組はもう決まったナリ？';
}
