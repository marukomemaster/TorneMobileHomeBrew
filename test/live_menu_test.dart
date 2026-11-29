/// Live channel menu tests (owner request 2026-11-29):
/// a right click or a long press on the TV視聴 screen —
/// on the channel detail pane and on a channel row —
/// opens the channel's menu （視聴する / 録画）, the
/// record runs through the shared guide-event create,
/// and the detail's viewing block sits above the
/// description sections.
///
/// All fixtures are synthetic, built in this file.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/live_screen.dart';

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:test',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

TitleRes _res(String quality) => TitleRes(
  url: 'http://192.0.2.10:58890/web/video/ch?quality=$quality',
  protocolInfo: 'http-get:*:application/x-dtcp1:*',
  cleartextSize: 1000000,
  quality: quality,
);

/// A terrestrial live channel whose programme runs
/// [start]–[end]; with an identity unless [identified]
/// is false (a DIDL item that carried none).
LiveChannel _liveChannel({
  required DateTime start,
  required DateTime end,
  bool identified = true,
}) => LiveChannel(
  id: '0/video/LiveTuner/DTTB/ch?nid=10&tsid=10&svid=100',
  bandId: '0/video/LiveTuner/DTTB',
  networkId: identified ? 10 : null,
  transportStreamId: identified ? 10 : null,
  serviceId: identified ? 100 : null,
  channelName: 'テスト局',
  programTitle: 'テスト番組',
  description: '概要のテキスト',
  longDescription: '詳細のテキスト',
  programStart: start,
  programEnd: end,
  res: [_res('dr'), _res('mobile')],
);

/// The guide side of the fixture channel: one service
/// carrying the channel's identity and one event over
/// the same span as the live channel's programme.
EpgGuide _guide(DateTime start) => EpgGuide(
  broadcastingType: 2,
  services: [
    EpgServiceGuide(
      channel: const Channel(
        broadcastingType: 2,
        networkId: 10,
        transportStreamId: 10,
        serviceId: 100,
        serviceType: 1,
        channelNumber: 1,
        serviceName: 'テスト局',
      ),
      events: [
        EpgEvent(
          eventId: 42,
          start: start,
          duration: const Duration(minutes: 60),
          title: 'テスト番組',
        ),
      ],
    ),
  ],
);

class _FakeSchedules implements ScheduleService {
  final List<RecordSchedule> items = [];
  final List<NewRecordSchedule> created = [];

  @override
  Future<List<RecordSchedule>> listSchedules({
    int startingIndex = 0,
    int requestedCount = 50,
  }) async => [...items];

  @override
  Future<String> createSchedule(NewRecordSchedule schedule) async {
    created.add(schedule);
    return '900';
  }

  @override
  Future<void> updateSchedule(ScheduleUpdate update) async {}

  @override
  Future<void> deleteSchedule(String id) async {}

  @override
  Future<List<RecordSchedule>> checkConflicts(
    NewRecordSchedule candidate,
  ) async => const [];
}

/// Records the live start it was asked for, then fails
/// with a validation error so the start's own failure
/// handling (the credential guidance dialog) closes the
/// flow instead of a player screen.
class _FakePlaybackEngine implements PlaybackEngine {
  LiveChannel? lastLiveChannel;
  TitleRes? lastLiveRes;
  int liveStartCalls = 0;

  @override
  bool get isSupported => true;

  @override
  Future<PlaybackSession> startPlayback(RecordedTitle title, TitleRes res) =>
      throw NasneError.validation('test:playback', 'テスト用の検証エラー');

  @override
  Future<PlaybackSession> startLivePlayback(
    LiveChannel channel,
    TitleRes res,
  ) async {
    liveStartCalls++;
    lastLiveChannel = channel;
    lastLiveRes = res;
    throw NasneError.validation('test:playback', 'テスト用の検証エラー');
  }
}

class _Unused {
  static Never call(Invocation invocation) =>
      throw StateError('not used in these tests: ${invocation.memberName}');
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
  // The on-air span shared by the live channel's
  // programme and the guide event.
  final start = DateTime.now().subtract(const Duration(minutes: 10));
  final end = DateTime.now().add(const Duration(minutes: 50));

  DeviceServices bundle(_FakeSchedules schedules, _FakePlaybackEngine engine) =>
      DeviceServices(
        deviceInfo: _StubDeviceInfo(),
        settings: _StubSettings(),
        schedules: schedules,
        titles: _StubTitles(),
        metadata: _StubMetadata(),
        live: _StubLive(),
        playback: engine,
      );

