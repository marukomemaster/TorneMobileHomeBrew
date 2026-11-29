/// The reservation list and the remote's menu key
/// (owner request 2026-11-29): while a row holds the
/// focus, the Fire TV remote's menu (≡) button — Android
/// KEYCODE_MENU, delivered to Flutter as
/// LogicalKeyboardKey.contextMenu — runs the row's
/// confirmed delete, the same confirmation the detail
/// view's delete button asks (the list has no long-press
/// menu to open, so the confirmation is the whole
/// interface). With focus anywhere else the key does
/// nothing.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/schedules_screen.dart';

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:test',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

final _schedule = RecordSchedule(
  id: 's1',
  start: DateTime.parse('2026-12-05T19:00:00+09:00'),
  durationSeconds: 3600,
  conditionId: '1',
  channel: const ScheduleChannel(
    broadcastingType: 2,
    channelType: 0,
    serviceId: 1,
  ),
  desiredQualityMode: 100,
  desiredMatchingId: '0x0,0x0,0x0,0x0',
  reservationCreatorId: '2000',
  priorityFlag: 0,
  recordDestinationId: 'HDD',
  title: 'テスト予約',
);

/// A schedules service that records deletions; every
/// other call is a test bug.
class _RecordingSchedules implements ScheduleService {
  final List<String> deleted = [];

  @override
  Future<void> deleteSchedule(String id) async {
    deleted.add(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('unused stub: $invocation');
}

class _Unused {
  static Never call(Invocation invocation) =>
      throw UnimplementedError('unused stub: $invocation');
}

class _StubDeviceInfo implements DeviceInfoService {
  @override
  dynamic noSuchMethod(Invocation invocation) => _Unused.call(invocation);
}

class _StubSettings implements SettingsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => _Unused.call(invocation);
}

class _StubTitles implements TitleCatalogService {
  @override
  dynamic noSuchMethod(Invocation invocation) => _Unused.call(invocation);
}

class _StubMetadata implements MetadataService {
  @override
  dynamic noSuchMethod(Invocation invocation) => _Unused.call(invocation);
}

class _StubLive implements LiveCatalogService {
  @override
  dynamic noSuchMethod(Invocation invocation) => _Unused.call(invocation);
}

void main() {
  testWidgets('the menu key on a focused row asks, then deletes that '
      'reservation', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final schedules = _RecordingSchedules();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          registrationStoreProvider.overrideWithValue(
            InMemoryRegistrationStore(const [_reg]),
          ),
          schedulesProvider.overrideWith((ref, reg) async => [_schedule]),
          channelsProvider.overrideWith((ref, reg) async => <Channel>[]),
          deviceServicesProvider.overrideWith(
            (ref, reg) => DeviceServices(
              deviceInfo: _StubDeviceInfo(),
              settings: _StubSettings(),
              schedules: schedules,
              titles: _StubTitles(),
              metadata: _StubMetadata(),
              live: _StubLive(),
              playback: const UnsupportedPlaybackEngine(),
            ),
          ),
        ],
        child: const MaterialApp(home: SchedulesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);

    // Nothing focused yet: the key asks nothing.
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(schedules.deleted, isEmpty);

    // Focus the row (the screen holds no autofocus; in
    // the app the shell's navigation carries the initial
    // focus — the test seeds it on the row tile's own
    // focus node, read through the tile's content).
    final content = find
        .descendant(of: find.byType(ListTile), matching: find.byType(Text))
        .first;
    Focus.of(tester.element(content)).requestFocus();
    await tester.pump();

    // The menu key brings up the delete confirmation —
    // the detail view's own dialog.
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('予約を削除'), findsOneWidget);
    expect(schedules.deleted, isEmpty);

    // Confirming deletes exactly that reservation and
    // reports it.
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    expect(schedules.deleted, ['s1']);
    expect(find.text('予約を削除しました'), findsOneWidget);
  });

  testWidgets('cancelling the confirmation deletes nothing', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final schedules = _RecordingSchedules();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          registrationStoreProvider.overrideWithValue(
            InMemoryRegistrationStore(const [_reg]),
          ),
          schedulesProvider.overrideWith((ref, reg) async => [_schedule]),
          channelsProvider.overrideWith((ref, reg) async => <Channel>[]),
          deviceServicesProvider.overrideWith(
            (ref, reg) => DeviceServices(
              deviceInfo: _StubDeviceInfo(),
              settings: _StubSettings(),
              schedules: schedules,
              titles: _StubTitles(),
              metadata: _StubMetadata(),
              live: _StubLive(),
              playback: const UnsupportedPlaybackEngine(),
            ),
          ),
        ],
        child: const MaterialApp(home: SchedulesScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final content = find
        .descendant(of: find.byType(ListTile), matching: find.byType(Text))
        .first;
    Focus.of(tester.element(content)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(schedules.deleted, isEmpty);
  });
}
