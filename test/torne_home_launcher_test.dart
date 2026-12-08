/// The torne-style home launcher (owner request 2026-12-01,
/// stage 1): with the reskin in force the home tab is the
/// official app's round-button launcher — the five main
/// destinations, the side column (予約 / おまかせ / 設定) and
/// the HDD chip — and its buttons land where the classic
/// tabs land. With the reskin off, the home tab is the
/// status list it has always been.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/auto_record_providers.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/home_screen.dart';
import 'package:tmhb/ui/torne_style_policy.dart';

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:test',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

const _deviceInfo = DeviceInfo(name: 'nasne2', softwareVersion: '2.60');

const _hddDetails = [
  HddDetail(
    HddEntry(id: 0, internal: true, mounted: true, registered: true),
    HddInfo(
      id: 0,
      internal: true,
      format: 'xfs',
      name: '',
      usedBytes: 2,
      freeBytes: 98,
      totalBytes: 100,
    ),
  ),
];

/// A titles notifier with a fixed, complete list, for
/// the Korosuke bubble's unwatched count.
class _StaticTitlesNotifier extends TitlesNotifier {
  _StaticTitlesNotifier(super.reg, this.titles);

  final List<RecordedTitle> titles;

  @override
  Stream<TitleListProgress> build() =>
      Stream.value(TitleListProgress(titles, complete: true));
}

/// An auto record log with fixed entries, for the
/// Korosuke bubble's latest-check line.
class _FixedLog extends AutoRecordLogNotifier {
  _FixedLog(this.entries);

  final List<AutoRecordLogEntry> entries;

  @override
  List<AutoRecordLogEntry> build() => entries;
}

