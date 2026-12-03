/// The portrait live panel (owner request 2026-12-03):
/// the channel identity, the programme block, the pill
/// grid and the detail text, pumped on its own — the
/// real player screen cannot be pumped in a widget test
/// (media_kit's Player needs libmpv, see
/// player_channel_panel_test.dart).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/player_portrait_panel.dart';
import 'package:tmhb/ui/player_portrait_policy.dart';
import 'package:tmhb/ui/player_record_policy.dart';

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

/// The programme on air: a span straddling now, so the
/// progress block has an elapsed part and a remaining
/// part to show.
PlayerLiveProgramme _programme() {
  final now = DateTime.now();
  final start = now.subtract(const Duration(minutes: 10));
  final end = now.add(const Duration(minutes: 20));
  return PlayerLiveProgramme(
    title: '今の番組タイトル',
    start: start,
    end: end,
    broadcastingType: terrestrialBroadcastingType,
    serviceId: 100,
    channelNumber: 61,
    shortText: '概要テキスト',
    description: '番組内容テキスト',
    cast: '出演者テキスト',
    genreLabel: 'バラエティ',
    nextTitle: '次の番組',
    nextStart: end,
    nextEnd: end.add(const Duration(minutes: 5)),
  );
}

class _Taps {
  int playPause = 0;
  int subtitles = 0;
  int fullscreen = 0;
  int pip = 0;
  int cast = 0;
  int record = 0;
  final audioSelections = <int>[];
  final volumes = <double>[];
}

