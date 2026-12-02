/// Search tab tests (owner request 2026-12-02): the app
/// shell carries a seventh destination, programme search,
/// between the guide and settings. The content tabs keep
/// the indices they have always had — the startup screen
/// choice stores indices 0–4 by name and must keep opening
/// the same screens — the search tab hosts the existing
/// EpgSearchScreen unchanged, and that screen is built
/// lazily so its autofocused keyword field cannot take
/// focus (and raise the keyboard) over the home tab at
/// launch.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/bs_epg_providers.dart';
import 'package:tmhb/app/cs_epg_providers.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/app_shell.dart';
import 'package:tmhb/ui/epg_search_screen.dart';
import 'package:tmhb/ui/torne_style_policy.dart';
import 'package:tmhb/ui/widgets.dart';

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:search-tab',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

class _StaticTitlesNotifier extends TitlesNotifier {
  _StaticTitlesNotifier(super.reg);

  @override
  Stream<TitleListProgress> build() =>
      Stream.value(TitleListProgress(const [], complete: true));
}

Future<void> _pumpShell(
  WidgetTester tester, {
  bool withDevice = false,
  Size physical = const Size(780, 1688),
}) async {
  tester.view.physicalSize = physical;
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        torneStyleProvider.overrideWithValue(false),
        if (withDevice) ...[
          registrationStoreProvider.overrideWithValue(
            InMemoryRegistrationStore(const [_reg]),
          ),
          deviceInfoProvider.overrideWith(
            (ref, reg) async =>
                const DeviceInfo(name: 'nasne', softwareVersion: '2.60'),
          ),
          hddDetailsProvider.overrideWith(
            (ref, reg) async => const <HddDetail>[],
          ),
          schedulesProvider.overrideWith(
            (ref, reg) async => <RecordSchedule>[],
          ),
          titlesProvider.overrideWith2((reg) => _StaticTitlesNotifier(reg)),
          epgGuideProvider.overrideWith(
            (ref, reg) async =>
                const EpgGuide(broadcastingType: 2, services: []),
          ),
          bsEpgGuideProvider.overrideWith(
            (ref, reg) async =>
                const EpgGuide(broadcastingType: 3, services: []),
          ),
          csEpgGuideProvider.overrideWith(
            (ref, reg) async =>
                const EpgGuide(broadcastingType: 4, services: []),
          ),
        ],
      ],
      child: const MaterialApp(home: AppShell()),
    ),
  );
  // Bounded pumps, as in the shell's other tests: several
  // tabs' providers settle (or fail) in real async.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _barLabel(String label) => find.descendant(
  of: find.byType(NavigationBar),
  matching: find.text(label),
);

void main() {
  test('tab indices: content tabs unchanged, search before settings', () {
    expect(AppTabs.home, 0);
    expect(AppTabs.live, 1);
    expect(AppTabs.schedules, 2);
    expect(AppTabs.titles, 3);
    expect(AppTabs.epg, 4);
    expect(AppTabs.search, 5);
    expect(AppTabs.settings, 6);
  });

  testWidgets('bottom bar shows seven destinations in order', (tester) async {
    await _pumpShell(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byType(NavigationDestination),
      ),
      findsNWidgets(7),
    );
    const labels = ['ホーム', 'TV視聴', '予約', '録画済み', '番組表', '検索', '設定'];
    var lastDx = -1.0;
    for (final label in labels) {
      final finder = _barLabel(label);
      expect(finder, findsOneWidget, reason: label);
      final dx = tester.getTopLeft(finder).dx;
      expect(dx, greaterThan(lastDx), reason: '$label is in order');
      lastDx = dx;
    }
  });

  testWidgets('rail shows seven destinations including search', (
    tester,
  ) async {
    await _pumpShell(tester, physical: const Size(2000, 1400));
    expect(find.byType(NavigationRail), findsOneWidget);
    // The rail renders its destinations internally, so
    // the seven destinations are counted by their labels.
    for (final label in ['ホーム', 'TV視聴', '予約', '録画済み', '番組表', '検索', '設定']) {
      expect(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text(label),
        ),
        findsOneWidget,
        reason: label,
      );
    }
  });

  testWidgets('search tab shows the register guidance with no device', (
    tester,
  ) async {
    await _pumpShell(tester);
    await tester.tap(_barLabel('検索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppShell)),
    );
    expect(container.read(tabIndexProvider), AppTabs.search);
    expect(find.byType(NoDeviceView), findsOneWidget);
    expect(find.byType(EpgSearchScreen), findsNothing);
  });

  testWidgets('search tab hosts the search screen, built lazily', (
    tester,
  ) async {
    await _pumpShell(tester, withDevice: true);
    // Not built before the tab is first opened — not even
    // offstage — so its autofocused field cannot take
    // focus at launch.
    expect(find.byType(EpgSearchScreen, skipOffstage: false), findsNothing);

    await tester.tap(_barLabel('検索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppShell)),
    );
    expect(container.read(tabIndexProvider), AppTabs.search);
    expect(find.byType(EpgSearchScreen), findsOneWidget);
    expect(find.text('番組検索'), findsOneWidget);

    // Once opened it stays built (and keeps its state)
    // like every other tab.
    await tester.tap(_barLabel('ホーム'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(EpgSearchScreen, skipOffstage: false), findsOneWidget);
  });
}
