/// The programme guide header (owner request
/// 2026-12-02): each channel's header cell carries the
/// channel number in a grey chip beside the station
/// logo, the official guide's shape. The number is the
/// channel list's own channelNumber, in the official
/// three digits, and it shows on every band — CS
/// included, whose logos the unit serves like the other
/// bands' (measured 2026-12-02). A channel whose band
/// map holds no logo still carries its chip. The pair
/// paints on every variant, not only with the reskin in
/// force (owner report 2026-12-03: off the style the
/// header showed the name alone).
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/cs_epg_providers.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/epg_screen.dart';
import 'package:tmhb/ui/torne_style_policy.dart';

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:test',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

/// A 1x1 transparent PNG, standing in for a station logo.
final _png = Uint8List.fromList(<int>[
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 10, 73, 68, 65, 84,
  120, 156, 98, 0, 0, 0, 0, 255, 255, 0, 0, 0, 5, 0, 1, 98, 20, 5, 234, 0, 0,
  0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
]);

Channel _channel(
  int broadcastingType,
  int serviceId,
  int channelNumber,
  String name,
) => Channel(
  broadcastingType: broadcastingType,
  networkId: 1,
  // A distinct transport stream per service, so the
  // subchannel switch does not fold any of them away.
  transportStreamId: serviceId * 10,
  serviceId: serviceId,
  serviceType: 1,
  channelNumber: channelNumber,
  serviceName: name,
);

EpgGuide _guide(int broadcastingType, List<Channel> channels) {
  final now = DateTime.now().toUtc();
  return EpgGuide(
    broadcastingType: broadcastingType,
    services: [
      for (final channel in channels)
        EpgServiceGuide(
          channel: channel,
          events: [
            EpgEvent(
              eventId: channel.serviceId,
              start: now,
              duration: const Duration(minutes: 30),
              title: '${channel.serviceName}の番組',
            ),
          ],
        ),
    ],
  );
}

Future<void> _pumpGuide(WidgetTester tester, {required bool torne}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (torne) torneStyleProvider.overrideWithValue(true),
        registrationStoreProvider.overrideWithValue(
          InMemoryRegistrationStore(const [_reg]),
        ),
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
        schedulesProvider.overrideWith((ref, reg) async => []),
        epgGuideProvider.overrideWith(
          (ref, reg) async => _guide(2, [
            _channel(2, 1, 11, 'テスト局'),
            _channel(2, 3, 61, 'テスト他局'),
          ]),
        ),
        channelLogosProvider.overrideWith((ref, reg) async => {1: _png}),
        csEpgGuideProvider.overrideWith(
          (ref, reg) async => _guide(4, [_channel(4, 300, 218, 'CSテスト局')]),
        ),
        csChannelLogosProvider.overrideWith((ref, reg) async => {300: _png}),
      ],
      child: const MaterialApp(home: EpgScreen()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();
}

void main() {
  group('torne-style guide header', () {
    testWidgets('the header carries the number chip beside the logo, '
        'and the chip even where the band has no logo', (tester) async {
      await _pumpGuide(tester, torne: true);

      // テスト局 (number 11, with a logo) and テスト他局
      // (number 61, no logo): both chips show, in the
      // official three digits.
      expect(find.text('011'), findsOneWidget);
      expect(find.text('061'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('a CS header shows its logo beside its number', (
      tester,
    ) async {
      await _pumpGuide(tester, torne: true);
      await tester.tap(find.text('CS'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('218'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('off the style the header still carries the number '
        'chip beside the logo', (tester) async {
      await _pumpGuide(tester, torne: false);

      expect(find.text('011'), findsOneWidget);
      expect(find.text('061'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });
  });
}