Future<void> _pumpPanel(
  WidgetTester tester, {
  required _Taps taps,
  PlayerLiveProgramme? programme,
  int audioTrackCount = 2,
  LiveProgrammeReservationState recordState = LiveProgrammeReservationState.none,
  bool recordOffered = true,
  bool pipSupported = false,
  bool castOffered = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        channelLogosProvider.overrideWith((ref, r) async => {100: _png}),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: PlayerPortraitPanel(
            reg: _reg,
            channelName: 'テスト局',
            broadcastingType: terrestrialBroadcastingType,
            serviceId: 100,
            channelNumber: 61,
            programme: programme,
            playingStream: Stream.value(true),
            initialPlaying: true,
            bufferStream: Stream.value(const Duration(seconds: 1)),
            initialBuffer: const Duration(seconds: 1),
            volumeStream: Stream.value(80),
            initialVolume: 80,
            onTogglePlayPause: () => taps.playPause++,
            onVolumeChanged: taps.volumes.add,
            subtitlesOn: false,
            subtitlesEnabled: true,
            onToggleSubtitles: () => taps.subtitles++,
            audioTrackCount: audioTrackCount,
            selectedAudioIndex: 0,
            onSelectAudio: taps.audioSelections.add,
            onFullscreen: () => taps.fullscreen++,
            pipSupported: pipSupported,
            onEnterPictureInPicture: () => taps.pip++,
            castOffered: castOffered,
            onCastToTv: () => taps.cast++,
            recordOffered: recordOffered,
            recordState: recordState,
            onRecordAction: () => taps.record++,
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
  group('player portrait panel', () {
    testWidgets('shows the channel identity, the programme block, '
        'the buttons and the detail', (tester) async {
      final taps = _Taps();
      await _pumpPanel(tester, taps: taps, programme: _programme());

      // Channel identity: the logo image, the number in
      // the official three digits, the name.
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('061'), findsOneWidget);
      expect(find.text('テスト局'), findsWidgets);

      // The chips and the programme block.
      expect(find.text('バッファ: 1秒'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('今の番組タイトル'), findsOneWidget);
      expect(find.textContaining('残り 20分'), findsOneWidget);
      expect(find.text('● 現在位置 (LIVE)'), findsOneWidget);
      expect(find.textContaining('次の番組'), findsOneWidget);

      // The pill grid, in the reference layout's set.
      expect(find.text('一時停止'), findsOneWidget);
      expect(find.text('全画面'), findsOneWidget);
      expect(find.text('字幕 OFF'), findsOneWidget);
      expect(find.text('音声: 主音声'), findsOneWidget);
      expect(find.text('バッファ: 標準'), findsOneWidget);
      expect(find.text('録画'), findsOneWidget);

      // No PinP button while the platform has not
      // reported support, no cast button while the
      // viewing does not offer one, and no buttons for
      // features the app does not have.
      expect(find.textContaining('PinP'), findsNothing);
      expect(find.text('TVで再生'), findsNothing);
      expect(find.textContaining('画質'), findsNothing);
      expect(find.textContaining('タイムシフト'), findsNothing);

      // The detail section, down the scroll.
      await tester.scrollUntilVisible(find.text('番組詳細'), 200);
      expect(find.text('番組詳細'), findsOneWidget);
      expect(find.text('概要テキスト'), findsOneWidget);
      expect(find.text('番組内容'), findsOneWidget);
      expect(find.text('番組内容テキスト'), findsOneWidget);
      expect(find.text('出演者'), findsOneWidget);
      expect(find.text('出演者テキスト'), findsOneWidget);
    });

    testWidgets('the buttons run their actions', (tester) async {
      final taps = _Taps();
      await _pumpPanel(tester, taps: taps, programme: _programme());

      await tester.tap(find.text('一時停止'));
      await tester.tap(find.text('全画面'));
      await tester.tap(find.text('字幕 OFF'));
      await tester.tap(find.text('音声: 主音声'));
      await tester.tap(find.text('録画'));
      await tester.pump();

      expect(taps.playPause, 1);
      expect(taps.fullscreen, 1);
      expect(taps.subtitles, 1);
      // Two tracks: a press moves to the other one.
      expect(taps.audioSelections, [1]);
      expect(taps.record, 1);
    });

    testWidgets('a supported platform stands the PinP button '
        'and a press enters PiP', (tester) async {
      final taps = _Taps();
      await _pumpPanel(
        tester,
        taps: taps,
        programme: _programme(),
        pipSupported: true,
      );

      await tester.scrollUntilVisible(find.text('PinP'), 200);
      expect(find.text('PinP'), findsOneWidget);
      await tester.tap(find.text('PinP'));
      await tester.pump();
      expect(taps.pip, 1);
    });

    testWidgets('an offered cast stands the TVで再生 button '
        'and a press runs the cast', (tester) async {
      final taps = _Taps();
      await _pumpPanel(
        tester,
        taps: taps,
        programme: _programme(),
        castOffered: true,
      );

      await tester.scrollUntilVisible(find.text('TVで再生'), 200);
      expect(find.text('TVで再生'), findsOneWidget);
      await tester.tap(find.text('TVで再生'));
      await tester.pump();
      expect(taps.cast, 1);
    });

    testWidgets('the cast and PinP buttons share their row '
        'when both stand', (tester) async {
      final taps = _Taps();
      await _pumpPanel(
        tester,
        taps: taps,
        programme: _programme(),
        pipSupported: true,
        castOffered: true,
      );

      await tester.scrollUntilVisible(find.text('TVで再生'), 200);
      expect(find.text('TVで再生'), findsOneWidget);
      expect(find.text('PinP'), findsOneWidget);
      // One row: the two buttons line up vertically.
      final castY = tester.getCenter(find.text('TVで再生')).dy;
      final pipY = tester.getCenter(find.text('PinP')).dy;
      expect(castY, closeTo(pipY, 1));
    });

    testWidgets('the buffer button cycles the standing choice', (
      tester,
    ) async {
      final taps = _Taps();
      await _pumpPanel(tester, taps: taps, programme: _programme());

      await tester.tap(find.text('バッファ: 標準'));
      await tester.pump();
      expect(find.text('バッファ: 30秒'), findsOneWidget);
    });

    testWidgets('a single audio track leaves the audio button off, '
        'and the record button follows the programme state', (tester) async {
      final taps = _Taps();
      await _pumpPanel(
        tester,
        taps: taps,
        programme: _programme(),
        audioTrackCount: 1,
        recordState: LiveProgrammeReservationState.recording,
      );

      final audioButton = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '音声: 主音声'),
      );
      expect(audioButton.onPressed, isNull);
      expect(find.text('録画停止'), findsOneWidget);
    });

    testWidgets('without a programme the buttons stand and the '
        'programme block stays away', (tester) async {
      final taps = _Taps();
      await _pumpPanel(tester, taps: taps, programme: null);

      expect(find.text('番組情報なし'), findsOneWidget);
      expect(find.text('一時停止'), findsOneWidget);
      expect(find.text('番組詳細'), findsNothing);
    });
  });
}
