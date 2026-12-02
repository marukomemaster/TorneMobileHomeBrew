/// Startup screen setting row (owner request,
/// 2026-12-02): the settings tile shows the choice in
/// force, and its picker dialog stores a new choice by
/// name. The policy and the tab application are pinned
/// in startup_screen_policy_test.dart; the design lives
/// in ui/startup_screen_policy.dart.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/settings_screen.dart';
import 'package:tmhb/ui/startup_screen_policy.dart';

void main() {
  late InMemoryKeyValueStore keyValues;

  setUp(() {
    keyValues = InMemoryKeyValueStore();
  });

  Future<void> pumpSetting(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [keyValueStoreProvider.overrideWithValue(keyValues)],
        child: const MaterialApp(
          home: Scaffold(body: StartupScreenSetting()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('with nothing stored the row shows the home choice', (
    tester,
  ) async {
    await pumpSetting(tester);
    expect(find.text('起動時に開く画面'), findsOneWidget);
    expect(find.text('現在：ホーム（標準）（次回起動時から反映されます）'), findsOneWidget);
  });

  testWidgets('a stored choice is the one the row shows', (tester) async {
    await keyValues.write(startupScreenStorageKey, 'epg');
    await pumpSetting(tester);
    expect(find.text('現在：番組表（次回起動時から反映されます）'), findsOneWidget);
  });

  testWidgets('picking a screen in the dialog stores it by name', (
    tester,
  ) async {
    await pumpSetting(tester);
    await tester.tap(find.text('起動時に開く画面'));
    await tester.pumpAndSettle();
    // The dialog lists every choice, home first.
    for (final screen in StartupScreen.values) {
      expect(find.text(screen.label), findsWidgets);
    }
    await tester.tap(find.text('録画済み'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('現在：録画済み（次回起動時から反映されます）'), findsOneWidget);
    expect(await keyValues.read(startupScreenStorageKey), 'titles');
  });

  testWidgets('cancelling the dialog keeps the stored choice', (
    tester,
  ) async {
    await keyValues.write(startupScreenStorageKey, 'live');
    await pumpSetting(tester);
    await tester.tap(find.text('起動時に開く画面'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('現在：TV視聴（次回起動時から反映されます）'), findsOneWidget);
    expect(await keyValues.read(startupScreenStorageKey), 'live');
  });
}
