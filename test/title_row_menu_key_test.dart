/// The recorded-titles list and the remote's menu key
/// (owner request 2026-11-29): while a row holds the
/// focus, the Fire TV remote's menu (≡) button — Android
/// KEYCODE_MENU, delivered to Flutter as
/// LogicalKeyboardKey.contextMenu — opens the row's own
/// menu, the same 再生 / 削除 menu a right click or a
/// long press opens, and 削除 still goes through the
/// existing confirmation. With focus anywhere else the
/// key opens nothing.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/titles_screen.dart';

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:test',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

/// A titles notifier serving one fixed, complete stage —
/// the override stand-in for the device-backed load.
class _StaticTitlesNotifier extends TitlesNotifier {
  _StaticTitlesNotifier(super.reg, this.titles);

  final List<RecordedTitle> titles;

  @override
  Stream<TitleListProgress> build() =>
      Stream.value(TitleListProgress(titles, complete: true));
}

Future<void> _pumpTitles(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final start = DateTime.parse('2026-11-28T09:29:00+09:00');
  final titles = [
    RecordedTitle(
      id: '1',
      title: '最初の番組',
      scheduledStart: start,
      scheduledDurationSeconds: 30 * 60,
      channelName: 'NHK総合1・札幌',
    ),
    RecordedTitle(
      id: '2',
      title: '次の番組',
      scheduledStart: start,
      scheduledDurationSeconds: 30 * 60,
      channelName: 'NHK総合1・札幌',
    ),
  ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        registrationStoreProvider.overrideWithValue(
          InMemoryRegistrationStore(const [_reg]),
        ),
        titlesProvider.overrideWith2(
          (reg) => _StaticTitlesNotifier(reg, titles),
        ),
        titleCountsProvider.overrideWith(
          (ref, reg) async => TitleCounts(titles.length, 3000),
        ),
        channelsProvider.overrideWith((ref, reg) async => <Channel>[]),
        titleThumbnailProvider.overrideWith((ref, key) async => null),
        credentialSummaryProvider.overrideWith((ref) async => null),
      ],
      child: const MaterialApp(home: TitlesScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

/// Whether the remote's focus currently sits inside
/// [rect], read from the primary focus's own box.
bool _focusInside(WidgetTester tester, Rect rect) {
  final focusContext = FocusManager.instance.primaryFocus?.context;
  final box = focusContext?.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return false;
  return rect.contains(box.localToGlobal(box.size.center(Offset.zero)));
}

/// Puts the remote's focus on the row [row] names. The
/// screen on its own holds no autofocus — in the app the
/// shell's navigation carries the initial focus and the
/// D-pad walks in from there — so the test seeds the
/// focus the shell would provide, on the row tile's own
/// focus node (read through the tile's content, whose
/// nearest focus ancestor is the tile's). From the seed,
/// movement between rows is the D-pad's, as on the unit.
Future<void> _focusRow(WidgetTester tester, Finder row) async {
  final content = find.descendant(of: row, matching: find.byType(Text)).first;
  Focus.of(tester.element(content)).requestFocus();
  await tester.pump();
}

void main() {
  testWidgets('the menu key opens the focused row\'s menu, and 削除 '
      'still asks first', (tester) async {
    await _pumpTitles(tester);

    // Nothing focused yet: the key opens nothing.
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.text('削除'), findsNothing);

    // Focus the first row.
    final firstRow = tester.getRect(find.byType(ListTile).first);
    await _focusRow(tester, find.byType(ListTile).first);
    expect(_focusInside(tester, firstRow), isTrue);

    // The menu key opens the row's menu — the same two
    // entries the long press offers.
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.text('再生'), findsOneWidget);
    expect(find.text('削除'), findsOneWidget);

    // 削除 runs the existing flow: the confirmation asks
    // before anything is deleted.
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('タイトルを削除'), findsOneWidget);
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('the menu key on the second row opens that row\'s menu, '
      'not the first\'s', (tester) async {
    await _pumpTitles(tester);

    // From the first row, one D-pad step down reaches
    // the second — the remote's own way between rows.
    final rows = find.byType(ListTile);
    final secondRow = tester.getRect(rows.at(1));
    await _focusRow(tester, rows.first);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_focusInside(tester, secondRow), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.text('削除'), findsOneWidget);
    // The menu is anchored at the focused row: its top
    // edge sits at or below the row's own top.
    final menuTop = tester
        .getTopLeft(find.byType(PopupMenuItem<String>).first)
        .dy;
    expect(menuTop, greaterThanOrEqualTo(secondRow.top));
  });
}
