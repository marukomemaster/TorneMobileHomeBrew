/// Auto record editor match-preview and search
/// handover tests (user-fork addition, owner request
/// 2026-12-03): the rule editor lists the programmes
/// its conditions match in the held guide — the
/// owner's case is a person's name, which lives in
/// the cast — and the programme search hands its
/// keyword and genre to a new rule, whose preview is
/// then already showing what the search found.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/bs_epg_providers.dart';
import 'package:tmhb/app/cs_epg_providers.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/auto_record_screen.dart';
import 'package:tmhb/ui/epg_search_screen.dart';

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:omakase-preview',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

const _channel = Channel(
  broadcastingType: 2,
  networkId: 1,
  transportStreamId: 1,
  serviceId: 100,
  serviceType: 1,
  channelNumber: 1,
  serviceName: 'テスト放送',
);

/// The held guide the screens read: three future
/// programmes whose cast names 深津絵里 (the owner's
/// case), one unrelated programme, and one that has
/// already ended — the preview must never show it,
/// because a reservation can only cover the future.
EpgGuide _guide() {
  final now = DateTime.now();
  DateTime inHours(int hours) => now.add(Duration(hours: hours));
  return EpgGuide(
    broadcastingType: 2,
    services: [
      EpgServiceGuide(
        channel: _channel,
        events: [
          EpgEvent(
            eventId: 1,
            start: inHours(2),
            duration: const Duration(minutes: 54),
            title: '踊る大捜査線 #5',
            cast: '深津絵里',
            genreLevel1: 3,
          ),
          EpgEvent(
            eventId: 2,
            start: inHours(3),
            duration: const Duration(minutes: 54),
            title: '踊る大捜査線 #6',
            cast: '深津絵里',
            genreLevel1: 3,
          ),
          EpgEvent(
            eventId: 3,
            start: inHours(4),
            duration: const Duration(minutes: 45),
            title: '末っ子長男姉三人',
            cast: '深津絵里',
            genreLevel1: 3,
          ),
          EpgEvent(
            eventId: 4,
            start: inHours(5),
            duration: const Duration(minutes: 30),
            title: '関係ない番組',
            cast: '別人',
            genreLevel1: 5,
          ),
          EpgEvent(
            eventId: 5,
            start: now.subtract(const Duration(hours: 1)),
            duration: const Duration(minutes: 30),
            title: '終わった番組',
            cast: '深津絵里',
            genreLevel1: 3,
          ),
        ],
      ),
    ],
  );
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(780, 1688);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        registrationStoreProvider.overrideWithValue(
          InMemoryRegistrationStore(const [_reg]),
        ),
        epgGuideProvider.overrideWith((ref, reg) async => _guide()),
        bsEpgGuideProvider.overrideWith(
          (ref, reg) async => const EpgGuide(broadcastingType: 3, services: []),
        ),
        csEpgGuideProvider.overrideWith(
          (ref, reg) async => const EpgGuide(broadcastingType: 4, services: []),
        ),
        schedulesProvider.overrideWith(
          (ref, reg) async => const <RecordSchedule>[],
        ),
      ],
      child: MaterialApp(home: home),
    ),
  );
  await tester.pumpAndSettle();
}

/// Scrolls the editor's list until the preview
/// section's heading is on screen.
Future<void> _scrollToPreview(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text('この条件に合う番組'),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  group('rule editor match preview', () {
    testWidgets('follows the typed keyword: cast matches show, the '
        'ended programme does not', (tester) async {
      await _pump(tester, const AutoRecordRuleEditScreen());
      await tester.enterText(find.byType(TextField).first, '深津絵里');
      // The preview applies the text once typing
      // settles (300 ms debounce).
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await _scrollToPreview(tester);
      expect(find.text('3 件'), findsOneWidget);
      expect(find.text('踊る大捜査線 #5'), findsOneWidget);
      expect(find.text('踊る大捜査線 #6'), findsOneWidget);
      expect(find.text('末っ子長男姉三人'), findsOneWidget);
      expect(find.text('終わった番組'), findsNothing);
      expect(find.text('関係ない番組'), findsNothing);
    });

    testWidgets('an initial keyword is already applied when the '
        'editor opens', (tester) async {
      await _pump(
        tester,
        const AutoRecordRuleEditScreen(initialKeyword: '深津絵里'),
      );
      await _scrollToPreview(tester);
      expect(find.text('3 件'), findsOneWidget);
      expect(find.text('踊る大捜査線 #5'), findsOneWidget);
    });

    testWidgets('an initial genre alone drives the preview', (
      tester,
    ) async {
      await _pump(
        tester,
        const AutoRecordRuleEditScreen(initialGenreLevel1: 5),
      );
      await _scrollToPreview(tester);
      expect(find.text('1 件'), findsOneWidget);
      expect(find.text('関係ない番組'), findsOneWidget);
      expect(find.text('踊る大捜査線 #5'), findsNothing);
    });

    testWidgets('no conditions yet: the preview explains itself '
        'instead of listing the guide', (tester) async {
      await _pump(tester, const AutoRecordRuleEditScreen());
      await _scrollToPreview(tester);
      expect(
        find.text('キーワードかジャンルを入力すると、番組表から合う番組をここに表示します。'),
        findsOneWidget,
      );
    });
  });

  group('programme search to rule editor', () {
    testWidgets('the button carries the keyword into a new rule, '
        'whose preview shows the matches', (tester) async {
      await _pump(tester, const EpgSearchScreen(reg: _reg));
      // Before any condition, the handover is not
      // offered as an action.
      final button = find.widgetWithText(TextButton, 'この条件でおまかせ録画を作る');
      expect(tester.widget<TextButton>(button).onPressed, isNull);

      await tester.enterText(find.byType(TextField), '深津絵里');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(button).onPressed, isNotNull);

      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(AutoRecordRuleEditScreen), findsOneWidget);
      // The keyword field carries the search's word.
      final keywordField = tester.widget<TextField>(
        find
            .descendant(
              of: find.byType(AutoRecordRuleEditScreen),
              matching: find.byType(TextField),
            )
            .first,
      );
      expect(keywordField.controller!.text, '深津絵里');
      // And the preview is already showing what the
      // search found (the future ones).
      await _scrollToPreview(tester);
      expect(find.text('3 件'), findsOneWidget);
      expect(find.text('踊る大捜査線 #5'), findsOneWidget);
      expect(find.text('終わった番組'), findsNothing);
    });
  });
}
