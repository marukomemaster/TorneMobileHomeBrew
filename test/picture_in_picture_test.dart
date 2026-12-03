/// Picture-in-Picture (owner request 2026-12-03): the
/// Dart side of the platform bridge and the in-PiP
/// state's contract — the support query and the entry
/// request map to the bridge channel, the platform's
/// mode reports move the state, and a bridge failure
/// folds into a refused entry, never a crash or a false
/// success. The native side itself is Android code this
/// suite cannot run; what is pinned here is everything
/// the Dart side decides, sends and republishes.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/app/picture_in_picture.dart';

class _FakeGuard implements PictureInPictureGuard {
  bool supportedResult = true;
  bool enterResult = true;
  Object? enterError;
  int enters = 0;
  void Function(bool inPictureInPicture)? handler;

  @override
  Future<bool> isSupported() async => supportedResult;

  @override
  Future<bool> enter() async {
    enters++;
    final error = enterError;
    if (error != null) throw error;
    return enterResult;
  }

  @override
  void setModeChangeHandler(
    void Function(bool inPictureInPicture)? newHandler,
  ) {
    handler = newHandler;
  }

  void reportMode(bool inPictureInPicture) =>
      handler?.call(inPictureInPicture);
}

void main() {
  group('NativePictureInPictureGuard', () {
    test('an unsupported platform answers false without a channel', () async {
      // The binding is for the guard's own incoming-call
      // registration in its constructor. No mock handler
      // is registered: any outgoing channel call would
      // throw, so a clean false proves the gate.
      TestWidgetsFlutterBinding.ensureInitialized();
      final guard = NativePictureInPictureGuard(isSupported: () => false);
      expect(await guard.isSupported(), isFalse);
      expect(await guard.enter(), isFalse);
    });

    test('the methods map to the bridge channel', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('tmhb-test/picture_in_picture');
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final guard = NativePictureInPictureGuard(
        channel: channel,
        isSupported: () => true,
      );
      expect(await guard.isSupported(), isTrue);
      expect(await guard.enter(), isTrue);
      expect(calls, ['isSupported', 'enter']);
    });

    test('a platform refusal reads as false', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('tmhb-test/picture_in_picture_refusal');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => false);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final guard = NativePictureInPictureGuard(
        channel: channel,
        isSupported: () => true,
      );
      expect(await guard.isSupported(), isFalse);
      expect(await guard.enter(), isFalse);
    });

    test('the platform mode reports reach the registered handler', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channelName = 'tmhb-test/picture_in_picture_events';
      const channel = MethodChannel(channelName);
      final guard = NativePictureInPictureGuard(
        channel: channel,
        isSupported: () => true,
      );
      final reported = <bool>[];
      guard.setModeChangeHandler(reported.add);

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final inPip in [true, false]) {
        await messenger.handlePlatformMessage(
          channelName,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('onPictureInPictureModeChanged', inPip),
          ),
          (_) {},
        );
      }
      expect(reported, [true, false]);

      // Unregistering stops the reports.
      guard.setModeChangeHandler(null);
      await messenger.handlePlatformMessage(
        channelName,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('onPictureInPictureModeChanged', true),
        ),
        (_) {},
      );
      expect(reported, [true, false]);
    });
  });

  group('inPictureInPictureProvider', () {
    test('starts out of PiP and follows the platform reports', () {
      final guard = _FakeGuard();
      final container = ProviderContainer(
        overrides: [pictureInPictureGuardProvider.overrideWithValue(guard)],
      );
      addTearDown(container.dispose);

      expect(container.read(inPictureInPictureProvider), isFalse);
      guard.reportMode(true);
      expect(container.read(inPictureInPictureProvider), isTrue);
      guard.reportMode(false);
      expect(container.read(inPictureInPictureProvider), isFalse);
    });

    test('enter delegates to the guard and answers its result', () async {
      final guard = _FakeGuard();
      final container = ProviderContainer(
        overrides: [pictureInPictureGuardProvider.overrideWithValue(guard)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(inPictureInPictureProvider.notifier);
      expect(await notifier.enter(), isTrue);
      expect(guard.enters, 1);
      // The state does not move on the answer alone: only
      // the platform's mode report moves it.
      expect(container.read(inPictureInPictureProvider), isFalse);

      guard.enterResult = false;
      expect(await notifier.enter(), isFalse);
    });

    test('a failing bridge folds the entry into false', () async {
      final guard = _FakeGuard()
        ..enterError = MissingPluginException('no channel');
      final container = ProviderContainer(
        overrides: [pictureInPictureGuardProvider.overrideWithValue(guard)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(inPictureInPictureProvider.notifier);
      expect(await notifier.enter(), isFalse);
    });
  });
}