Future<ProviderContainer> _pumpHome(
  WidgetTester tester, {
  required bool torne,
  Size size = const Size(390, 844),
  List<RecordSchedule> schedules = const [],
  List<RecordedTitle> titles = const [],
  List<AutoRecordLogEntry> logEntries = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      torneStyleProvider.overrideWithValue(torne),
      registrationStoreProvider.overrideWithValue(
        InMemoryRegistrationStore(const [_reg]),
      ),
      deviceInfoProvider.overrideWith((ref, reg) async => _deviceInfo),
      hddDetailsProvider.overrideWith((ref, reg) async => _hddDetails),
      schedulesProvider.overrideWith((ref, reg) async => schedules),
      titlesProvider.overrideWith2((reg) => _StaticTitlesNotifier(reg, titles)),
      autoRecordLogProvider.overrideWith(() => _FixedLog(logEntries)),
      liveStatusProvider.overrideWith(
        (ref, reg) async => const LiveStatus(sections: {}, raw: {}),
      ),
      recNgProvider.overrideWith((ref, reg) async => <RecNgItem>[]),
      networkInfoProvider.overrideWith(
        (ref, reg) async => const NetworkInfo(
          macAddr: '00:11:22:33:44:55',
          ipv4Addr: '192.0.2.1',
        ),
      ),
      bcasInfoProvider.overrideWith((ref, reg) async => const BcasInfo()),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: HomeScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('the launcher shows the four destinations, the side '
      'column and the HDD chip', (tester) async {
    await _pumpHome(tester, torne: true);

    for (final label in ['TV', 'VIDEO', 'GUIDE', 'SEARCH']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    for (final label in ['テレビ', 'ビデオ', 'バングミヒョウ', 'バングミケンサク']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // The side column: reservations, auto record, settings.
    for (final label in ['予約', 'おまかせ', '設定']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // The HDD chip: 98 of 100 bytes free — the official
    // app's chip reads remaining, not used — over the
    // unit name.
    expect(find.text('98%'), findsOneWidget);
    expect(find.text('nasne2'), findsOneWidget);
    // The status list moved behind the unit detail link.
    expect(find.text('本体情報を見る'), findsOneWidget);
    expect(find.text('ライブ状態'), findsNothing);
  });

  testWidgets('the buttons carry the official-app diameters', (tester) async {
    await _pumpHome(tester, torne: true);

    // The glossy button draws its icon at 0.44 of the
    // diameter, so the icon's size pins the button's:
    // big 68 (was 88) and small 48 (was 56), the ratios
    // measured from the owner's side-by-side photos of
    // this home and the official app's (2026-12-02).
    expect(
      tester.getSize(find.byIcon(Icons.tv)).width,
      closeTo(torneHomeBigButtonSize * 0.44, 0.6),
    );
    expect(
      tester.getSize(find.byIcon(Icons.event_note)).width,
      closeTo(torneHomeSmallButtonSize * 0.44, 0.6),
    );
  });

  testWidgets('the launcher group floats with the spare space '
      'split around it', (tester) async {
    await _pumpHome(tester, torne: true);

    // The spare height no longer collects in one void:
    // there is real space both between the Korosuke
    // bubble and the first button and between the last
    // button and the unit detail link, and neither gap
    // dwarfs the other (the policy splits the spare 5:4).
    // The group still sits in the lower half of the
    // screen, thumb-near (owner report 2026-12-02: the
    // bottom-anchored build left one big void in the
    // middle and read as unbalanced).
    final bubbleBottom = tester.getBottomLeft(find.textContaining('ナリ')).dy;
    final tvTop = tester.getTopLeft(find.byIcon(Icons.tv)).dy;
    final gapAbove = tvTop - bubbleBottom;
    // The last big button is SEARCH in the light edition
    // (no ranking button); it ends the group.
    final lastBottom = tester.getBottomLeft(find.byIcon(Icons.search)).dy;
    final linkTop = tester.getTopLeft(find.text('本体情報を見る')).dy;
    final gapBelow = linkTop - lastBottom;
    expect(gapAbove, greaterThan(60));
    expect(gapBelow, greaterThan(60));
    expect(gapAbove, lessThan(gapBelow * 2));
    expect(gapBelow, lessThan(gapAbove * 2));
    expect((tvTop + lastBottom) / 2, greaterThan(844 / 2));
  });

  testWidgets('a short screen scrolls the launcher instead of '
      'overflowing', (tester) async {
    await _pumpHome(tester, torne: true, size: const Size(390, 480));

    expect(tester.takeException(), isNull);
    for (final label in ['TV', 'VIDEO', 'GUIDE', 'SEARCH']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('a big button switches to its tab', (tester) async {
    final container = await _pumpHome(tester, torne: true);

    await tester.tap(find.byIcon(Icons.tv));
    await tester.pump();
    expect(container.read(tabIndexProvider), AppTabs.live);

    await tester.tap(find.byIcon(Icons.movie));
    await tester.pump();
    expect(container.read(tabIndexProvider), AppTabs.titles);
  });

  testWidgets('the unit detail link opens the status list', (tester) async {
    await _pumpHome(tester, torne: true);

    await tester.tap(find.text('本体情報を見る'));
    await tester.pumpAndSettle();
    expect(find.text('本体情報'), findsWidgets);
    expect(find.text('ライブ状態'), findsOneWidget);
  });

  testWidgets('without the reskin the home tab is the status list', (
    tester,
  ) async {
    await _pumpHome(tester, torne: false);

    expect(find.text('本体情報'), findsOneWidget);
    expect(find.text('ライブ状態'), findsOneWidget);
    expect(find.text('RANKING'), findsNothing);
    expect(find.text('本体情報を見る'), findsNothing);
    // No Korosuke bubble outside the reskin.
    expect(find.text('コロ助'), findsNothing);
  });

  testWidgets('the Korosuke bubble greets when nothing else applies', (
    tester,
  ) async {
    await _pumpHome(tester, torne: true);

    expect(find.text('コロ助'), findsOneWidget);
    // The greeting is the one candidate, so there is no
    // cycle counter; which greeting depends on the hour,
    // so only its ナリ ending is pinned here (the bands
    // themselves are the policy tests' business).
    final greeting = find.textContaining('ナリ');
    expect(greeting, findsOneWidget);
    // The bubble sits in the top space, above the
    // launcher's first button.
    final bubbleTop = tester.getTopLeft(find.text('コロ助')).dy;
    final tvTop = tester.getTopLeft(find.byIcon(Icons.tv)).dy;
    expect(bubbleTop, lessThan(tvTop));
  });

  testWidgets('the Korosuke bubble avatar is the bundled face photo', (
    tester,
  ) async {
    await _pumpHome(tester, torne: true);

    // The avatar is the owner-supplied face photo bundled
    // as an asset (2026-12-02), not the drawn コ disc;
    // the name label beside the bubble stays.
    final avatar = find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName == korosukeAvatarAsset,
    );
    expect(avatar, findsOneWidget);
    expect(find.text('コロ助'), findsOneWidget);
  });

  testWidgets('the Korosuke bubble reports the latest check and '
      'a tap cycles to the next line', (tester) async {
    final now = DateTime.now();
    await _pumpHome(
      tester,
      torne: true,
      titles: const [
        RecordedTitle(id: '1', title: '未視聴 A', newFlag: true),
        RecordedTitle(id: '2', title: '未視聴 B', newFlag: true),
        RecordedTitle(id: '3', title: '視聴済み'),
      ],
      logEntries: [
        AutoRecordLogEntry(
          at: now,
          regName: _reg.friendlyName,
          kind: AutoRecordLogKind.reserved,
          title: 'ドキュメント72時間',
          channelName: 'NHK総合',
          start: now.add(const Duration(hours: 1)),
          ruleText: 'キーワード「72時間」',
        ),
      ],
    );

    // First candidate: the reservation the latest check
    // made. Three candidates in all (this, the unwatched
    // count, the greeting), so the counter shows.
    expect(find.text('おまかせで『ドキュメント72時間』を予約しといたナリ'), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);

    await tester.tap(find.text('おまかせで『ドキュメント72時間』を予約しといたナリ'));
    await tester.pump();
    expect(find.text('まだ見てない録画が 2 件あるナリ'), findsOneWidget);
    expect(find.text('2/3'), findsOneWidget);
  });
}
