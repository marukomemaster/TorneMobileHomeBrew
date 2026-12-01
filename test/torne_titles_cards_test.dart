/// The torne-style recorded-titles rows (owner request
/// 2026-12-01, stage 1): with the reskin in force each row
/// rides on a white rounded card, the thumbnail is a circle,
/// and the title carries the station logo and channel
/// number the channel lists provide. The tile underneath —
/// and with it the tap, the menu and the badges — is the
/// classic row's.
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/titles_screen.dart';
import 'package:tmhb/ui/torne_style_policy.dart';

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:test',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

/// A 1x1 transparent PNG, standing in for a thumbnail frame
/// and a station logo.
final _png = Uint8List.fromList(<int>[
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 10, 73, 68, 65, 84,
  120, 156, 98, 0, 0, 0, 0, 255, 255, 0, 0, 0, 5, 0, 1, 98, 20, 5, 234, 0, 0,
  0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
]);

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
  final start = DateTime.parse('2026-11-29T18:30:00+09:00');
  final titles = [
    RecordedTitle(
      id: '1',
      title: 'ステキな金縛り',
      scheduledStart: start,
      scheduledDurationSeconds: 150 * 60,
      channel: const ScheduleChannel(
        broadcastingType: 2,
        channelType: 0,
        serviceId: 1,
      ),
      channelName: 'テストテレビ',
      protectFlag: true,
      newFlag: true,
      copyCountRemaining: 10,
    ),
  ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        torneStyleProvider.overrideWithValue(true),
        registrationStoreProvider.overrideWithValue(
          InMemoryRegistrationStore(const [_reg]),
        ),
        titlesProvider.overrideWith2(
          (reg) => _StaticTitlesNotifier(reg, titles),
        ),
        titleCountsProvider.overrideWith(
          (ref, reg) async => TitleCounts(titles.length, 3000),
        ),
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
        channelLogosProvider.overrideWith(
          (ref, reg) async => {1: _png},
        ),
        titleThumbnailProvider.overrideWith((ref, key) async => _png),
        credentialSummaryProvider.overrideWith((ref) async => null),
      ],
      child: const MaterialApp(home: TitlesScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the row is a white card with a round thumbnail, the '
      'channel number and the classic badges', (tester) async {
    await _pumpTitles(tester);

    // The card and the tile inside it.
    final card = find.byType(Card);
    expect(card, findsOneWidget);
    expect(find.byType(ListTile), findsOneWidget);
    // The card stays compact: the classic row's height plus
    // its card margins.
    expect(tester.getSize(card).height, lessThanOrEqualTo(100));

    // The round thumbnail and the channel number ahead of
    // the title; the badges ride along unchanged.
    expect(find.byType(ClipOval), findsOneWidget);
    expect(find.text('101'), findsOneWidget);
    expect(find.text('ステキな金縛り'), findsOneWidget);
    expect(find.text('残り 10 回'), findsOneWidget);
    expect(find.byIcon(Icons.lock), findsOneWidget);
  });
}
