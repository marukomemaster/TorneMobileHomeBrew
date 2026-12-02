/// The live rows' channel leading (owner request
/// 2026-12-02): each channel row leads with the station
/// logo over the channel number, resolved from the
/// channel lists the recorded rows' way. Every band's
/// logos come from the unit the same way (CS measured
/// 2026-12-02); a channel that resolves to no logo shows
/// its number alone in the same fixed-width column, so
/// every row's texts start at the same edge. The leading
/// paints on every variant, not only with the reskin in
/// force (owner report 2026-12-03).
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/bs_epg_providers.dart';
import 'package:tmhb/app/cs_epg_providers.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/live_screen.dart';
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

LiveChannel _channel(
  String band,
  String name, {
  required int networkId,
  required int transportStreamId,
  required int serviceId,
}) => LiveChannel(
  id: '0/video/LiveTuner/$band/ch?name=$name',
  bandId: '0/video/LiveTuner/$band',
  networkId: networkId,
  transportStreamId: transportStreamId,
  serviceId: serviceId,
  channelName: name,
  programTitle: '$name の番組',
);

final _bands = [
  LiveBand(
    containerId: '0/video/LiveTuner/DTTB',
    title: '地上デジタル',
    channels: [
      _channel(
        'DTTB',
        '地デジ局',
        networkId: 10,
        transportStreamId: 10,
        serviceId: 100,
      ),
      // No entry in the channel list below: this channel
      // resolves to neither a number nor a logo.
      _channel(
        'DTTB',
        '地デジ他局',
        networkId: 10,
        transportStreamId: 11,
        serviceId: 200,
      ),
    ],
  ),
  LiveBand(
    containerId: '0/video/LiveTuner/BS',
    title: 'ＢＳデジタル',
    channels: [
      _channel('BS', 'BS局', networkId: 4, transportStreamId: 1, serviceId: 101),
    ],
  ),
  LiveBand(
    containerId: '0/video/LiveTuner/CS',
    title: '１１０度ＣＳ',
    channels: [
      _channel('CS', 'CS局', networkId: 6, transportStreamId: 1, serviceId: 300),
    ],
  ),
];

Channel _listChannel(
  int broadcastingType,
  int serviceId,
  int channelNumber,
  String name,
) => Channel(
  broadcastingType: broadcastingType,
  networkId: 1,
  transportStreamId: 1,
  serviceId: serviceId,
  serviceType: 1,
  channelNumber: channelNumber,
  serviceName: name,
);

Future<void> _pumpLive(WidgetTester tester, {required bool torne}) async {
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
        liveChannelsProvider.overrideWith((ref, r) async => _bands),
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
        channelsProvider.overrideWith(
          (ref, reg) async => [_listChannel(2, 100, 11, '地デジ局')],
        ),
        channelLogosProvider.overrideWith((ref, reg) async => {100: _png}),
        bsChannelsProvider.overrideWith(
          (ref, reg) async => [_listChannel(3, 101, 101, 'BS局')],
        ),
        bsChannelLogosProvider.overrideWith((ref, reg) async => {101: _png}),
        csChannelsProvider.overrideWith(
          (ref, reg) async => [_listChannel(4, 300, 218, 'CS局')],
        ),
        csChannelLogosProvider.overrideWith((ref, reg) async => {300: _png}),
      ],
      child: const MaterialApp(home: LiveScreen()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();
}

void main() {
  group('torne-style live rows', () {
    testWidgets('a terrestrial row leads with its logo over its number, '
        'and an unresolved row keeps the same text edge', (tester) async {
      await _pumpLive(tester, torne: true);

      // The resolved channel: the list's number 11 in the
      // official three digits, and its logo image.
      expect(find.text('011'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);

      // The unresolved channel shows neither, but its
      // title starts at the same edge as the resolved
      // row's — the leading column's width is fixed.
      final resolvedEdge = tester.getTopLeft(find.text('地デジ局')).dx;
      final unresolvedEdge = tester.getTopLeft(find.text('地デジ他局')).dx;
      expect(unresolvedEdge, resolvedEdge);
    });

    testWidgets('a BS row leads with its logo and number', (tester) async {
      await _pumpLive(tester, torne: true);
      await tester.tap(find.text('BS'));
      await tester.pump();

      expect(find.text('101'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('a CS row leads with its logo and number', (tester) async {
      await _pumpLive(tester, torne: true);
      await tester.tap(find.text('CS'));
      await tester.pump();

      expect(find.text('218'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('off the style the rows still lead with the logo '
        'and the number', (tester) async {
      await _pumpLive(tester, torne: false);

      expect(find.text('011'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(find.byIcon(Icons.live_tv_outlined), findsNothing);
    });
  });
}