  Widget scope(
    _FakeSchedules schedules,
    _FakePlaybackEngine engine, {
    List<LiveBand>? bands,
    required Widget child,
  }) => ProviderScope(
    overrides: [
      registrationStoreProvider.overrideWithValue(
        InMemoryRegistrationStore(const [_reg]),
      ),
      keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
      deviceServicesProvider.overrideWith(
        (ref, r) => bundle(schedules, engine),
      ),
      epgGuideProvider.overrideWith((ref, r) async => _guide(start)),
      if (bands != null)
        liveChannelsProvider.overrideWith((ref, r) async => bands),
    ],
    child: child,
  );

  List<LiveBand> bandsOf(LiveChannel channel) => [
    LiveBand(
      containerId: '0/video/LiveTuner/DTTB',
      title: '地上デジタル',
      channels: [channel],
    ),
  ];

  Future<void> pumpDetail(
    WidgetTester tester,
    _FakeSchedules schedules,
    _FakePlaybackEngine engine,
    LiveChannel channel,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      scope(
        schedules,
        engine,
        bands: bandsOf(channel),
        child: MaterialApp(
          home: Scaffold(
            body: LiveChannelDetailView(reg: _reg, channel: channel),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
  }

  Future<void> pumpList(
    WidgetTester tester,
    _FakeSchedules schedules,
    _FakePlaybackEngine engine,
    LiveChannel channel, {
    bool twoPane = false,
  }) async {
    tester.view.physicalSize = twoPane
        ? const Size(1280, 800)
        : const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      scope(
        schedules,
        engine,
        bands: bandsOf(channel),
        child: const MaterialApp(home: LiveScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
  }

  Future<void> rightClick(WidgetTester tester, Offset at) async {
    final gesture = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  group('channel detail menu', () {
    testWidgets('a long press opens the menu, and 録画 reserves the '
        'on-air programme through the shared create', (tester) async {
      final schedules = _FakeSchedules();
      final engine = _FakePlaybackEngine();
      await pumpDetail(
        tester,
        schedules,
        engine,
        _liveChannel(start: start, end: end),
      );

      await tester.longPress(find.text('テスト番組'));
      await tester.pumpAndSettle();

      expect(find.text('視聴する'), findsOneWidget);
      expect(find.text('録画'), findsOneWidget);
      expect(schedules.created, isEmpty);

      await tester.tap(find.text('録画'));
      await tester.pumpAndSettle();

      // The candidate the shared guide-event create
      // builds: the guide event's id, on its channel.
      expect(schedules.created, hasLength(1));
      final created = schedules.created.single;
      expect(created.eventId, 42);
      expect(created.channel.serviceId, 100);
      expect(created.durationSeconds, 60 * 60);
      expect(find.text('予約を作成しました'), findsOneWidget);
    });

    testWidgets('a right click on the 視聴 button opens the menu, and '
        '視聴する runs the detail start', (tester) async {
      final schedules = _FakeSchedules();
      final engine = _FakePlaybackEngine();
      await pumpDetail(
        tester,
        schedules,
        engine,
        _liveChannel(start: start, end: end),
      );

      await rightClick(tester, tester.getCenter(find.text('視聴')));
      expect(find.text('視聴する'), findsOneWidget);
      expect(find.text('録画'), findsOneWidget);
      // The right click itself did not press the button.
      expect(engine.liveStartCalls, 0);

      await tester.tap(find.text('視聴する'));
      await tester.pumpAndSettle();

      // The detail's own start, at the saved (original)
      // quality; its failure handling closes the flow.
      expect(engine.liveStartCalls, 1);
      expect(engine.lastLiveChannel?.serviceId, 100);
      expect(engine.lastLiveRes?.quality, 'dr');
      await tester.tap(find.text('閉じる'));
      await tester.pumpAndSettle();
    });

    testWidgets('a programme that has ended offers no 録画', (tester) async {
      final schedules = _FakeSchedules();
      final engine = _FakePlaybackEngine();
      await pumpDetail(
        tester,
        schedules,
        engine,
        _liveChannel(
          start: DateTime.now().subtract(const Duration(minutes: 70)),
          end: DateTime.now().subtract(const Duration(minutes: 10)),
        ),
      );

      await tester.longPress(find.text('テスト番組'));
      await tester.pumpAndSettle();

      expect(find.text('視聴する'), findsOneWidget);
      expect(find.text('録画'), findsNothing);
    });

    testWidgets('a channel without a broadcast identity offers no 録画', (
      tester,
    ) async {
      final schedules = _FakeSchedules();
      final engine = _FakePlaybackEngine();
      await pumpDetail(
        tester,
        schedules,
        engine,
        _liveChannel(start: start, end: end, identified: false),
      );

      await tester.longPress(find.text('テスト番組'));
      await tester.pumpAndSettle();

      expect(find.text('視聴する'), findsOneWidget);
      expect(find.text('録画'), findsNothing);
    });
  });

  group('channel detail layout', () {
    testWidgets('the viewing block sits above the description sections', (
      tester,
    ) async {
      final schedules = _FakeSchedules();
      final engine = _FakePlaybackEngine();
      await pumpDetail(
        tester,
        schedules,
        engine,
        _liveChannel(start: start, end: end),
      );

      final qualityY = tester.getTopLeft(find.text('再生画質')).dy;
      final watchY = tester.getTopLeft(find.text('視聴')).dy;
      final summaryY = tester.getTopLeft(find.text('概要')).dy;
      final detailY = tester.getTopLeft(find.text('詳細')).dy;
      expect(qualityY, lessThan(watchY));
      expect(watchY, lessThan(summaryY));
      expect(watchY, lessThan(detailY));
      // The credential note rides directly under the button.
      final noteY = tester.getTopLeft(find.textContaining('資格情報が必要です')).dy;
      expect(noteY, greaterThan(watchY));
      expect(noteY, lessThan(summaryY));
    });
  });

  group('channel row menu', () {
    testWidgets('a right click on a row opens the menu, and 録画 '
        'reserves through the shared create', (tester) async {
      final schedules = _FakeSchedules();
      final engine = _FakePlaybackEngine();
      await pumpList(
        tester,
        schedules,
        engine,
        _liveChannel(start: start, end: end),
      );

      await rightClick(tester, tester.getCenter(find.text('テスト局')));
      expect(find.text('視聴する'), findsOneWidget);
      expect(find.text('録画'), findsOneWidget);

      await tester.tap(find.text('録画'));
      await tester.pumpAndSettle();

      expect(schedules.created, hasLength(1));
      expect(schedules.created.single.eventId, 42);
      expect(find.text('予約を作成しました'), findsOneWidget);
    });

    testWidgets('a long press on a row opens the menu and does not '
        'open the detail page', (tester) async {
      final schedules = _FakeSchedules();
      final engine = _FakePlaybackEngine();
      await pumpList(
        tester,
        schedules,
        engine,
        _liveChannel(start: start, end: end),
      );

      await tester.longPress(find.text('テスト局'));
      await tester.pumpAndSettle();

      expect(find.text('視聴する'), findsOneWidget);
      // The hold's tap tail was swallowed: no navigation.
      expect(find.text('チャンネルの詳細'), findsNothing);
    });

    testWidgets('a plain tap on a row still opens the detail page', (
      tester,
    ) async {
      final schedules = _FakeSchedules();
      final engine = _FakePlaybackEngine();
      await pumpList(
        tester,
        schedules,
        engine,
        _liveChannel(start: start, end: end),
      );

      await tester.tap(find.text('テスト局'));
      await tester.pumpAndSettle();
      expect(find.text('チャンネルの詳細'), findsOneWidget);
      expect(find.text('視聴'), findsOneWidget);
    });

    testWidgets('in the two-pane list, the row menu\'s 視聴する '
        'starts viewing through the list start', (tester) async {
      final schedules = _FakeSchedules();
      final engine = _FakePlaybackEngine();
      await pumpList(
        tester,
        schedules,
        engine,
        _liveChannel(start: start, end: end),
        twoPane: true,
      );

      await rightClick(tester, tester.getCenter(find.text('テスト局')));
      expect(find.text('視聴する'), findsOneWidget);

      await tester.tap(find.text('視聴する'));
      await tester.pumpAndSettle();

      expect(engine.liveStartCalls, 1);
      expect(engine.lastLiveChannel?.serviceId, 100);
      expect(engine.lastLiveRes?.quality, 'dr');
      await tester.tap(find.text('閉じる'));
      await tester.pumpAndSettle();
    });
  });
}
