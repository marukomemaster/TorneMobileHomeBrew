/// TV player controls (plan 147), driven the way a remote
/// control drives them: key events only, no taps. The stock
/// media_kit Material controls answer pointer events only,
/// so the TV variant's own bar is pinned here instead —
/// raising it with the D-pad, walking its buttons, seeking
/// from the focused seek bar, the auto-hide, and the back
/// key putting the bar away before it leaves the screen.
/// The live programme button (user-fork addition,
/// 2026-11-26) is pinned here too: beside play/pause while
/// the viewing offers the programme actions, its face
/// following the programme's reservation state.
///
/// Playback itself is faked with stream controllers and
/// callback counters; nothing here opens a real player.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/ui/player_record_policy.dart';
import 'package:tmhb/ui/player_speed_policy.dart';
import 'package:tmhb/ui/player_tv_controls.dart';
import 'package:tmhb/ui/player_tv_controls_policy.dart';

class _Fake {
  final playing = StreamController<bool>.broadcast();
  final position = StreamController<Duration>.broadcast();
  final duration = StreamController<Duration>.broadcast();
  final seekable = ValueNotifier<bool>(true);
  int toggles = 0;
  int plays = 0;
  int pauses = 0;
  int fullscreenToggles = 0;
  int programmeActions = 0;
  bool fullscreen = false;
  final List<Duration> skips = [];
  final List<bool> chapterSeeks = [];
  final List<Duration> seeks = [];
  final List<double> selectedRates = [];
  final List<double> appBarRates = [];

  Widget build({
    bool live = false,
    List<Duration> chapters = const [],
    bool withProgrammeAction = false,
    LiveProgrammeReservationState programmeState =
        LiveProgrammeReservationState.none,
    String title = 'テスト番組',
    bool withSpeed = false,
    double playbackRate = 1.0,
    bool withAppBar = false,
  }) {
    return MaterialApp(
      home: Scaffold(
        // The player screen's app bar in miniature (owner
        // report 2026-11-29): the list toggle and the speed
        // menu, with the screen's own tooltips. The real
        // player screen cannot be pumped in a widget test —
        // media_kit's Player needs libmpv, which the test
        // environment does not have; that is why the repo
        // holds no player-screen widget tests at all — so
        // the app-bar reachability of the real controls is
        // pinned against this composition instead.
        appBar: withAppBar
            ? AppBar(
                actions: [
                  IconButton(
                    tooltip: 'タイトル一覧',
                    icon: const Icon(Icons.list),
                    onPressed: () {},
                  ),
                  PopupMenuButton<double>(
                    tooltip: '再生速度',
                    onSelected: appBarRates.add,
                    itemBuilder: (context) => [
                      for (final rate in playbackSpeeds)
                        PopupMenuItem(
                          value: rate,
                          child: Text(playbackSpeedLabel(rate)),
                        ),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Icon(Icons.speed),
                    ),
                  ),
                ],
              )
            : null,
        body: TvVideoControls(
          playingStream: playing.stream,
          positionStream: position.stream,
          durationStream: duration.stream,
          initialPlaying: false,
          initialPosition: const Duration(seconds: 100),
          initialDuration: const Duration(seconds: 600),
          seekable: seekable,
          live: live,
          chapters: chapters,
          onTogglePlayPause: () => toggles++,
          onPlay: () => plays++,
          onPause: () => pauses++,
          onSkip: skips.add,
          onChapterSeek: chapterSeeks.add,
          onSeek: seeks.add,
          onToggleFullscreen: () => fullscreenToggles++,
          isFullscreen: () => fullscreen,
          title: title,
          onProgrammeAction: withProgrammeAction
              ? () => programmeActions++
              : null,
          programmeState: programmeState,
          playbackRate: playbackRate,
          onSelectPlaybackRate: withSpeed ? selectedRates.add : null,
        ),
      ),
    );
  }
}

/// The IconButton a tooltip belongs to (the finder for a
/// tooltip lands on the Tooltip the button builds inside
/// itself, so the button is its ancestor).
IconButton buttonByTooltip(WidgetTester tester, String tooltip) =>
    tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      ),
    );

