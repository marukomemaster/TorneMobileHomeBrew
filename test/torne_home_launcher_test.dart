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
      usedBytes: 98,
      freeBytes: 2,
      totalBytes: 100,
    ),
  ),
];

Future<ProviderContainer> _pumpHome(
  WidgetTester tester, {
  required bool torne,
}) async {
  tester.view.physicalSize = const Size(390, 844);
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
  testWidgets('the launcher shows the five destinations, the side '
      'column and the HDD chip', (tester) async {
    await _pumpHome(tester, torne: true);

    for (final label in ['TV', 'VIDEO', 'GUIDE', 'SEARCH', 'RANKING']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    for (final label in ['テレビ', 'ビデオ', 'バングミヒョウ', 'バングミケンサク', 'ランキング']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // The side column: reservations, auto record, settings.
    for (final label in ['予約', 'おまかせ', '設定']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // The HDD chip: 98 of 100 bytes used, over the unit name.
    expect(find.text('98%'), findsOneWidget);
    expect(find.text('nasne2'), findsOneWidget);
    // The status list moved behind the unit detail link.
    expect(find.text('本体情報を見る'), findsOneWidget);
    expect(find.text('ライブ状態'), findsNothing);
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
  });
}
