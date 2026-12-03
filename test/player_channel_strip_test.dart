/// The live player's all-channel programme strip
/// (owner request 2026-12-03): overlaid on the picture,
/// raised by a pointer over the picture on the stock
/// controls' own timing, every channel of the band as
/// a card — logo, number, name, the programme on air
/// and its span — the watched channel highlighted, the
/// 今 / 次 switch trading the programme on air for the
/// one that follows, and a card tap handing its index
/// to the player's zap.
///
/// The real player screen cannot be pumped in a widget
/// test (media_kit's Player needs libmpv, see
/// player_tv_controls_test.dart), so the overlay is
/// pumped on its own over a stand-in picture, the shape
/// it has in the viewing area.
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/player_channel_strip.dart';
import 'package:tmhb/ui/player_portrait_policy.dart';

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

/// A programme straddling the test's moment, with the
/// one that follows it.
PlayerLiveProgramme _programme(String title, String nextTitle) {
  final now = DateTime.now();
  final start = now.subtract(const Duration(minutes: 10));
  final end = now.add(const Duration(minutes: 20));
  return PlayerLiveProgramme(
    title: title,
    start: start,
    end: end,
    broadcastingType: 2,
    serviceId: 100,
    nextTitle: nextTitle,
    nextStart: end,
    nextEnd: end.add(const Duration(minutes: 30)),
  );
}

final _channels = [
  PlayerStripChannel(
    name: 'NHK総合',
    broadcastingType: 2,
    serviceId: 100,
    programmeQuery: () async => _programme('朝のニュース', 'ドラマ「静かな午後」'),
  ),
  PlayerStripChannel(
    name: 'HBC',
    broadcastingType: 2,
    serviceId: 200,
    programmeQuery: () async => _programme('バラエティ特番', '映画「星空の約束」'),
  ),
  // No entry in the channel list below, and no
  // programme query: this card resolves to its name
  // alone.
  const PlayerStripChannel(name: 'テレビ朝日', broadcastingType: 2, serviceId: 300),
];

Channel _listChannel(int serviceId, int channelNumber, String name) => Channel(
  broadcastingType: 2,
  networkId: 1,
  transportStreamId: 1,
  serviceId: serviceId,
  serviceType: 1,
  channelNumber: channelNumber,
  serviceName: name,
);

Future<void> _pumpStrip(
  WidgetTester tester, {
  required List<int> selected,
  bool enabled = true,
}) async {
  tester.view.physicalSize = const Size(800, 450);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        channelsProvider.overrideWith(
          (ref, r) async => [
            _listChannel(100, 11, 'NHK総合'),
            _listChannel(200, 21, 'HBC'),
          ],
        ),
        channelLogosProvider.overrideWith(
          (ref, r) async => {100: _png, 200: _png},
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Container(color: const Color(0xFF101418)),
              PlayerChannelStripOverlay(
                reg: _reg,
                channels: _channels,
                currentIndex: 1,
                enabled: enabled,
                onSelect: selected.add,
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Raises the strip with a tap on the picture, and lets
/// the programme resolution land.
Future<void> _raiseStrip(WidgetTester tester) async {
  await tester.tapAt(const Offset(400, 60));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  group('player channel strip', () {
    testWidgets('a tap on the picture raises the strip with every '
        'channel as a card, the watched one highlighted', (tester) async {
      final selected = <int>[];
      await _pumpStrip(tester, selected: selected);

      // Nothing stands over the picture before a tap.
      expect(find.text('全チャンネル番組表'), findsNothing);
      expect(find.text('HBC'), findsNothing);

      await _raiseStrip(tester);

      // The header names the strip and its band.
      expect(find.text('全チャンネル番組表'), findsOneWidget);
      expect(find.text('地デジ'), findsOneWidget);

      // The cards carry the resolved numbers and logos,
      // and the programmes on air.
      expect(find.text('011'), findsOneWidget);
      expect(find.text('021'), findsOneWidget);
      expect(find.byType(Image), findsNWidgets(2));
      expect(find.text('朝のニュース'), findsOneWidget);
      expect(find.text('バラエティ特番'), findsOneWidget);

      // The unresolved channel keeps its name alone: no
      // third number, no third logo.
      expect(find.text('テレビ朝日'), findsOneWidget);
      expect(find.byType(Image), findsNWidgets(2));

      // The watched channel's card (index 1) carries the
      // highlight; its neighbour does not.
      final watched = tester.widget<Material>(
        find.byKey(const ValueKey('channel-strip-card-1')),
      );
      final neighbour = tester.widget<Material>(
        find.byKey(const ValueKey('channel-strip-card-0')),
      );
      expect(watched.color, channelStripCurrentCardColor);
      expect(neighbour.color, isNot(channelStripCurrentCardColor));
    });

    testWidgets('the 今/次 switch trades the programmes on air for '
        'the ones that follow', (tester) async {
      final selected = <int>[];
      await _pumpStrip(tester, selected: selected);
      await _raiseStrip(tester);

      await tester.tap(find.text('次'));
      await tester.pump();

      expect(find.text('ドラマ「静かな午後」'), findsOneWidget);
      expect(find.text('映画「星空の約束」'), findsOneWidget);
      expect(find.text('朝のニュース'), findsNothing);
      expect(find.text('バラエティ特番'), findsNothing);

      await tester.tap(find.text('今'));
      await tester.pump();
      expect(find.text('朝のニュース'), findsOneWidget);
      expect(find.text('ドラマ「静かな午後」'), findsNothing);
    });

    testWidgets('a card tap hands its index to the zap', (tester) async {
      final selected = <int>[];
      await _pumpStrip(tester, selected: selected);
      await _raiseStrip(tester);

      await tester.tap(find.text('朝のニュース'));
      expect(selected, [0]);
    });

    testWidgets('a disabled strip takes no card tap', (tester) async {
      final selected = <int>[];
      await _pumpStrip(tester, selected: selected, enabled: false);
      await _raiseStrip(tester);

      await tester.tap(find.text('朝のニュース'));
      expect(selected, isEmpty);
    });

    testWidgets('the strip fades on the controls hover duration, '
        'and the close button takes it down at once', (tester) async {
      final selected = <int>[];
      await _pumpStrip(tester, selected: selected);
      await _raiseStrip(tester);
      expect(find.text('全チャンネル番組表'), findsOneWidget);

      // The default controls hover duration is three
      // seconds; past it, the strip is gone.
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('全チャンネル番組表'), findsNothing);

      // Raised again, the close button dismisses it
      // without waiting the duration out.
      await _raiseStrip(tester);
      expect(find.text('全チャンネル番組表'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(find.text('全チャンネル番組表'), findsNothing);
    });
  });
}
