/// Auto record check result screen tests (user-fork
/// addition): the newest check's stored outcome as the
/// viewer meets it — the rules screen's result section
/// (and its no-result form), and the result screen's
/// conflict list, where each programme left
/// unrecorded stands with the reservation it clashed
/// with.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/auto_record_policy.dart';
import 'package:tmhb/ui/auto_record_screen.dart';

void main() {
  final checkedAt = DateTime(2026, 12, 3, 7, 30);

  AutoRecordCheckResult sampleResult() => AutoRecordCheckResult(
    checkedAt: checkedAt,
    reserved: 2,
    alreadyReserved: 1,
    otherUnitReserved: 1,
    conflictTotal: 3,
    conflicts: [
      AutoRecordCheckConflict(
        title: '深夜アニメ第5話',
        channelName: 'テスト放送',
        start: DateTime(2026, 12, 4, 1, 0),
        end: DateTime(2026, 12, 4, 1, 30),
        ruleText: 'キーワード「アニメ」',
        opponentTitle: '先約の映画',
        opponentStart: DateTime(2026, 12, 4, 0, 30),
        opponentEnd: DateTime(2026, 12, 4, 2, 0),
        regName: 'nasne',
      ),
      AutoRecordCheckConflict(
        title: '朝のドラマ',
        channelName: 'テスト放送２',
        start: DateTime(2026, 12, 4, 8, 0),
        end: DateTime(2026, 12, 4, 8, 45),
        ruleText: 'ジャンル「ドラマ」',
        opponentTitle: 'ニュース特番',
        opponentStart: DateTime(2026, 12, 4, 7, 30),
        opponentEnd: DateTime(2026, 12, 4, 8, 30),
        regName: 'nasne',
      ),
    ],
  );

  testWidgets('the result screen pairs each conflict with its other side', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: AutoRecordCheckResultScreen(result: sampleResult()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The tallies read as one block, duplicates apart.
    expect(find.textContaining('予約できた番組：2 件'), findsOneWidget);
    expect(find.textContaining('すでに予約済みで見送り：1 件'), findsOneWidget);
    expect(
      find.textContaining('もう1台の nasne で予約済みのため見送り：1 件'),
      findsOneWidget,
    );
    expect(find.text('競合で見送った番組（3 件）'), findsOneWidget);
    // Each conflict: the programme, then what held
    // the tuner against it.
    expect(find.text('深夜アニメ第5話'), findsOneWidget);
    expect(find.textContaining('競合：先約の映画'), findsOneWidget);
    expect(find.text('朝のドラマ'), findsOneWidget);
    expect(find.textContaining('競合：ニュース特番'), findsOneWidget);
    expect(find.textContaining('キーワード「アニメ」'), findsOneWidget);
    // The third conflict is folded into the count.
    expect(find.textContaining('ほか 1 件'), findsOneWidget);
  });

  testWidgets('the result screen says so when nothing conflicted', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: AutoRecordCheckResultScreen(
            result: AutoRecordCheckResult(checkedAt: checkedAt, reserved: 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('競合で見送った番組（0 件）'), findsOneWidget);
    expect(find.text('競合で見送った番組はありませんでした。'), findsOneWidget);
  });

  testWidgets('the rules screen shows the stored result section', (
    tester,
  ) async {
    final store = InMemoryKeyValueStore();
    await store.write(
      'auto_record_last_result',
      encodeAutoRecordCheckResult(sampleResult()),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: AutoRecordScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('前回のチェック結果'), findsOneWidget);
    expect(find.textContaining('競合で見送り 3 件'), findsOneWidget);
    // Tapping through opens the full result.
    await tester.tap(find.textContaining('競合で見送り 3 件'));
    await tester.pumpAndSettle();
    expect(find.text('競合で見送った番組（3 件）'), findsOneWidget);
    expect(find.text('深夜アニメ第5話'), findsOneWidget);
  });

  testWidgets('the rules screen says so before any check has run', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
        ],
        child: const MaterialApp(home: AutoRecordScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('前回のチェック結果'), findsOneWidget);
    expect(find.text('まだチェック結果はありません。'), findsOneWidget);
  });
}
