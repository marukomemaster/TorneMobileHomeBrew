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
/// the reductions the widget would otherwise have to
/// get right inline (the latest check's reservation out
/// of the auto record log, today's remaining
/// reservations out of the schedule list, the next new
/// programme and the next programme with a familiar face
/// out of the held guide). Fetching stays with the
/// providers (app/state.dart and the EPG provider
/// files).
library;

import '../core/core.dart';
import 'auto_record_policy.dart' show autoRecordProgrammeKey;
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
    this.sawConflict = false,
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

  /// The line reports a programme the check left
  /// unrecorded over a conflict.
  final bool sawConflict;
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

/// How many programmes the latest check on [regName]
/// left unrecorded over a conflict (owner request
/// 2026-12-03), counted over the same batch and window
/// as [korosukeLatestCheckReservation]: the conflict
/// lines sharing the unit's newest [KorosukeLogLine.at].
/// Null when the unit has no batch inside the window —
/// an old check's conflicts are not news — and zero
/// when the newest batch met none, which drops the
/// bubble line just the same. A check that wrote no
/// lines at all leaves the previous batch standing,
/// the standing caveat of the log-derived facts.
int? korosukeLatestCheckConflictCount(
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
  var count = 0;
  for (final line in lines) {
    if (line.regName == regName && line.at == latestAt && line.sawConflict) {
      count++;
    }
  }
  return count;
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

/// How far ahead the new-programme scan reaches: a
/// premiere is news while it is still today's or
/// tomorrow's viewing.
const Duration korosukeNewProgrammeWindow = Duration(hours: 24);

/// How far ahead the familiar-face scan reaches: two
/// days of guide is where a name the viewer follows is
/// worth pointing at; further out is the guide screen's
/// job, not a bubble's.
const Duration korosukeCastProgrammeWindow = Duration(hours: 48);

/// How many distinct recorded titles a performer must
/// appear in before the bubble calls them よく見てる: one
/// appearance is a guest, two is a pattern.
const int korosukeFrequentCastMinTitles = 2;

/// The longest title a news line carries before it is
/// cut with an ellipsis: the bubble is two lines, and
/// the fixed words around the title already take half
/// of one.
const int korosukeLineTitleMaxRunes = 20;

/// Whether [title] carries a new-programme marker: a
/// bracketed 新 (the form the broadcast-text normaliser
/// produces from the ARIB marks, in any bracket pair) or
/// a first-episode / first-part label, in halfwidth or
/// fullwidth digits. The EPG model carries no first-run
/// flag, so the marker is read from the title itself —
/// the same place a viewer reads it (compare
/// autoPickHasFirstEpisodeMarker, whose wider marker
/// set serves the auto pick's scoring; a bubble
/// announcement wants the stricter set, so a 第2話 with
/// a stray 初回 in a subtitle never poses as a premiere).
bool korosukeHasNewProgrammeMarker(String title) {
  const markers = ['[新]', '【新】', '［新］', '第1話', '第１話', '第1回', '第１回'];
  for (final marker in markers) {
    if (title.contains(marker)) return true;
  }
  return false;
}

/// The programme keys of [schedules], in the identity
/// the auto record check uses (autoRecordProgrammeKey):
/// channel and start, which cannot collide for distinct
/// programmes.
Set<String> _korosukeReservedKeys(List<RecordSchedule> schedules) => {
  for (final s in schedules)
    autoRecordProgrammeKey(
      broadcastingType: s.channel.broadcastingType,
      serviceId: s.channel.serviceId,
      start: s.start,
    ),
};

/// The next new programme in the held [guides]: the
/// earliest programme starting within
/// [korosukeNewProgrammeWindow] whose title carries a
/// new-programme marker (see
/// [korosukeHasNewProgrammeMarker]) and which is not
/// already reserved. A programme already on air is not
/// news, and an untitled event (filler) is skipped.
/// Returns the start and the title as the guide carries
/// it; the line builder cleans the title for display.
({DateTime start, String title})? korosukeNewProgramme(
  List<EpgGuide> guides,
  List<RecordSchedule> schedules,
  DateTime now,
) {
  final reserved = _korosukeReservedKeys(schedules);
  final horizon = now.add(korosukeNewProgrammeWindow);
  ({DateTime start, String title})? best;
  for (final guide in guides) {
    for (final service in guide.services) {
      for (final event in service.events) {
        final title = event.title;
        if (title == null || title.trim().isEmpty) continue;
        if (!event.start.isAfter(now) || event.start.isAfter(horizon)) {
          continue;
        }
        if (!korosukeHasNewProgrammeMarker(title)) continue;
        final key = autoRecordProgrammeKey(
          broadcastingType: guide.broadcastingType,
          serviceId: service.channel.serviceId,
          start: event.start,
        );
        if (reserved.contains(key)) continue;
        if (best == null || event.start.isBefore(best.start)) {
          best = (start: event.start, title: title);
        }
      }
    }
  }
  return best;
}

/// Performer names in one programme text (a recorded
/// title's description / long description), read
/// conservatively: names are only taken from a cast
/// list in a label position — a 【出演】-style bracketed
/// section, an 出演/出演者 label at a line start or
/// right after a sentence end, or a ▼-headed line
/// shaped like a name list (the form the extended-event
/// text uses on the movie and CS channels). A sentence
/// that merely mentions 出演 (「○○が出演する」) yields
/// nothing. Within a list,
/// names are split on 、，,／/ and whitespace (・ is
/// kept inside a name: it belongs to foreign names
/// written in katakana more often than it separates
/// Japanese ones), a parenthesised role note is cut,
/// and a token is kept only when it reads as a name:
/// 2–16 characters (a katakana foreign name with its
/// ・ runs longer than a Japanese name), no digits, and
/// at least one hiragana / katakana / kanji character —
/// which keeps Latin junk (initials, unit
/// abbreviations) out.
List<String> korosukeCastNames(String? text) {
  if (text == null || text.trim().isEmpty) return const [];
  final names = <String>[];
  final seen = <String>{};
  for (final segment in _korosukeCastSegments(text)) {
    for (final token in segment.split(RegExp(r'[、，,／/\s]+'))) {
      final name = _korosukeCleanCastToken(token);
      if (name != null && seen.add(name)) names.add(name);
    }
  }
  return names;
}

/// The cast-list segments of [text] (see
/// [korosukeCastNames] for the shapes recognised). A
/// segment ends at the next section bracket, at a
/// sentence end, or at the line's end.
Iterable<String> _korosukeCastSegments(String text) sync* {
  for (final rawLine in text.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    // Bracketed sections anywhere in the line:
    // 【出演】A、B【スタッフ】… — the segment runs to
    // the next section bracket or the sentence end.
    for (final match in RegExp(
      r'[【［\[]出演(?:者)?[】］\]]',
    ).allMatches(line)) {
      var segment = line.substring(match.end);
      final nextSection = segment.indexOf('【');
      if (nextSection >= 0) segment = segment.substring(0, nextSection);
      final sentenceEnd = segment.indexOf('。');
      if (sentenceEnd >= 0) segment = segment.substring(0, sentenceEnd);
      yield segment;
    }
    // The label form: 出演：A、B at a line start, or
    // right after a sentence end where the extended
    // text joins its items with 。.
    for (final match in RegExp(
      r'(?:^|。)\s*出演(?:者)?\s*[：:]\s*',
    ).allMatches(line)) {
      var segment = line.substring(match.end);
      final sentenceEnd = segment.indexOf('。');
      if (sentenceEnd >= 0) segment = segment.substring(0, sentenceEnd);
      yield segment;
    }
    // A ▼-headed name list: ▼A、B、C. Other ▼ lines
    // (plot notes, staff) are filtered by the name
    // validation in korosukeCastNames, and a ▼ line
    // with no 、 is not a list at all.
    if (line.startsWith('▼')) {
      final segment = line.substring(1);
      if (segment.contains('、') && !segment.contains('。')) {
        yield segment;
      }
    }
  }
}

/// One cast-list token cleaned into a performer name,
/// or null when the token does not read as one (see
/// [korosukeCastNames] for the rules).
String? _korosukeCleanCastToken(String token) {
  var t = token.trim();
  // A role note in parentheses ends the name:
  // 田中一郎（主演）/ 鈴木花子(ヒロイン).
  for (final open in ['（', '(']) {
    final at = t.indexOf(open);
    if (at >= 0) t = t.substring(0, at);
  }
  t = t
      .replaceAll(RegExp(r'^[「『【［\[\]】』」・\s]+'), '')
      .replaceAll(RegExp(r'[」』】］\)\s]+$'), '')
      .trim();
  if (t.endsWith('ほか')) t = t.substring(0, t.length - 2);
  const notNames = {
    '出演',
    '出演者',
    '司会',
    '進行',
    'ゲスト',
    'ナレーション',
    'ナレーター',
    '語り',
    '声',
    '解説',
    '実況',
    '主演',
    '他',
    'ほか',
    'など',
  };
  if (notNames.contains(t)) return null;
  final runes = t.runes.toList();
  if (runes.length < 2 || runes.length > 16) return null;
  var hasJapanese = false;
  for (final rune in runes) {
    if (rune >= 0x30 && rune <= 0x39) return null; // halfwidth digit
    if (rune >= 0xFF10 && rune <= 0xFF19) return null; // fullwidth digit
    if ((rune >= 0x3040 && rune <= 0x30FF) ||
        (rune >= 0x4E00 && rune <= 0x9FFF)) {
      hasJapanese = true;
    }
  }
  if (!hasJapanese) return null;
  return t;
}

/// The performers the viewer keeps meeting: names read
/// from the recorded [titles]' descriptions (see
/// [korosukeCastNames]) that appear in at least
/// [korosukeFrequentCastMinTitles] distinct titles,
/// most frequent first (name order breaks ties, so the
/// result is the same whenever the same library meets
/// it). A name repeated inside one title counts once
/// for that title.
List<String> korosukeFrequentCast(List<RecordedTitle> titles) {
  final counts = <String, int>{};
  for (final title in titles) {
    final inTitle = <String>{
      ...korosukeCastNames(title.description),
      ...korosukeCastNames(title.longDescription),
    };
    for (final name in inTitle) {
      counts[name] = (counts[name] ?? 0) + 1;
    }
  }
  final frequent = [
    for (final entry in counts.entries)
      if (entry.value >= korosukeFrequentCastMinTitles) entry.key,
  ];
  frequent.sort((a, b) {
    final byCount = counts[b]!.compareTo(counts[a]!);
    return byCount != 0 ? byCount : a.compareTo(b);
  });
  return frequent;
}

/// The texts of one guide event a familiar face is
/// searched in: the outline and the extended texts —
/// the fields a viewer would read the cast from (the
/// same set the auto record keyword search reads, minus
/// the title: a name in a title is a different signal).
Iterable<String?> _korosukeEventTexts(EpgEvent event) sync* {
  yield event.shortText;
  yield event.description;
  yield event.cast;
  yield event.extendedText;
  for (final item in event.extendedItems) {
    yield item.value;
  }
}

/// The next programme with a familiar face: the
/// earliest programme starting within
/// [korosukeCastProgrammeWindow] whose outline or cast
/// text names one of [frequentCast] (see
/// [korosukeFrequentCast]), and which is not already
/// reserved. Programmes are walked in start order and
/// names in the given (most-frequent-first) order, so
/// the pick is deterministic.
({String name, DateTime start, String title})? korosukeCastProgramme(
  List<EpgGuide> guides,
  List<RecordSchedule> schedules,
  List<String> frequentCast,
  DateTime now,
) {
  if (frequentCast.isEmpty) return null;
  final reserved = _korosukeReservedKeys(schedules);
  final horizon = now.add(korosukeCastProgrammeWindow);
  final candidates = <({EpgEvent event, int broadcastingType})>[];
  for (final guide in guides) {
    for (final service in guide.services) {
      for (final event in service.events) {
        final title = event.title;
        if (title == null || title.trim().isEmpty) continue;
        if (!event.start.isAfter(now) || event.start.isAfter(horizon)) {
          continue;
        }
        final key = autoRecordProgrammeKey(
          broadcastingType: guide.broadcastingType,
          serviceId: service.channel.serviceId,
          start: event.start,
        );
        if (reserved.contains(key)) continue;
        candidates.add((
          event: event,
          broadcastingType: guide.broadcastingType,
        ));
      }
    }
  }
  candidates.sort((a, b) => a.event.start.compareTo(b.event.start));
  for (final candidate in candidates) {
    final texts = [
      for (final text in _korosukeEventTexts(candidate.event)) ?text,
    ];
    if (texts.isEmpty) continue;
    for (final name in frequentCast) {
      if (texts.any((text) => text.contains(name))) {
        return (
          name: name,
          start: candidate.event.start,
          title: candidate.event.title!,
        );
      }
    }
  }
  return null;
}

/// A programme title as a bubble news line carries it:
/// leading broadcast marks ([新], 【字】, [無料], … — a
/// bracketed group of up to four characters) are
/// stripped, and a title longer than
/// [korosukeLineTitleMaxRunes] is cut with an ellipsis.
String korosukeLineTitle(String title) {
  var t = title.trim();
  final mark = RegExp(r'^(?:\[([^\]]{1,4})\]|【([^】]{1,4})】|［([^］]{1,4})］)\s*');
  while (true) {
    final match = mark.firstMatch(t);
    if (match == null) break;
    t = t.substring(match.end).trim();
  }
  final runes = t.runes.toList();
  if (runes.length > korosukeLineTitleMaxRunes) {
    t = '${String.fromCharCodes(runes.take(korosukeLineTitleMaxRunes))}…';
  }
  return t;
}

/// 今日 / 明日 / 明後日 for [start] seen from [now], by
/// JST calendar day; further out (neither news window
/// reaches it) falls back to the date itself.
String _korosukeDayWord(DateTime start, DateTime now) {
  final a = jstWallClock(now);
  final b = jstWallClock(start);
  final days = DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
  return switch (days) {
    0 => '今日',
    1 => '明日',
    2 => '明後日',
    _ => '${b.month}/${b.day}',
  };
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
    this.autoRecordConflictCount,
    this.newProgrammeStart,
    this.newProgrammeTitle,
    this.castPerformerName,
    this.castProgrammeStart,
    this.castProgrammeTitle,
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

  /// Programmes the latest auto record check left
  /// unrecorded over a conflict (see
  /// [korosukeLatestCheckConflictCount]); null when no
  /// recent check batch is known.
  final int? autoRecordConflictCount;

  /// The next new programme in the held guide (see
  /// [korosukeNewProgramme]).
  final DateTime? newProgrammeStart;
  final String? newProgrammeTitle;

  /// The next programme with a familiar face (see
  /// [korosukeCastProgramme]): the performer's name,
  /// and the programme's start and title.
  final String? castPerformerName;
  final DateTime? castProgrammeStart;
  final String? castProgrammeTitle;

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
/// order: what a check just reserved, what the check
/// left unrecorded over a conflict, the next new
/// programme, the next programme with a familiar face,
/// today's reservations, unwatched recordings, a low
/// disk, and always the time-of-day greeting last.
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
  // The same check's other news, right after its
  // reservations: what it had to leave unrecorded.
  // The detail (which programmes, against what) lives
  // on the rules screen's check result; the bubble
  // only carries the count.
  final conflictCount = facts.autoRecordConflictCount;
  if (conflictCount != null && conflictCount > 0) {
    lines.add('おまかせ録画で $conflictCount 件、競合で見送ったナリ');
  }
  final newTitle = facts.newProgrammeTitle?.trim();
  final newStart = facts.newProgrammeStart;
  if (newTitle != null && newTitle.isNotEmpty && newStart != null) {
    lines.add(
      '${_korosukeDayWord(newStart, now)} ${formatTimeJst(newStart)} から'
      '新番組『${korosukeLineTitle(newTitle)}』が始まるナリ',
    );
  }
  final castName = facts.castPerformerName?.trim();
  final castTitle = facts.castProgrammeTitle?.trim();
  final castStart = facts.castProgrammeStart;
  if (castName != null &&
      castName.isNotEmpty &&
      castTitle != null &&
      castTitle.isNotEmpty &&
      castStart != null) {
    lines.add(
      'よく見てる $castNameさんが出る『${korosukeLineTitle(castTitle)}』が'
      '${_korosukeDayWord(castStart, now)} ${formatTimeJst(castStart)} からあるナリよ',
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
