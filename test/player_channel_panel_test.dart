/// The live player's standing channel panel (owner
/// request 2026-12-02): each row leads with the
/// channel's logo over its number, resolved from the
/// unit's channel lists and logo maps the live list's
/// way. The panel carries no torne-style gate — the
/// logo and number are channel identification, so
/// they show with the style off (the Windows two-pane
/// viewing the request came from) — and a channel
/// that resolves to neither keeps just its name, in
/// the same fixed-width column and at the same row
/// height, so every row's name starts at the same
/// edge. Without a unit the rows keep the classic
/// icon leading.
///
/// The real player screen cannot be pumped in a
/// widget test (media_kit's Player needs libmpv, see
/// player_tv_controls_test.dart), so the panel is
/// pumped on its own, the shape it has in the screen.
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/cs_epg_providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/player_screen.dart';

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

PlayerZapTarget _target(String name, {int? broadcastingType, int? serviceId}) {
  return PlayerZapTarget(
    name: name,
    start: () async => throw StateError('the panel never starts a channel'),
    broadcastingType: broadcastingType,
    serviceId: serviceId,
  );
}

final _targets = [
  _target('地デジ局', broadcastingType: 2, serviceId: 100),
  _target('CS局', broadcastingType: 4, serviceId: 300),
  // No entry in the channel list below: this channel
  // resolves to neither a number nor a logo.
  _target('地デジ他局', broadcastingType: 2, serviceId: 200),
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

Future<void> _pumpPanel(
  WidgetTester tester, {
  required RegisteredNasne? reg,
  required List<int> selected,
}) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        channelsProvider.overrideWith(
          (ref, r) async => [_listChannel(2, 100, 11, '地デジ局')],
        ),
        channelLogosProvider.overrideWith((ref, r) async => {100: _png}),
        csChannelsProvider.overrideWith(
          (ref, r) async => [_listChannel(4, 300, 218, 'CS局')],
        ),
        csChannelLogosProvider.overrideWith((ref, r) async => {300: _png}),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 280,
            child: PlayerChannelPanel(
              reg: reg,
              targets: _targets,
              currentIndex: 0,
              enabled: true,
              onSelect: selected.add,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();
}

void main() {
  group('player channel panel', () {
    testWidgets('rows lead with the logo over the number on every band, '
        'with no torne style in force', (tester) async {
      final selected = <int>[];
      await _pumpPanel(tester, reg: _reg, selected: selected);

      // The terrestrial list's number 11 in the
      // official three digits, the CS list's 218, and
      // one logo image per resolved channel.
      expect(find.text('011'), findsOneWidget);
      expect(find.text('218'), findsOneWidget);
      expect(find.byType(Image), findsNWidgets(2));

      // The current channel keeps its mark: the tile
      // is selected and the check sits in its row.
      final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
      expect(tiles[0].selected, isTrue);
      expect(tiles[1].selected, isFalse);
      expect(find.byIcon(Icons.check), findsOneWidget);

      // The unresolved channel shows neither a number
      // nor a logo, but its name starts at the same
      // edge as the resolved row's and its row keeps
      // the same height.
      final resolvedEdge = tester.getTopLeft(find.text('地デジ局')).dx;
      final unresolvedEdge = tester.getTopLeft(find.text('地デジ他局')).dx;
      expect(unresolvedEdge, resolvedEdge);
      final resolvedHeight = tester.getSize(find.byType(ListTile).at(0)).height;
      final unresolvedHeight = tester
          .getSize(find.byType(ListTile).at(2))
          .height;
      expect(unresolvedHeight, resolvedHeight);

      // A tap moves the viewing to that channel.
      await tester.tap(find.text('CS局'));
      expect(selected, [1]);
    });

    testWidgets('without a unit the rows keep the classic icon leading '
        'and no number', (tester) async {
      final selected = <int>[];
      await _pumpPanel(tester, reg: null, selected: selected);

      expect(find.text('011'), findsNothing);
      expect(find.text('218'), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(find.byIcon(Icons.live_tv_outlined), findsNWidgets(2));
      expect(find.byIcon(Icons.check), findsOneWidget);
    });
  });
}