void main() {
  testWidgets('hidden until a remote key raises the bar onto play/pause', (
    tester,
  ) async {
    final fake = _Fake();
    await tester.pumpWidget(fake.build());
    await tester.pump();

    expect(find.byTooltip('再生'), findsNothing);
    expect(find.byTooltip('10秒スキップ'), findsNothing);
    expect(find.byTooltip('全画面'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump();

    expect(find.byTooltip('再生'), findsOneWidget);
    expect(find.byTooltip('10秒戻し'), findsOneWidget);
    expect(find.byTooltip('10秒スキップ'), findsOneWidget);
    expect(find.byTooltip('全画面'), findsOneWidget);
    // The primary action holds focus (plan 134's rule): the
    // OK key presses it.
    final playButton = buttonByTooltip(tester, '再生');
    expect(playButton.focusNode?.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(fake.toggles, 1);
  });

  testWidgets('the D-pad walks the row and OK works the skip buttons', (
    tester,
  ) async {
    final fake = _Fake();
    await tester.pumpWidget(fake.build());
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump();

    // Right from play/pause lands on +10 s.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(fake.skips, [const Duration(seconds: 10)]);
    expect(fake.toggles, 0);

    // Left twice from +10 s crosses play/pause to -10 s.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(fake.skips, [
      const Duration(seconds: 10),
      const Duration(seconds: -10),
    ]);
  });

  testWidgets('chapter buttons flank the skips when the title has points', (
    tester,
  ) async {
    final fake = _Fake();
    await tester.pumpWidget(
      fake.build(
        chapters: const [Duration(seconds: 60), Duration(seconds: 120)],
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump();

    expect(find.byTooltip('前のチャプター'), findsOneWidget);
    expect(find.byTooltip('次のチャプター'), findsOneWidget);

    // Left from play/pause crosses -10 s and -1 min to
    // the previous chapter button.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(fake.chapterSeeks, [false]);
    expect(fake.skips, isEmpty);
  });

  testWidgets('the focused seek bar seeks with left and right', (tester) async {
    final fake = _Fake();
    await tester.pumpWidget(fake.build());
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump();

    // Up from the button row reaches the seek bar.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    // From the position the screen handed in (100 s), by
    // the skip step, through the clamping policy.
    expect(fake.seeks, [
      const Duration(seconds: 110),
      const Duration(seconds: 90),
    ]);
    expect(fake.skips, isEmpty);
  });

  testWidgets('the bar hides after the delay and a key raises it again', (
    tester,
  ) async {
    final fake = _Fake();
    await tester.pumpWidget(fake.build());
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('再生'), findsOneWidget);

    await tester.pump(tvControlsHideDelay);
    await tester.pump();
    expect(find.byTooltip('再生'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('再生'), findsOneWidget);
  });

  testWidgets('the back key puts the bar away instead of leaving', (
    tester,
  ) async {
    final fake = _Fake();
    await tester.pumpWidget(fake.build());
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('再生'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byTooltip('再生'), findsNothing);
    expect(find.byType(TvVideoControls), findsOneWidget);
  });

  testWidgets('media keys act directly and raise the bar with them', (
    tester,
  ) async {
    final fake = _Fake();
    await tester.pumpWidget(fake.build());
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
    await tester.pump();
    await tester.pump();
    expect(fake.toggles, 1);
    // The bar came up; the icon still shows play because
    // the fake's playing stream has not reported a change.
    expect(find.byTooltip('再生'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
    await tester.pump();
    expect(fake.skips, [const Duration(seconds: 10)]);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
    await tester.pump();
    expect(fake.skips, [
      const Duration(seconds: 10),
      const Duration(seconds: -10),
    ]);
  });

  testWidgets('live: no seek row or skips, and up/down stay with zapping', (
    tester,
  ) async {
    final fake = _Fake();
    await tester.pumpWidget(fake.build(live: true));
    await tester.pump();

    // Down is the zap handler's key on live: the bar stays
    // down (the zap itself is the player screen's business
    // and not faked here).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(find.byTooltip('再生'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('再生'), findsOneWidget);
    expect(find.byTooltip('全画面'), findsOneWidget);
    expect(find.byTooltip('10秒スキップ'), findsNothing);
    // No seek row: the position readout is part of it.
    expect(find.text('1:40'), findsNothing);
  });

  testWidgets('while the stream is not seekable the seek paths stay off', (
    tester,
  ) async {
    final fake = _Fake()..seekable.value = false;
    await tester.pumpWidget(fake.build());
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump();

    final skipButton = buttonByTooltip(tester, '10秒スキップ');
    expect(skipButton.onPressed, isNull);

    // The seek bar takes no focus: up from play/pause goes
    // nowhere, and right crosses the disabled skips to the
    // fullscreen button.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(fake.seeks, isEmpty);
    expect(fake.skips, isEmpty);
    expect(fake.fullscreenToggles, 1);
  });

  testWidgets('the playing stream drives the play/pause icon', (tester) async {
    final fake = _Fake();
    await tester.pumpWidget(fake.build());
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('再生'), findsOneWidget);

    fake.playing.add(true);
    await tester.pump();
    expect(find.byTooltip('一時停止'), findsOneWidget);
    expect(find.byTooltip('再生'), findsNothing);
  });

  testWidgets('live: the programme button beside play/pause records', (
    tester,
  ) async {
    final fake = _Fake();
    await tester.pumpWidget(fake.build(live: true, withProgrammeAction: true));
    // Left raises the bar on live (down belongs to zapping).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('録画'), findsOneWidget);

    // Right from play/pause lands on the programme button.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(fake.programmeActions, 1);
    expect(fake.toggles, 0);
  });

  testWidgets('live: the programme button follows the reservation state', (
    tester,
  ) async {
    final recording = _Fake();
    await tester.pumpWidget(
      recording.build(
        live: true,
        withProgrammeAction: true,
        programmeState: LiveProgrammeReservationState.recording,
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('録画停止'), findsOneWidget);
    expect(find.byTooltip('録画'), findsNothing);

    final reserved = _Fake();
    await tester.pumpWidget(
      reserved.build(
        live: true,
        withProgrammeAction: true,
        programmeState: LiveProgrammeReservationState.reserved,
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('予約を取り消し'), findsOneWidget);
  });

  testWidgets('no programme button without an action, or on a recording', (
    tester,
  ) async {
    final liveNoAction = _Fake();
    await tester.pumpWidget(liveNoAction.build(live: true));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('全画面'), findsOneWidget);
    expect(find.byTooltip('録画'), findsNothing);

    final recording = _Fake();
    await tester.pumpWidget(recording.build(withProgrammeAction: true));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('全画面'), findsOneWidget);
    expect(find.byTooltip('録画'), findsNothing);
  });

  group('the title at the top of the picture (owner request 2026-11-28)', () {
    testWidgets('in fullscreen the OK key raises the title with the bar', (
      tester,
    ) async {
      final fake = _Fake()..fullscreen = true;
      await tester.pumpWidget(fake.build());
      await tester.pump();

      // The title is hidden with the controls.
      expect(find.text('テスト番組'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump();

      // The title rides at the top of the picture; the
      // transport bar at the bottom is as before.
      final title = find.text('テスト番組');
      expect(title, findsOneWidget);
      expect(tester.getRect(title).top, lessThan(80));
      expect(find.byTooltip('再生'), findsOneWidget);
      expect(find.byTooltip('全画面を終了'), findsOneWidget);
    });

    testWidgets('outside fullscreen the overlay stays out — the app bar '
        'already shows the title', (tester) async {
      final fake = _Fake();
      await tester.pumpWidget(fake.build());
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump();

      expect(find.text('テスト番組'), findsNothing);
      expect(find.byTooltip('再生'), findsOneWidget);
    });
  });

  group('the speed button (owner request 2026-11-29)', () {
    /// Raises the bar the remote's way and leaves the
    /// remote on the play/pause button.
    Future<void> raiseBar(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a recording shows it right of the skips, and OK cycles '
        'the rate from normal speed', (tester) async {
      final fake = _Fake();
      await tester.pumpWidget(fake.build(withSpeed: true));
      await raiseBar(tester);

      expect(find.byTooltip('再生速度'), findsOneWidget);
      expect(find.byIcon(Icons.speed), findsOneWidget);
      // Normal speed shows no label beside the icon.
      expect(find.text('1.25倍'), findsNothing);

      // The D-pad walks play/pause -> +10 s -> +1 min ->
      // the speed button: three rights, and OK asks for
      // the next rate.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(fake.selectedRates, [1.25]);
      expect(fake.skips, isEmpty);
      expect(fake.toggles, 0);
    });

    testWidgets('a rate above normal speed shows its label, and OK '
        'advances from it', (tester) async {
      final fake = _Fake();
      await tester.pumpWidget(fake.build(withSpeed: true, playbackRate: 1.5));
      await raiseBar(tester);

      expect(find.text('1.5倍'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(fake.selectedRates, [2.0]);
    });

    testWidgets('without a rate callback the button stays out', (tester) async {
      final fake = _Fake();
      await tester.pumpWidget(fake.build());
      await raiseBar(tester);

      expect(find.byTooltip('再生速度'), findsNothing);
      expect(find.byIcon(Icons.speed), findsNothing);
    });

    testWidgets('live viewing never shows it, callback or not', (tester) async {
      final fake = _Fake();
      await tester.pumpWidget(fake.build(live: true, withSpeed: true));
      // A side key raises the live bar (up / down belong
      // to channel zapping while it is down).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.pump();

      expect(find.byTooltip('全画面'), findsOneWidget);
      expect(find.byTooltip('再生速度'), findsNothing);
      expect(find.byIcon(Icons.speed), findsNothing);
    });
  });

  group('the minute skip buttons (owner request 2026-11-29)', () {
    testWidgets('they flank the ten-second skips and seek a minute '
        'through the same skip callback', (tester) async {
      final fake = _Fake();
      await tester.pumpWidget(fake.build());
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump();

      expect(find.byTooltip('1分戻し'), findsOneWidget);
      expect(find.byTooltip('1分スキップ'), findsOneWidget);
      // The composed face: the step itself, drawn over
      // the circular arrow.
      expect(find.text('60'), findsNWidgets(2));

      // Left twice from play/pause crosses -10 s to
      // -1 min; OK seeks back a minute.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(fake.skips, [const Duration(minutes: -1)]);

      // Right four times crosses -10 s, play/pause and
      // +10 s to +1 min; OK seeks forward a minute.
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(fake.skips, [
        const Duration(minutes: -1),
        const Duration(minutes: 1),
      ]);
      expect(fake.toggles, 0);
    });

    testWidgets('they follow the seekable signal like the ten-second '
        'skips, and live viewing has neither', (tester) async {
      final unseekable = _Fake()..seekable.value = false;
      await tester.pumpWidget(unseekable.build());
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump();
      expect(buttonByTooltip(tester, '1分スキップ').onPressed, isNull);
      expect(buttonByTooltip(tester, '1分戻し').onPressed, isNull);

      final live = _Fake();
      await tester.pumpWidget(live.build(live: true));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.pump();
      expect(find.byTooltip('全画面'), findsOneWidget);
      expect(find.byTooltip('1分戻し'), findsNothing);
      expect(find.byTooltip('1分スキップ'), findsNothing);
    });

    testWidgets('the whole row still fits and walks with every button '
        'in it', (tester) async {
      final fake = _Fake();
      await tester.pumpWidget(
        fake.build(
          chapters: const [Duration(seconds: 60), Duration(seconds: 120)],
          withSpeed: true,
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump();

      // No overflow at the test surface's width, and
      // every button of the fullest row is present.
      expect(tester.takeException(), isNull);
      for (final tooltip in [
        '前のチャプター',
        '1分戻し',
        '10秒戻し',
        '再生',
        '10秒スキップ',
        '1分スキップ',
        '次のチャプター',
        '再生速度',
        '全画面',
      ]) {
        expect(find.byTooltip(tooltip), findsOneWidget, reason: tooltip);
      }

      // The walk from play/pause to the row's right end:
      // +10 s, +1 min, next chapter, the speed button,
      // fullscreen — five rights, each landing on a
      // working button (the last press toggles
      // fullscreen).
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(fake.fullscreenToggles, 1);
    });
  });

  group('the app bar above the controls (owner report 2026-11-29)', () {
    /// Whether the remote's focus currently sits inside
    /// [rect], read from the primary focus's own box.
    bool focusInside(WidgetTester tester, Rect rect) {
      final focusContext = FocusManager.instance.primaryFocus?.context;
      final box = focusContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return false;
      return rect.contains(box.localToGlobal(box.size.center(Offset.zero)));
    }

    /// Presses up until the remote's focus is inside the
    /// app bar (or gives up after [maxPresses]).
    Future<void> climbToAppBar(WidgetTester tester, Rect appBarRect) async {
      for (var i = 0; i < 6 && !focusInside(tester, appBarRect); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
      }
    }

    testWidgets('the D-pad climbs from the bar to the app bar speed '
        'button and opens its menu', (tester) async {
      final fake = _Fake();
      await tester.pumpWidget(fake.build(withAppBar: true));
      await tester.pump();
      final appBarRect = tester.getRect(find.byType(AppBar));
      final speedRect = tester.getRect(
        find.ancestor(
          of: find.byTooltip('再生速度'),
          matching: find.byWidgetPredicate((w) => w is PopupMenuButton),
        ),
      );

      // Raise the bar, then climb: button row -> seek row
      // -> the app bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump();
      expect(find.byTooltip('再生'), findsOneWidget);
      await climbToAppBar(tester, appBarRect);
      expect(
        focusInside(tester, appBarRect),
        isTrue,
        reason: 'the D-pad never reached the app bar',
      );

      // Across the app bar to the speed button.
      for (var i = 0; i < 4 && !focusInside(tester, speedRect); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      expect(
        focusInside(tester, speedRect),
        isTrue,
        reason: 'the D-pad never reached the speed button',
      );

      // OK opens the menu, and a rate picked in it is
      // reported like any app-bar selection.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('1.5倍'), findsOneWidget);
      await tester.tap(find.text('1.5倍'));
      await tester.pumpAndSettle();
      expect(fake.appBarRates, [1.5]);
    });

    testWidgets('the auto-hide leaves focus in the app bar, and down '
        'brings the bar back', (tester) async {
      final fake = _Fake();
      await tester.pumpWidget(fake.build(withAppBar: true));
      await tester.pump();
      final appBarRect = tester.getRect(find.byType(AppBar));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump();
      await climbToAppBar(tester, appBarRect);
      expect(focusInside(tester, appBarRect), isTrue);

      // Down returns into the bar while it is up, and up
      // climbs out again — neither direction loses focus.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(focusInside(tester, appBarRect), isFalse);
      await climbToAppBar(tester, appBarRect);
      expect(focusInside(tester, appBarRect), isTrue);

      // The bar times out under the viewer: the bar goes
      // away, the viewer's place in the app bar stays.
      await tester.pump(tvControlsHideDelay + const Duration(seconds: 1));
      await tester.pump();
      expect(find.byTooltip('再生'), findsNothing);
      expect(
        focusInside(tester, appBarRect),
        isTrue,
        reason: 'the hide dragged focus out of the app bar',
      );

      // The app bar keeps its keys (a side key does not
      // raise the bar under the viewer)…
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(find.byTooltip('再生'), findsNothing);
      expect(focusInside(tester, appBarRect), isTrue);

      // …and down is the way back: the bar returns, with
      // focus on play/pause as always.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump();
      expect(find.byTooltip('再生'), findsOneWidget);
      expect(buttonByTooltip(tester, '再生').focusNode?.hasFocus, isTrue);
    });
  });
}
