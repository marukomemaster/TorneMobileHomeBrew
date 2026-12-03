/// Preview renders of the torne-style screens (owner
/// request 2026-12-01): NOT part of the normal suite. Each
/// test returns immediately unless the environment variable
/// TMHB_TORNE_PREVIEWS is set; with it set, the test renders
/// its screen at phone size with realistic sample data and
/// writes a PNG to ~/workspace/tmhb-torne-previews/ for the
/// owner to look at. Run with:
///
///   TMHB_TORNE_PREVIEWS=1 flutter test test/torne_previews_test.dart
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/auto_pick_providers.dart';
import 'package:tmhb/app/auto_record_providers.dart';
import 'package:tmhb/app/bs_epg_providers.dart';
import 'package:tmhb/app/cs_epg_providers.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/remote_cast_providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/app_shell.dart';
import 'package:tmhb/ui/auto_record_policy.dart';
import 'package:tmhb/ui/epg_screen.dart';
import 'package:tmhb/ui/home_screen.dart';
import 'package:tmhb/ui/player_channel_strip.dart';
import 'package:tmhb/ui/player_portrait_panel.dart';
import 'package:tmhb/ui/player_portrait_policy.dart';
import 'package:tmhb/ui/player_record_policy.dart';
import 'package:tmhb/ui/player_subtitle_policy.dart';
import 'package:tmhb/ui/remote_cast_screen.dart';
import 'package:tmhb/ui/schedules_screen.dart';
import 'package:tmhb/ui/settings_screen.dart';
import 'package:tmhb/ui/startup_screen_policy.dart';
import 'package:tmhb/ui/subtitle_settings_screen.dart';
import 'package:tmhb/ui/titles_screen.dart';
import 'package:tmhb/ui/torne_style_policy.dart';

final _enabled = Platform.environment.containsKey('TMHB_TORNE_PREVIEWS');

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:preview',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

/// A two-colour gradient tile, standing in for a thumbnail
/// frame or a station logo in the previews.
Future<Uint8List> _tile(Color a, Color b) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 96, 96));
  final paint = Paint()
    ..shader = ui.Gradient.linear(const Offset(0, 0), const Offset(96, 96), [
      a,
      b,
    ]);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 96, 96), paint);
  final image = await recorder.endRecording().toImage(96, 96);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Future<void> _savePreview(WidgetTester tester, String name) async {
  final boundary = find.byKey(const ValueKey('preview-root'));
  // Rasterising the boundary and writing the file are real
  // async work: inside the test's fake-async zone they
  // would never complete, so they run under runAsync.
  await tester.runAsync(() async {
    final image = await captureImage(tester.element(boundary.first));
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(
      '${Platform.environment['HOME']}/workspace/tmhb-torne-previews',
    );
    await dir.create(recursive: true);
    await File('${dir.path}/$name').writeAsBytes(data!.buffer.asUint8List());
  });
}

/// Generates a placeholder tile image under runAsync (see
/// _savePreview for why).
Future<Uint8List> _tileAsync(WidgetTester tester, Color a, Color b) async {
  final bytes = await tester.runAsync(() => _tile(a, b));
  return bytes!;
}

bool _fontsLoaded = false;

/// Loads the real Material Icons font (from the Flutter
/// SDK cache) and a system Noto Sans CJK, so the previews
/// show the app's actual glyphs instead of the test font's
/// placeholder boxes. Preview-only: the files are this
/// machine's, and a missing file simply leaves the boxes.
Future<void> _loadPreviewFonts(WidgetTester tester) async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  await tester.runAsync(() async {
    Future<ByteData> bytesOf(String path) async {
      final bytes = await File(path).readAsBytes();
      return ByteData.sublistView(bytes);
    }

    // A preview with placeholder glyphs still shows the
    // layout; the fonts are a nicety, not a requirement, so
    // each load is allowed to fail quietly.
    Future<void> load(FontLoader loader) async {
      try {
        await loader.load();
      } catch (_) {}
    }

    final home = Platform.environment['HOME'];
    final fontsDir = '$home/tools/flutter/bin/cache/artifacts/material_fonts';
    await load(
      FontLoader('MaterialIcons')
        ..addFont(bytesOf('$fontsDir/MaterialIcons-Regular.otf')),
    );
    // The screens' text runs in the theme's Roboto family,
    // which the test environment serves with a placeholder
    // font. Register the real Roboto for Latin and digits,
    // and Noto Sans CJK as its own family, which the
    // preview theme names as the text fallback (see
    // _pumpPreview).
    await load(
      FontLoader('Roboto')
        ..addFont(bytesOf('$fontsDir/Roboto-Regular.ttf'))
        ..addFont(bytesOf('$fontsDir/Roboto-Bold.ttf')),
    );
    await load(
      FontLoader('PreviewCJK')
        ..addFont(
          bytesOf('/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc'),
        )
        ..addFont(
          bytesOf('/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc'),
        ),
    );
  });
}

