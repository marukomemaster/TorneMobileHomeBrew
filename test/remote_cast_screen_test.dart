/// Tests for the remote playback surfaces: the outcome
/// wording (a send never fails silently), the TV side's
/// pairing section, the phone side's registration
/// screen, the pairing/target notifiers over the
/// key-value store, and the title detail's TVで再生
/// button — shown only where the sender runs and a TV is
/// registered, and sending the command it promises.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/remote_cast_client.dart';
import 'package:tmhb/app/remote_cast_providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/remote_cast_screen.dart';
import 'package:tmhb/ui/titles_screen.dart';
import 'package:tmhb/ui/tv_focus.dart';

class _FakeClient extends RemoteCastClient {
  RemoteCastPairOutcome pairOutcome = RemoteCastPairOutcome.failure(
    RemoteCastError.pinMismatch,
  );
  ({String host, String pin})? lastPair;
  RemoteCastSendOutcome sendOutcome = RemoteCastSendOutcome.success();
  RemoteCastCommand? lastCommand;
  bool? pairedResult = true;

  @override
  Future<RemoteCastPairOutcome> pair({
    required String tvHost,
    required String pin,
  }) async {
    lastPair = (host: tvHost, pin: pin);
    return pairOutcome;
  }

  @override
  Future<RemoteCastSendOutcome> send({
    required String tvHost,
    required String token,
    required RemoteCastCommand command,
  }) async {
    lastCommand = command;
    return sendOutcome;
  }

  @override
  Future<bool?> checkPaired({
    required String tvHost,
    required String token,
  }) async => pairedResult;
}

class _FixedTarget extends RemoteCastTargetNotifier {
  @override
  RemoteCastTarget? build() =>
      const RemoteCastTarget(host: '192.0.2.60', token: 'tok');
}

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:test',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

final _title = RecordedTitle(
  id: 'title-1',
  title: 'テスト番組',
  scheduledStart: DateTime.parse('2026-11-28T09:29:00+09:00'),
  scheduledDurationSeconds: 30 * 60,
  channelName: 'NHK総合1・札幌',
  res: const [
    TitleRes(url: 'http://unit/dr', protocolInfo: 'http-get', quality: 'dr'),
  ],
);

