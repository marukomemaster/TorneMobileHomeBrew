/// The torne-style reservation rows (owner request
/// 2026-12-01, stage 1): with the reskin in force each row
/// rides on a white rounded card in the official list's
/// shape — logo + number + programme title, then channel,
/// date and span, with the DR / 3倍 quality as a badge at
/// the right edge. The row's behaviour is the classic
/// row's: the remote's menu key still runs the confirmed
/// delete.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/cs_epg_providers.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/schedules_screen.dart';
import 'package:tmhb/ui/torne_style_policy.dart';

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

/// A 1x1 transparent PNG, standing in for a station logo.
final _png = Uint8List.fromList(<int>[
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 10, 73, 68, 65, 84,
  120, 156, 98, 0, 0, 0, 0, 255, 255, 0, 0, 0, 5, 0, 1, 98, 20, 5, 234, 0, //
  0, 73, 69, 78, 68, 174, 66, 96, 130,
]);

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
  testWidgets('the row is a white card in the official shape, and the '
      'menu key still deletes through the confirmation', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final schedules = _RecordingSchedules();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          registrationStoreProvider.overrideWithValue(
            InMemoryRegistrationStore(const [_reg]),
          ),
          schedulesProvider.overrideWith((ref, reg) async => [_schedule]),
          channelsProvider.overrideWith(
            (ref, reg) async => const [
              Channel(
                broadcastingType: 2,
                networkId: 1,
                transportStreamId: 1,
                serviceId: 1,
                serviceType: 1,
                channelNumber: 101,
                serviceName: 'テストテレビ',
              ),
            ],
          ),
          channelLogosProvider.overrideWith((ref, reg) async => {1: _png}),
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

    // The card, the tile inside it, and the official shape:
    // logo leading, number + title, the quality badge.
    expect(find.byType(Card), findsOneWidget);
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.byType(Image), findsWidgets);
    expect(find.text('101 テスト予約'), findsOneWidget);
    expect(find.text('DR'), findsOneWidget);
    expect(find.textContaining('テストテレビ'), findsWidgets);

    // The menu key on the focused row still asks first.
    final content = find
        .descendant(of: find.byType(ListTile), matching: find.byType(Text))
        .first;
    Focus.of(tester.element(content)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('予約を削除'), findsOneWidget);
    expect(schedules.deleted, isEmpty);

    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    expect(schedules.deleted, ['s1']);
  });

  testWidgets('every torne card stands the same height, however long '
      'the title or short, and with or without the priority mark', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    RecordSchedule schedule(String id, String? title, {int priority = 0}) {
      return RecordSchedule(
        id: id,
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
        priorityFlag: priority,
        recordDestinationId: 'HDD',
        title: title,
      );
    }

    final schedules = [
      // Uncapped, this title wraps well past two lines at
      // phone width — the case the owner photographed.
      schedule('long', '映画「The Crossing／ザ・クロッシング Part II」【金城武主演】完全版'),
      schedule('short', 'ニュース'),
      schedule('flagged', 'テスト予約', priority: 1),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          registrationStoreProvider.overrideWithValue(
            InMemoryRegistrationStore(const [_reg]),
          ),
          schedulesProvider.overrideWith((ref, reg) async => schedules),
          channelsProvider.overrideWith(
            (ref, reg) async => const [
              Channel(
                broadcastingType: 2,
                networkId: 1,
                transportStreamId: 1,
                serviceId: 1,
                serviceType: 1,
                channelNumber: 101,
                serviceName: 'テストテレビ',
              ),
            ],
          ),
          channelLogosProvider.overrideWith((ref, reg) async => {1: _png}),
          deviceServicesProvider.overrideWith(
            (ref, reg) => DeviceServices(
              deviceInfo: _StubDeviceInfo(),
              settings: _StubSettings(),
              schedules: _RecordingSchedules(),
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

    expect(find.byType(Card), findsNWidgets(3));
    final heights = [
      for (var i = 0; i < 3; i++)
        tester.getSize(find.byType(Card).at(i)).height,
    ];
    expect(heights[1], heights[0], reason: 'short title: $heights');
    expect(heights[2], heights[0], reason: 'priority mark: $heights');
  });

  testWidgets('a CS reservation row leads with its logo and number', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final csSchedule = RecordSchedule(
      id: 'cs1',
      start: DateTime.parse('2026-12-05T19:00:00+09:00'),
      durationSeconds: 3600,
      conditionId: '1',
      channel: const ScheduleChannel(
        broadcastingType: csBroadcastingType,
        channelType: 0,
        serviceId: 300,
      ),
      desiredQualityMode: 100,
      desiredMatchingId: '0x0,0x0,0x0,0x0',
      reservationCreatorId: '2000',
      priorityFlag: 0,
      recordDestinationId: 'HDD',
      title: 'CSテスト予約',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          registrationStoreProvider.overrideWithValue(
            InMemoryRegistrationStore(const [_reg]),
          ),
          schedulesProvider.overrideWith((ref, reg) async => [csSchedule]),
          channelsProvider.overrideWith((ref, reg) async => const []),
          csChannelsProvider.overrideWith(
            (ref, reg) async => const [
              Channel(
                broadcastingType: csBroadcastingType,
                networkId: 6,
                transportStreamId: 1,
                serviceId: 300,
                serviceType: 1,
                channelNumber: 218,
                serviceName: 'CSテスト局',
              ),
            ],
          ),
          csChannelLogosProvider.overrideWith(
            (ref, reg) async => {300: _png},
          ),
          deviceServicesProvider.overrideWith(
            (ref, reg) => DeviceServices(
              deviceInfo: _StubDeviceInfo(),
              settings: _StubSettings(),
              schedules: _RecordingSchedules(),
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

    // The CS logo the unit serves (measured 2026-12-02)
    // leads the row, with the channel list's number.
    expect(find.byType(Image), findsWidgets);
    expect(find.text('218 CSテスト予約'), findsOneWidget);
  });
}
