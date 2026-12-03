/// Auto record check result tests (user-fork
/// addition): the stored form of one check's outcome —
/// what it reserved, the conflicts with their other
/// sides, and the two duplicate kinds kept apart —
/// round-trips, and an unreadable store reads as no
/// result rather than failing.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/ui/auto_record_policy.dart';

void main() {
  final at = DateTime(2026, 12, 3, 7, 30);

  AutoRecordCheckConflict conflict(int n) => AutoRecordCheckConflict(
    title: '見送った番組$n',
    channelName: 'テスト放送',
    start: at.add(Duration(hours: n)),
    end: at.add(Duration(hours: n, minutes: 30)),
    ruleText: 'キーワード「アニメ」',
    opponentTitle: '先約の番組$n',
    opponentStart: at.add(Duration(hours: n, minutes: 15)),
    opponentEnd: at.add(Duration(hours: n, minutes: 45)),
    regName: 'nasne',
  );

  test('a result round-trips with its conflicts and counts', () {
    final result = AutoRecordCheckResult(
      checkedAt: at,
      reserved: 2,
      auto: 1,
      errors: 1,
      alreadyReserved: 3,
      otherUnitReserved: 4,
      conflictTotal: 2,
      conflicts: [conflict(1), conflict(2)],
    );
    final decoded = decodeAutoRecordCheckResult(
      encodeAutoRecordCheckResult(result),
    );
    expect(decoded, isNotNull);
    expect(decoded!.checkedAt, at);
    expect(decoded.reserved, 2);
    expect(decoded.auto, 1);
    expect(decoded.errors, 1);
    // The duplicate kinds stay apart through the store.
    expect(decoded.alreadyReserved, 3);
    expect(decoded.otherUnitReserved, 4);
    expect(decoded.conflictTotal, 2);
    expect(decoded.conflictsFolded, 0);
    expect(decoded.conflicts.length, 2);
    final first = decoded.conflicts.first;
    expect(first.title, '見送った番組1');
    expect(first.channelName, 'テスト放送');
    expect(first.start, at.add(const Duration(hours: 1)));
    expect(first.end, at.add(const Duration(hours: 1, minutes: 30)));
    expect(first.ruleText, 'キーワード「アニメ」');
    expect(first.opponentTitle, '先約の番組1');
    expect(first.opponentStart, at.add(const Duration(hours: 1, minutes: 15)));
    expect(first.opponentEnd, at.add(const Duration(hours: 1, minutes: 45)));
    expect(first.regName, 'nasne');
  });

  test('an empty result round-trips', () {
    final decoded = decodeAutoRecordCheckResult(
      encodeAutoRecordCheckResult(AutoRecordCheckResult(checkedAt: at)),
    );
    expect(decoded, isNotNull);
    expect(decoded!.reserved, 0);
    expect(decoded.conflictTotal, 0);
    expect(decoded.conflicts, isEmpty);
    expect(decoded.conflictsFolded, 0);
  });

  test('the folded count is the total minus the stored list', () {
    final result = AutoRecordCheckResult(
      checkedAt: at,
      conflictTotal: 5,
      conflicts: [conflict(1), conflict(2)],
    );
    expect(result.conflictsFolded, 3);
    final decoded = decodeAutoRecordCheckResult(
      encodeAutoRecordCheckResult(result),
    );
    expect(decoded!.conflictTotal, 5);
    expect(decoded.conflictsFolded, 3);
  });

  test('decoding caps the stored list at the cap, keeping the total', () {
    final stored = jsonEncode({
      'at': at.toIso8601String(),
      'conflictTotal': autoRecordCheckConflictCap + 10,
      'conflicts': [
        for (var i = 0; i < autoRecordCheckConflictCap + 10; i++)
          conflict(i).toJson(),
      ],
    });
    final decoded = decodeAutoRecordCheckResult(stored);
    expect(decoded, isNotNull);
    expect(decoded!.conflicts.length, autoRecordCheckConflictCap);
    expect(decoded.conflictTotal, autoRecordCheckConflictCap + 10);
    expect(decoded.conflictsFolded, 10);
  });

  test('an unreadable store reads as no result', () {
    expect(decodeAutoRecordCheckResult(null), isNull);
    expect(decodeAutoRecordCheckResult(''), isNull);
    expect(decodeAutoRecordCheckResult('not json'), isNull);
    expect(decodeAutoRecordCheckResult('[1,2]'), isNull);
    // A result without a parseable check time is no
    // result: it could not be told from a stale one.
    expect(decodeAutoRecordCheckResult('{"reserved": 2}'), isNull);
    expect(decodeAutoRecordCheckResult('{"at": "when?"}'), isNull);
  });

  test('a broken conflict entry is dropped, the result still reads', () {
    final stored = jsonEncode({
      'at': at.toIso8601String(),
      'reserved': 1,
      'conflictTotal': 2,
      'conflicts': [
        {'title': '壊れた行'},
        conflict(3).toJson(),
      ],
    });
    final decoded = decodeAutoRecordCheckResult(stored);
    expect(decoded, isNotNull);
    expect(decoded!.reserved, 1);
    expect(decoded.conflicts.length, 1);
    expect(decoded.conflicts.single.title, '見送った番組3');
  });

  test('negative and non-integer counts read as zero', () {
    final stored = jsonEncode({
      'at': at.toIso8601String(),
      'reserved': -2,
      'dup': 'three',
      'otherDup': 2.5,
    });
    final decoded = decodeAutoRecordCheckResult(stored);
    expect(decoded, isNotNull);
    expect(decoded!.reserved, 0);
    expect(decoded.alreadyReserved, 0);
    expect(decoded.otherUnitReserved, 0);
  });
}