void main() {
  group('outcome wording', () {
    test('success names what happened', () {
      expect(
        remoteCastSendResultMessage(
          RemoteCastSendOutcome.success(),
          isStop: false,
        ),
        'TV へ送信しました',
      );
      expect(
        remoteCastSendResultMessage(
          RemoteCastSendOutcome.success(),
          isStop: true,
        ),
        'TV の再生を停止しました',
      );
    });

    test('every failure kind has a sentence', () {
      final unreachable = remoteCastSendResultMessage(
        RemoteCastSendOutcome.unreachable(),
        isStop: false,
      );
      expect(unreachable, contains('届きませんでした'));
      for (final error in [
        RemoteCastError.unauthorized,
        RemoteCastError.unitNotFound,
        RemoteCastError.titleNotFound,
        RemoteCastError.channelNotFound,
        RemoteCastError.serverError,
      ]) {
        final message = remoteCastSendResultMessage(
          RemoteCastSendOutcome.failure(error),
          isStop: false,
        );
        expect(message, isNotEmpty, reason: '$error');
      }
      expect(
        remoteCastSendResultMessage(
          RemoteCastSendOutcome.failure(RemoteCastError.unauthorized),
          isStop: false,
        ),
        contains('ペアリング'),
      );
    });

    test('pair failures name the cause', () {
      expect(
        remoteCastPairFailureMessage(
          RemoteCastPairOutcome.failure(RemoteCastError.pinMismatch),
        ),
        contains('PIN が違います'),
      );
      expect(
        remoteCastPairFailureMessage(
          RemoteCastPairOutcome.failure(RemoteCastError.pairLocked),
        ),
        contains('しばらくペアリングできません'),
      );
      expect(
        remoteCastPairFailureMessage(RemoteCastPairOutcome.unreachable()),
        contains('届きませんでした'),
      );
    });
  });

  group('pairing and target notifiers', () {
    test('the PIN is generated once and persists; the token '
        'issues and a reset clears it', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(remoteCastPairingProvider.notifier);

      final pin = await notifier.ensurePin();
      expect(isRemoteCastPinFormat(pin), isTrue);
      expect(await notifier.ensurePin(), pin);
      expect(await notifier.currentPin(), pin);
      expect(await notifier.currentToken(), isNull);
      expect(container.read(remoteCastPairingProvider).paired, isFalse);

      final token = await notifier.issueToken();
      expect(await notifier.currentToken(), token);
      expect(container.read(remoteCastPairingProvider).paired, isTrue);

      await notifier.resetPairing();
      expect(await notifier.currentToken(), isNull);
      expect(container.read(remoteCastPairingProvider).paired, isFalse);
      final newPin = await notifier.currentPin();
      expect(newPin, isNotNull);
      expect(isRemoteCastPinFormat(newPin!), isTrue);
    });

    test('a target registers, persists and clears', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(remoteCastTargetProvider.notifier);
      expect(container.read(remoteCastTargetProvider), isNull);

      await notifier.register(
        const RemoteCastTarget(host: '192.0.2.60', token: 'tok'),
      );
      expect(container.read(remoteCastTargetProvider)?.host, '192.0.2.60');

      // A fresh container over the same store restores it.
      final store = container.read(keyValueStoreProvider);
      final restored = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(restored.dispose);
      restored.read(remoteCastTargetProvider);
      await Future<void>.delayed(Duration.zero);
      expect(restored.read(remoteCastTargetProvider)?.host, '192.0.2.60');

      await notifier.clear();
      expect(container.read(remoteCastTargetProvider), isNull);
    });

    test('a corrupt stored target reads as unregistered', () {
      expect(RemoteCastTarget.decode(null), isNull);
      expect(RemoteCastTarget.decode('not json'), isNull);
      expect(RemoteCastTarget.decode('{"host":"h"}'), isNull);
      expect(RemoteCastTarget.decode('{"host":"","token":"t"}'), isNull);
      expect(
        RemoteCastTarget.decode('{"host":"h","token":"t"}')?.host,
        'h',
      );
    });
  });

  testWidgets('the receiver section shows a six-digit PIN', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: RemoteCastReceiverSection()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ペアリング PIN'), findsOneWidget);
    final pinFinder = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.data != null &&
          RegExp(r'^\d{6}$').hasMatch(w.data!),
    );
    expect(pinFinder, findsOneWidget);
    expect(find.textContaining('未ペアリング'), findsNothing);
    expect(find.textContaining('ペアリング済み'), findsNothing);
    expect(find.textContaining('入力してください'), findsOneWidget);
  });

  testWidgets('the target screen validates, pairs and registers', (
    tester,
  ) async {
    final client = _FakeClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [remoteCastClientProvider.overrideWithValue(client)],
        child: const MaterialApp(home: RemoteCastTargetScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('登録'), findsOneWidget);

    // A short PIN is refused before anything is sent.
    await tester.enterText(find.byType(AppTextField).first, '192.0.2.50');
    await tester.enterText(find.byType(AppTextField).last, '12345');
    await tester.tap(find.text('登録'));
    await tester.pumpAndSettle();
    expect(find.textContaining('6桁'), findsOneWidget);
    expect(client.lastPair, isNull);

    // A wrong PIN surfaces the TV's refusal.
    await tester.enterText(find.byType(AppTextField).last, '123456');
    await tester.tap(find.text('登録'));
    await tester.pumpAndSettle();
    expect(find.textContaining('PIN が違います'), findsOneWidget);
    expect(client.lastPair?.pin, '123456');

    // A successful pair registers the TV and the screen
    // switches to the registered state.
    client.pairOutcome = RemoteCastPairOutcome.success('the-token');
    await tester.tap(find.text('登録'));
    await tester.pumpAndSettle();
    expect(find.text('登録済みの TV'), findsOneWidget);
    expect(find.text('192.0.2.50'), findsOneWidget);
    expect(find.text('接続を確認'), findsOneWidget);
    expect(find.text('TV の再生を停止'), findsOneWidget);
  });

  group('title detail TVで再生', () {
    Future<void> pumpDetail(
      WidgetTester tester, {
      required bool sender,
      required bool withTarget,
      _FakeClient? client,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            remoteCastSenderEnabledProvider.overrideWithValue(sender),
            if (withTarget)
              remoteCastTargetProvider.overrideWith(() => _FixedTarget()),
            if (client != null)
              remoteCastClientProvider.overrideWithValue(client),
            titleThumbnailProvider.overrideWith((ref, key) async => null),
            channelsProvider.overrideWith((ref, reg) async => <Channel>[]),
            credentialSummaryProvider.overrideWith((ref) async => null),
          ],
          child: MaterialApp(
            home: Scaffold(body: TitleDetailView(reg: _reg, title: _title)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('hidden without a registered TV', (tester) async {
      await pumpDetail(tester, sender: true, withTarget: false);
      expect(find.text('TVで再生'), findsNothing);
    });

    testWidgets('hidden where the sender does not run', (tester) async {
      await pumpDetail(tester, sender: false, withTarget: true);
      expect(find.text('TVで再生'), findsNothing);
    });

    testWidgets('shown with a TV, and tapping sends the title', (
      tester,
    ) async {
      final client = _FakeClient();
      await pumpDetail(
        tester,
        sender: true,
        withTarget: true,
        client: client,
      );
      final button = find.widgetWithText(OutlinedButton, 'TVで再生');
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        client.lastCommand,
        const RemoteCastCommand.playTitle(
          unitHost: '192.0.2.1',
          titleId: 'title-1',
        ),
      );
      expect(find.text('TV へ送信しました'), findsOneWidget);
    });

    testWidgets('a failed send is reported, never silent', (tester) async {
      final client = _FakeClient()
        ..sendOutcome = RemoteCastSendOutcome.unreachable();
      await pumpDetail(
        tester,
        sender: true,
        withTarget: true,
        client: client,
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'TVで再生'));
      await tester.pumpAndSettle();
      expect(find.textContaining('届きませんでした'), findsOneWidget);
    });
  });
}