/// Pumps [screen] at phone size inside the provider scope
/// [wrap] builds around it (each preview passes a closure
/// so its overrides stay a plain list literal at the call
/// site).
Future<void> _pumpPreview(
  WidgetTester tester,
  Widget screen,
  ProviderScope Function(Widget child) wrap,
) async {
  // Logical 390x844 at device pixel ratio 2, so the PNG
  // comes out at 780x1688.
  tester.view.physicalSize = const Size(780, 1688);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  await _loadPreviewFonts(tester);
  final baseTheme = buildTorneTheme();
  // The torne theme with the preview's CJK font named as
  // the text fallback, so Japanese renders in the capture
  // (the app itself relies on the device's fonts).
  final theme = baseTheme.copyWith(
    textTheme: baseTheme.textTheme.apply(
      fontFamilyFallback: const ['PreviewCJK'],
    ),
  );
  await tester.pumpWidget(
    wrap(
      MaterialApp(
        theme: theme,
        home: RepaintBoundary(
          key: const ValueKey('preview-root'),
          child: screen,
        ),
      ),
    ),
  );
  // Bounded pumps rather than pumpAndSettle: a preview only
  // needs its providers resolved and a few frames drawn,
  // and a settle wait can stall on the real-async image
  // decodes the sample thumbnails trigger.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  // The sample thumbnails and logos decode in real async;
  // give them real time, then draw once more so the capture
  // includes them.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 400)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

class _StaticTitlesNotifier extends TitlesNotifier {
  _StaticTitlesNotifier(super.reg, this.titles);

  final List<RecordedTitle> titles;

  @override
  Stream<TitleListProgress> build() =>
      Stream.value(TitleListProgress(titles, complete: true));
}

class _FixedMarks extends AutoPickMarksNotifier {
  _FixedMarks(this.marks);

  final Map<String, Set<String>> marks;

  @override
  Map<String, Set<String>> build() => marks;
}

/// A fixed auto record log for the home preview: one
/// reservation the latest check just made, so Korosuke's
/// bubble shows its headline line.
class _FixedAutoRecordLog extends AutoRecordLogNotifier {
  _FixedAutoRecordLog(this.entries);

  final List<AutoRecordLogEntry> entries;

  @override
  List<AutoRecordLogEntry> build() => entries;
}

/// A registered TV for the remote playback previews: the
/// sender surfaces key on its presence.
class _FixedCastTarget extends RemoteCastTargetNotifier {
  @override
  RemoteCastTarget? build() =>
      const RemoteCastTarget(host: '192.168.11.20', token: 'preview-token');
}

/// A fixed pairing state for the TV-side preview, PIN
/// generation included (the section asks for it on open).
class _FixedPairing extends RemoteCastPairingNotifier {
  @override
  RemoteCastPairingState build() =>
      const RemoteCastPairingState(pin: '123456', paired: false);

  @override
  Future<String> ensurePin() async => '123456';
}

/// A fixed resident-mode state for the TV-side preview:
/// the choice on, so the section shows its resident form
/// (the toggle on, the note in its resident wording).
class _FixedResident extends RemoteCastResidentNotifier {
  @override
  bool build() => true;
}

/// A fixed subtitle-settings state for the settings
/// preview: the combination the reference app's own
/// preview shows — captions on by default, medium text,
/// the thick outline, and a navy background box at 40%.
class _FixedSubtitleSettings extends SubtitleSettingsNotifier {
  @override
  SubtitleSettings build() => const SubtitleSettings(
    defaultOn: true,
    backgroundColor: SubtitleBackgroundColor.navy,
    backgroundOpacity: SubtitleBackgroundOpacity.light,
  );
}

/// A fixed startup-screen state for the startup preview:
/// the recorded-titles choice, so the settings row and
/// the picker dialog both show a non-default selection.
class _FixedStartupScreen extends StartupScreenNotifier {
  @override
  StartupScreen build() => StartupScreen.titles;
}

void main() {
  testWidgets('preview: torne home launcher', (tester) async {
    if (!_enabled) return;
    // Korosuke's sample line: a new programme starting a
    // few hours from the render moment (the start is
    // relative to now and rounded to the half hour, so
    // the premiere line is the headline candidate
    // whenever the preview is generated). The auto
    // record log stays empty, so no reservation line
    // outranks it.
    final now = DateTime.now();
    final premiereBase = now.add(const Duration(hours: 3));
    final premiereStart = premiereBase.subtract(
      Duration(
        minutes: premiereBase.minute % 30,
        seconds: premiereBase.second,
        milliseconds: premiereBase.millisecond,
        microseconds: premiereBase.microsecond,
      ),
    );
    final guide = EpgGuide(
      broadcastingType: 2,
      services: [
        EpgServiceGuide(
          channel: Channel(
            broadcastingType: 2,
            networkId: 1,
            transportStreamId: 10,
            serviceId: 1,
            serviceType: 1,
            channelNumber: 11,
            serviceName: 'NHK総合・札幌',
          ),
          events: [
            EpgEvent(
              eventId: 1,
              start: premiereStart,
              duration: const Duration(minutes: 54),
              title: '[新]ドラマ「静かな午後」 第1話',
            ),
          ],
        ),
      ],
    );
    await _pumpPreview(
      tester,
      const HomeScreen(),
      (child) => ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          registrationStoreProvider.overrideWithValue(
            InMemoryRegistrationStore(const [_reg]),
          ),
          autoRecordLogProvider.overrideWith(
            () => _FixedAutoRecordLog(const []),
          ),
          epgGuideProvider.overrideWith((ref, reg) async => guide),
          bsEpgGuideProvider.overrideWith(
            (ref, reg) async =>
                const EpgGuide(broadcastingType: 3, services: []),
          ),
          csEpgGuideProvider.overrideWith(
            (ref, reg) async =>
                const EpgGuide(broadcastingType: 4, services: []),
          ),
          schedulesProvider.overrideWith(
            (ref, reg) async => <RecordSchedule>[],
          ),
          titlesProvider.overrideWith2(
            (reg) => _StaticTitlesNotifier(reg, const []),
          ),
          deviceInfoProvider.overrideWith(
            (ref, reg) async =>
                const DeviceInfo(name: 'nasne2', softwareVersion: '2.60'),
          ),
          hddDetailsProvider.overrideWith(
            (ref, reg) async => const [
              HddDetail(
                HddEntry(
                  id: 0,
                  internal: true,
                  mounted: true,
                  registered: true,
                ),
                HddInfo(
                  id: 0,
                  internal: true,
                  format: 'xfs',
                  name: '',
                  usedBytes: 5,
                  freeBytes: 245,
                  totalBytes: 250,
                ),
              ),
            ],
          ),
        ],
        child: child,
      ),
    );
    await _savePreview(tester, '01_home_launcher.png');
  });

  testWidgets('preview: torne titles list', (tester) async {
    if (!_enabled) return;
    final thumbA = await _tileAsync(
      tester,
      const Color(0xFF42A5F5),
      const Color(0xFF7E57C2),
    );
    final thumbB = await _tileAsync(
      tester,
      const Color(0xFFEF5350),
      const Color(0xFFFFA726),
    );
    final thumbC = await _tileAsync(
      tester,
      const Color(0xFF66BB6A),
      const Color(0xFF26A69A),
    );
    final logo = await _tileAsync(
      tester,
      const Color(0xFFECEFF1),
      const Color(0xFF90A4AE),
    );
    RecordedTitle title({
      required String id,
      required String name,
      required String when,
      required int minutes,
      required int serviceId,
      required String channelName,
      bool protect = false,
      bool isNew = false,
      int? copies,
      bool recording = false,
    }) {
      return RecordedTitle(
        id: id,
        title: name,
        scheduledStart: DateTime.parse(when),
        scheduledDurationSeconds: minutes * 60,
        channel: ScheduleChannel(
          broadcastingType: 2,
          channelType: 0,
          serviceId: serviceId,
        ),
        channelName: channelName,
        protectFlag: protect,
        newFlag: isNew,
        copyCountRemaining: copies,
        recordingFlag: recording,
      );
    }

    final titles = [
      title(
        id: '1',
        name: '連続テレビ小説「あんぱん」 第42回',
        when: '2026-12-01T08:00:00+09:00',
        minutes: 15,
        serviceId: 1,
        channelName: 'NHK総合・札幌',
        isNew: true,
      ),
      title(
        id: '2',
        name: '[映]ステキな金縛り',
        when: '2026-11-29T21:00:00+09:00',
        minutes: 142,
        serviceId: 3,
        channelName: 'HBC北海道放送',
        protect: true,
        copies: 10,
      ),
      title(
        id: '3',
        name: 'サッカー国際親善試合 日本×ブラジル',
        when: '2026-12-01T19:00:00+09:00',
        minutes: 130,
        serviceId: 5,
        channelName: 'テレビ朝日',
        recording: true,
      ),
      title(
        id: '4',
        name: 'ニュースウォッチ9',
        when: '2026-11-30T21:00:00+09:00',
        minutes: 60,
        serviceId: 1,
        channelName: 'NHK総合・札幌',
      ),
      title(
        id: '5',
        name: 'ドラマ「静かな午後」 第3話',
        when: '2026-11-30T22:00:00+09:00',
        minutes: 54,
        serviceId: 3,
        channelName: 'HBC北海道放送',
        isNew: true,
      ),
    ];
    final thumbs = {'1': thumbA, '2': thumbB, '4': thumbC, '5': thumbA};
    await _pumpPreview(
      tester,
      const TitlesScreen(),
      (child) => ProviderScope(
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
                channelNumber: 11,
                serviceName: 'NHK総合・札幌',
              ),
              Channel(
                broadcastingType: 2,
                networkId: 1,
                transportStreamId: 1,
                serviceId: 3,
                serviceType: 1,
                channelNumber: 61,
                serviceName: 'HBC北海道放送',
              ),
              Channel(
                broadcastingType: 2,
                networkId: 1,
                transportStreamId: 1,
                serviceId: 5,
                serviceType: 1,
                channelNumber: 51,
                serviceName: 'テレビ朝日',
              ),
            ],
          ),
          channelLogosProvider.overrideWith(
            (ref, reg) async => {1: logo, 3: logo, 5: logo},
          ),
          titleThumbnailProvider.overrideWith(
            (ref, key) async => thumbs[key.titleId],
          ),
          credentialSummaryProvider.overrideWith((ref) async => null),
        ],
        child: child,
      ),
    );
    await _savePreview(tester, '02_titles_cards.png');
  });

  testWidgets('preview: torne schedules list', (tester) async {
    if (!_enabled) return;
    final logo = await _tileAsync(
      tester,
      const Color(0xFFECEFF1),
      const Color(0xFF90A4AE),
    );
    RecordSchedule schedule({
      required String id,
      required String start,
      required int minutes,
      required int serviceId,
      required int quality,
      String? name,
    }) {
      return RecordSchedule(
        id: id,
        start: DateTime.parse(start),
        durationSeconds: minutes * 60,
        conditionId: '1',
        channel: ScheduleChannel(
          broadcastingType: 2,
          channelType: 0,
          serviceId: serviceId,
        ),
        desiredQualityMode: quality,
        desiredMatchingId: '0x0,0x0,0x0,0x0',
        reservationCreatorId: '2000',
        priorityFlag: 0,
        recordDestinationId: 'HDD',
        title: name,
      );
    }

    final auto = schedule(
      id: 's4',
      start: '2026-12-03T23:15:00+09:00',
      minutes: 30,
      serviceId: 7,
      quality: 230,
      name: '水曜どうでしょう プレミア',
    );
    final schedules = [
      schedule(
        id: 's1',
        start: '2026-12-02T13:00:00+09:00',
        minutes: 30,
        serviceId: 5,
        quality: 100,
        name: '徹子の部屋',
      ),
      schedule(
        id: 's2',
        start: '2026-12-02T21:00:00+09:00',
        minutes: 60,
        serviceId: 1,
        quality: 100,
        name: 'ニュースウォッチ9',
      ),
      schedule(
        id: 's3',
        start: '2026-12-02T22:00:00+09:00',
        minutes: 54,
        serviceId: 3,
        quality: 230,
        name: 'ドラマ「静かな午後」 第4話',
      ),
      auto,
      // A title far past two lines: the fixed-height rows
      // cut it with an ellipsis and keep this card the same
      // height as its neighbours (owner request 2026-12-01).
      schedule(
        id: 's5',
        start: '2026-12-04T19:00:00+09:00',
        minutes: 150,
        serviceId: 3,
        quality: 230,
        name: '映画「The Crossing／ザ・クロッシング Part II」【金城武主演】完全版',
      ),
    ];
    final markKey = autoRecordProgrammeKey(
      broadcastingType: 2,
      serviceId: 7,
      start: auto.start,
    );
    await _pumpPreview(
      tester,
      const SchedulesScreen(),
      (child) => ProviderScope(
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
                channelNumber: 11,
                serviceName: 'NHK総合・札幌',
              ),
              Channel(
                broadcastingType: 2,
                networkId: 1,
                transportStreamId: 1,
                serviceId: 3,
                serviceType: 1,
                channelNumber: 61,
                serviceName: 'HBC北海道放送',
              ),
              Channel(
                broadcastingType: 2,
                networkId: 1,
                transportStreamId: 1,
                serviceId: 5,
                serviceType: 1,
                channelNumber: 51,
                serviceName: 'テレビ朝日',
              ),
              Channel(
                broadcastingType: 2,
                networkId: 1,
                transportStreamId: 1,
                serviceId: 7,
                serviceType: 1,
                channelNumber: 71,
                serviceName: 'HTB北海道テレビ',
              ),
            ],
          ),
          channelLogosProvider.overrideWith(
            (ref, reg) async => {1: logo, 3: logo, 5: logo, 7: logo},
          ),
          autoPickMarksProvider.overrideWith(
            () => _FixedMarks({
              _reg.host: {markKey},
            }),
          ),
        ],
        child: child,
      ),
    );
    await _savePreview(tester, '03_schedules_cards.png');
  });

  testWidgets('preview: torne programme guide', (tester) async {
    if (!_enabled) return;
    final logo = await _tileAsync(
      tester,
      const Color(0xFFECEFF1),
      const Color(0xFF90A4AE),
    );
    // The sample evening is laid out around the current
    // hour, so whenever the preview is generated the guide
    // opens on the evening band with a programme on air —
    // the same initial position (an hour before now) the
    // app itself chooses.
    final now = DateTime.now().toUtc();
    final t0 = DateTime.utc(now.year, now.month, now.day, now.hour);
    EpgEvent event(
      int id,
      int offsetMin,
      int minutes,
      String title,
      int genre,
    ) {
      return EpgEvent(
        eventId: id,
        start: t0.add(Duration(minutes: offsetMin)),
        duration: Duration(minutes: minutes),
        title: title,
        genreLevel1: genre,
      );
    }

    Channel channel(int serviceId, int number, String name) {
      return Channel(
        broadcastingType: 2,
        networkId: 1,
        // A distinct transport stream per broadcaster:
        // services sharing one TS read as subchannels of
        // the lowest service and are hidden by default.
        transportStreamId: serviceId * 10,
        serviceId: serviceId,
        serviceType: 1,
        channelNumber: number,
        serviceName: name,
      );
    }

    final guide = EpgGuide(
      broadcastingType: 2,
      services: [
        EpgServiceGuide(
          channel: channel(1, 11, 'NHK総合・札幌'),
          events: [
            event(1, -120, 60, 'NHKニュース', 0),
            event(2, -60, 60, 'ドキュメンタリー「北の大地」', 8),
            event(3, 0, 30, 'ニュース・気象情報', 0),
            event(4, 30, 45, '笑いの王国', 5),
            event(5, 75, 60, 'ドラマ「静かな午後」第5話', 3),
            event(6, 135, 90, '[映]星空の約束', 6),
            event(7, 225, 60, '音楽の時間', 4),
          ],
        ),
        EpgServiceGuide(
          channel: channel(3, 61, 'HBC北海道放送'),
          events: [
            event(11, -120, 120, 'サッカー国際親善試合 日本×ブラジル', 1),
            event(12, 0, 54, 'ドラマ「あんぱん」', 3),
            event(13, 54, 60, '情報ライブ みんなのテレビ', 2),
            event(14, 114, 60, 'アニメ「銀河鉄道の夜」', 7),
            event(15, 174, 60, '歌のステージ', 4),
            event(16, 234, 51, '深夜バラエティ', 5),
          ],
        ),
        EpgServiceGuide(
          channel: channel(5, 51, 'テレビ朝日'),
          events: [
            event(21, -120, 60, 'ワイドショー', 2),
            event(22, -60, 120, '[映]夏の終わりに', 6),
            event(23, 60, 30, '報道ステーション', 0),
            event(24, 90, 60, 'アニメ「ドラえもん」', 7),
            event(25, 150, 60, '夜の笑点', 5),
            event(26, 210, 75, 'ドラマ「真夜中の探偵」', 3),
          ],
        ),
      ],
    );
    // One reservation, on the テレビ朝日 anime: its tile
    // takes the red reserved frame over the pink pastel.
    final reserved = RecordSchedule(
      id: 'epg-preview-reserved',
      start: t0.add(const Duration(minutes: 90)),
      durationSeconds: 3600,
      conditionId: '1',
      channel: const ScheduleChannel(
        broadcastingType: 2,
        channelType: 0,
        serviceId: 5,
      ),
      desiredQualityMode: 100,
      desiredMatchingId: '0x0,0x0,0x0,0x0',
      reservationCreatorId: '2000',
      priorityFlag: 0,
      recordDestinationId: 'HDD',
      title: 'アニメ「ドラえもん」',
    );
    await _pumpPreview(
      tester,
      const EpgScreen(),
      (child) => ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          registrationStoreProvider.overrideWithValue(
            InMemoryRegistrationStore(const [_reg]),
          ),
          epgGuideProvider.overrideWith((ref, reg) async => guide),
          schedulesProvider.overrideWith((ref, reg) async => [reserved]),
          channelLogosProvider.overrideWith(
            (ref, reg) async => {1: logo, 3: logo, 5: logo},
          ),
        ],
        child: child,
      ),
    );
    await _savePreview(tester, '04_epg_torne.png');
  });

  testWidgets('preview: remote cast on the title detail', (tester) async {
    if (!_enabled) return;
    final thumb = await _tileAsync(
      tester,
      const Color(0xFFEF5350),
      const Color(0xFFFFA726),
    );
    final title = RecordedTitle(
      id: '2',
      title: '[映]ステキな金縛り',
      scheduledStart: DateTime.parse('2026-11-29T21:00:00+09:00'),
      scheduledDurationSeconds: 142 * 60,
      channel: const ScheduleChannel(
        broadcastingType: 2,
        channelType: 0,
        serviceId: 3,
      ),
      channelName: 'HBC北海道放送',
      genre: '映画',
      description: '三谷幸喜監督のコメディ映画。',
      protectFlag: true,
      copyCountRemaining: 10,
      res: const [
        TitleRes(
          url: 'http://unit/dr',
          protocolInfo: 'http-get',
          quality: 'dr',
        ),
        TitleRes(
          url: 'http://unit/mobile',
          protocolInfo: 'http-get',
          quality: 'mobile',
        ),
      ],
    );
    await _pumpPreview(
      tester,
      Scaffold(
        body: TitleDetailView(reg: _reg, title: title),
      ),
      (child) => ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          registrationStoreProvider.overrideWithValue(
            InMemoryRegistrationStore(const [_reg]),
          ),
          remoteCastSenderEnabledProvider.overrideWithValue(true),
          remoteCastTargetProvider.overrideWith(() => _FixedCastTarget()),
          titleThumbnailProvider.overrideWith((ref, key) async => thumb),
          channelsProvider.overrideWith((ref, reg) async => <Channel>[]),
          credentialSummaryProvider.overrideWith(
            (ref) async => const CredentialSummary(
              deviceIdHex: '0123456789',
              certificateSha1Hex: 'AB',
            ),
          ),
        ],
        child: child,
      ),
    );
    await _savePreview(tester, '05_remote_phone_detail.png');
  });

  testWidgets('preview: remote cast TV registration', (tester) async {
    if (!_enabled) return;
    await _pumpPreview(
      tester,
      const RemoteCastTargetScreen(),
      (child) => ProviderScope(
        overrides: [torneStyleProvider.overrideWithValue(true)],
        child: child,
      ),
    );
    await _savePreview(tester, '06_remote_phone_pairing.png');
  });

  testWidgets('preview: remote cast PIN on the TV settings', (tester) async {
    if (!_enabled) return;
    await _pumpPreview(
      tester,
      Scaffold(
        appBar: AppBar(title: const Text('設定')),
        body: ListView(
          children: const [
            Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                'スマホからの再生',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ),
            RemoteCastReceiverSection(),
          ],
        ),
      ),
      (child) => ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          remoteCastPairingProvider.overrideWith(() => _FixedPairing()),
        ],
        child: child,
      ),
    );
    await _savePreview(tester, '07_remote_tv_pin.png');
  });

  testWidgets('preview: remote cast resident mode on the TV settings', (
    tester,
  ) async {
    if (!_enabled) return;
    await _pumpPreview(
      tester,
      Scaffold(
        appBar: AppBar(title: const Text('設定')),
        body: ListView(
          children: const [
            Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                'スマホからの再生',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ),
            RemoteCastReceiverSection(),
          ],
        ),
      ),
      (child) => ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          remoteCastPairingProvider.overrideWith(() => _FixedPairing()),
          remoteCastResidentProvider.overrideWith(() => _FixedResident()),
        ],
        child: child,
      ),
    );
    await _savePreview(tester, '08_remote_tv_resident.png');
  });

  testWidgets('preview: subtitle settings', (tester) async {
    if (!_enabled) return;
    await _pumpPreview(
      tester,
      const SubtitleSettingsScreen(),
      (child) => ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          subtitleSettingsProvider.overrideWith(() => _FixedSubtitleSettings()),
        ],
        child: child,
      ),
    );
    await _savePreview(tester, '09_subtitle_settings.png');
  });

  testWidgets('preview: startup screen setting and picker', (tester) async {
    if (!_enabled) return;
    await _pumpPreview(
      tester,
      Scaffold(
        appBar: AppBar(title: const Text('設定')),
        body: ListView(
          children: const [
            Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                'アプリ',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ),
            StartupScreenSetting(),
          ],
        ),
      ),
      (child) => ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          startupScreenProvider.overrideWith(() => _FixedStartupScreen()),
        ],
        child: child,
      ),
    );
    // Open the picker over the row, so the capture shows
    // both the setting in force and the choices. The
    // dialog rides the Navigator's overlay, outside the
    // 'preview-root' boundary _savePreview captures, so
    // this capture takes the whole app instead.
    await tester.tap(find.text('起動時に開く画面'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() async {
      final image = await captureImage(
        tester.element(find.byType(MaterialApp)),
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory(
        '${Platform.environment['HOME']}/workspace/tmhb-torne-previews',
      );
      await dir.create(recursive: true);
      await File(
        '${dir.path}/10_startup_screen.png',
      ).writeAsBytes(data!.buffer.asUint8List());
    });
  });

  testWidgets('preview: search tab in the shell', (tester) async {
    if (!_enabled) return;
    // A small terrestrial guide so the search tab opens
    // over a dataset; BS / CS contribute empty guides.
    final now = DateTime.now().toUtc();
    final t0 = DateTime.utc(now.year, now.month, now.day, now.hour);
    EpgEvent event(int id, int offsetMin, int minutes, String title) {
      return EpgEvent(
        eventId: id,
        start: t0.add(Duration(minutes: offsetMin)),
        duration: Duration(minutes: minutes),
        title: title,
        genreLevel1: 3,
      );
    }

    final guide = EpgGuide(
      broadcastingType: 2,
      services: [
        EpgServiceGuide(
          channel: const Channel(
            broadcastingType: 2,
            networkId: 1,
            transportStreamId: 10,
            serviceId: 1,
            serviceType: 1,
            channelNumber: 11,
            serviceName: 'NHK総合・札幌',
          ),
          events: [
            event(1, -30, 60, 'ニュース・気象情報'),
            event(2, 30, 54, 'ドラマ「静かな午後」第5話'),
            event(3, 84, 60, 'ドキュメンタリー「北の大地」'),
          ],
        ),
      ],
    );
    await _pumpPreview(
      tester,
      const AppShell(),
      (child) => ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          registrationStoreProvider.overrideWithValue(
            InMemoryRegistrationStore(const [_reg]),
          ),
          autoRecordLogProvider.overrideWith(
            () => _FixedAutoRecordLog(const []),
          ),
          schedulesProvider.overrideWith(
            (ref, reg) async => <RecordSchedule>[],
          ),
          titlesProvider.overrideWith2(
            (reg) => _StaticTitlesNotifier(reg, const []),
          ),
          deviceInfoProvider.overrideWith(
            (ref, reg) async =>
                const DeviceInfo(name: 'nasne2', softwareVersion: '2.60'),
          ),
          hddDetailsProvider.overrideWith(
            (ref, reg) async => const [
              HddDetail(
                HddEntry(
                  id: 0,
                  internal: true,
                  mounted: true,
                  registered: true,
                ),
                HddInfo(
                  id: 0,
                  internal: true,
                  format: 'xfs',
                  name: '',
                  usedBytes: 5,
                  freeBytes: 245,
                  totalBytes: 250,
                ),
              ),
            ],
          ),
          epgGuideProvider.overrideWith((ref, reg) async => guide),
          bsEpgGuideProvider.overrideWith(
            (ref, reg) async =>
                const EpgGuide(broadcastingType: 3, services: []),
          ),
          csEpgGuideProvider.overrideWith(
            (ref, reg) async =>
                const EpgGuide(broadcastingType: 4, services: []),
          ),
        ],
        child: child,
      ),
    );
    // Open the search tab, so the capture shows the
    // seventh destination selected over the search
    // screen, the seven-item bar below.
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('検索'),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await _savePreview(tester, '12_search_tab.png');
  });

  testWidgets('preview: portrait live player', (tester) async {
    if (!_enabled) return;
    // The programme span straddles the moment the
    // preview runs, so the progress block shows an
    // elapsed part and a remaining part like the real
    // panel does.
    final now = DateTime.now();
    final start = now.subtract(const Duration(minutes: 10));
    final end = now.add(const Duration(minutes: 20));
    final programme = PlayerLiveProgramme(
      title: 'ロバート秋山＆富士彦のオレ達商店ＧＵＹ',
      start: start,
      end: end,
      broadcastingType: terrestrialBroadcastingType,
      serviceId: 100,
      channelNumber: 61,
      shortText: 'ついにあの企画が帰って来た！夜の街と戯れる「オレ達歓楽ＧＵＹ」！'
          '美しい肉体を堪能できる超人気店や歌の極意を教えてくれる大人の音楽室で大人の夜を満喫します。',
      description: 'ロバート秋山と富士彦が、全国各地の“街”を訪れ商店街・歓楽街・温泉街などに息づく人や文化を掘り下げていく地域密着型バラエティ番組。',
      cast: '秋山竜次（ロバート）\n富士彦',
      genreLabel: 'バラエティ',
      nextTitle: 'ウェザータイム',
      nextStart: end,
      nextEnd: end.add(const Duration(minutes: 5)),
    );
    final logo = await _tileAsync(
      tester,
      const Color(0xFFFFD54F),
      const Color(0xFFFF8F00),
    );
    await _pumpPreview(
      tester,
      Scaffold(
        body: Column(
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Container(
                color: const Color(0xFF101418),
                child: const Center(
                  child: Icon(
                    Icons.live_tv,
                    size: 64,
                    color: Colors.white54,
                  ),
                ),
              ),
            ),
            Expanded(
              child: PlayerPortraitPanel(
                reg: _reg,
                channelName: 'ＨＴＢ１',
                broadcastingType: terrestrialBroadcastingType,
                serviceId: 100,
                channelNumber: 61,
                programme: programme,
                playingStream: Stream.value(true),
                initialPlaying: true,
                bufferStream: Stream.value(const Duration(seconds: 1)),
                initialBuffer: const Duration(seconds: 1),
                volumeStream: Stream.value(100),
                initialVolume: 100,
                onTogglePlayPause: () {},
                onVolumeChanged: (_) {},
                subtitlesOn: false,
                subtitlesEnabled: true,
                onToggleSubtitles: () {},
                audioTrackCount: 1,
                selectedAudioIndex: 0,
                onSelectAudio: (_) {},
                onFullscreen: () {},
                recordOffered: true,
                recordState: LiveProgrammeReservationState.none,
                onRecordAction: () {},
              ),
            ),
          ],
        ),
      ),
      (child) => ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          channelLogosProvider.overrideWith((ref, r) async => {100: logo}),
        ],
        child: child,
      ),
    );
    await _savePreview(tester, '13_portrait_player.png');
  });

  testWidgets('preview: channel strip over the player', (tester) async {
    if (!_enabled) return;
    // The band's channels with the programmes on air,
    // straddling the moment the preview runs so the
    // progress tracks show an elapsed part, the way the
    // reference strip shows them. The fifth channel is
    // the one being watched: its card carries the
    // highlight, and the raised strip scrolls it to the
    // front.
    PlayerLiveProgramme programme(String title, String nextTitle) {
      final now = DateTime.now();
      final start = now.subtract(const Duration(minutes: 10));
      final end = now.add(const Duration(minutes: 20));
      return PlayerLiveProgramme(
        title: title,
        start: start,
        end: end,
        broadcastingType: terrestrialBroadcastingType,
        serviceId: 100,
        nextTitle: nextTitle,
        nextStart: end,
        nextEnd: end.add(const Duration(minutes: 30)),
      );
    }

    PlayerStripChannel channel(
      int serviceId,
      String name,
      String title,
      String nextTitle,
    ) {
      return PlayerStripChannel(
        name: name,
        broadcastingType: terrestrialBroadcastingType,
        serviceId: serviceId,
        programmeQuery: () async => programme(title, nextTitle),
      );
    }

    final channels = [
      channel(100, 'NHK総合・札幌', 'NHKニュース・気象情報', 'ドキュメンタリー「北の大地」'),
      channel(200, 'NHKEテレ・札幌', 'ETV特集 ダンカイ〜ニッポン戦後サブカル', '趣味の園芸'),
      channel(300, 'HBC', '賞金先渡しクイズ SAVE MONEY', 'かまいたちの知らんけど'),
      channel(400, 'STV', 'news every. 特集', 'バラエティ特番'),
      channel(500, 'HTB', 'FRUITS ZIPPERのNEW KAWAIIってしてよ？', '水曜どうでしょうプレミア'),
      channel(600, 'UHB', 'ダークサイドミステリー 歴史の闇', 'FNN Live News'),
    ];
    final logo = await _tileAsync(
      tester,
      const Color(0xFFECEFF1),
      const Color(0xFF90A4AE),
    );
    Channel listChannel(int serviceId, int number, String name) => Channel(
      broadcastingType: terrestrialBroadcastingType,
      networkId: 1,
      transportStreamId: serviceId,
      serviceId: serviceId,
      serviceType: 1,
      channelNumber: number,
      serviceName: name,
    );
    await _pumpPreview(
      tester,
      Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Container(
              color: const Color(0xFF101418),
              child: const Center(
                child: Icon(Icons.live_tv, size: 64, color: Colors.white54),
              ),
            ),
            PlayerChannelStripOverlay(
              reg: _reg,
              channels: channels,
              currentIndex: 4,
              enabled: true,
              onSelect: (_) {},
            ),
          ],
        ),
      ),
      (child) => ProviderScope(
        overrides: [
          torneStyleProvider.overrideWithValue(true),
          channelsProvider.overrideWith(
            (ref, reg) async => [
              listChannel(100, 11, 'NHK総合・札幌'),
              listChannel(200, 21, 'NHKEテレ・札幌'),
              listChannel(300, 31, 'HBC'),
              listChannel(400, 51, 'STV'),
              listChannel(500, 61, 'HTB'),
              listChannel(600, 81, 'UHB'),
            ],
          ),
          channelLogosProvider.overrideWith(
            (ref, reg) async => {
              100: logo,
              200: logo,
              300: logo,
              400: logo,
              500: logo,
              600: logo,
            },
          ),
        ],
        child: child,
      ),
    );
    // Raise the strip with a tap on the picture, as the
    // viewer does, and let the programme resolution and
    // the scroll to the watched channel land. The logos
    // only start decoding once the strip stands, so —
    // like _pumpPreview's thumbnails — they get real
    // time before the capture.
    await tester.tapAt(const Offset(195, 120));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();
    await _savePreview(tester, '15_channel_strip.png');
  });
}
